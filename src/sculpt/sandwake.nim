## Advected, depth-limited dust from ground contacts.
import std/[math, strutils]
import ./[api,motion,surface,forms]

type
  Landing = object
    time,height,stop:float32
  SandLevel* = proc(x,z,sec:float32):float32 {.closure.}
  DustCue* = object
    point,velocity:Vec3
    start,duration,radius,lift,density:float32
    packetCount:int
    sweep:Vec3
    span,clods:float32
  DustWake* = object
    wind:Vec3
    cues:seq[DustCue]
    landings:seq[seq[Landing]]

func dustWake*(wind:Vec3):DustWake =
  if not isFinite(wind):raise newException(ValueError,"Invalid wind")
  DustWake(wind:wind)

func dustCue*(point,velocity:Vec3,start,duration,radius,lift,density:float32):DustCue =
  ## World metres, metres per second, seconds and optical density.
  if not (isFinite(point) and isFinite(velocity) and isFinite(start) and
      isFinite(duration+radius+lift+density) and duration>0 and radius>0 and lift>0 and density>0):
    raise newException(ValueError,"Invalid dust release")
  DustCue(point:point,velocity:velocity,start:start,duration:duration,radius:radius,lift:lift,density:density)

func release*(w:var DustWake,c:DustCue) =
  if not (c.duration>0):raise newException(ValueError,"Uninitialized dust cue")
  w.cues.add c

func scatter*(w:var DustWake,at:Vec3,start,spread,height,strength:float32,seed:uint32,count=10) =
  ## Expand a ground strike into uneven radial jets. A long-lived fine
  ## fraction follows the crosswind after the coarse grains have landed.
  if count notin 1..128:raise newException(ValueError,"Invalid jet count")
  for i in 0..<count:
    let r=variation(seed,i)
    let angle=Turn*(float32(i)+r.draw(0))/float32(count)
    let axis=vec3(cos(angle),0,sin(angle))
    w.release dustCue(at+axis*r.draw(1,0.18,0.52),axis*spread*r.draw(2,2.5,5.5),
      start+r.draw(3,0,0.072),r.draw(4,1.6,3.3),spread*r.draw(5,0.7,1.36),
      height*r.draw(6,0.38,1.12),strength*r.draw(7,0.65,1.26))

func sandFan*(w:var DustWake,edge,outward:Vec3,start,speed,rise:float32,
              strength=0.2'f32,grains=460) =
  ## A short, dense sheet of coarse grains from a lip. Fine dust peels
  ## off the same edge and drifts downwind after the sheet has fallen.
  if not (isFinite(outward) and length(outward)>0 and speed>0 and grains>0):
    raise newException(ValueError,"Expected a directed sand fan")
  var c=dustCue(edge,unit(outward)*speed,start,1.67,0.84,rise,strength)
  c.packetCount=grains
  w.release c

proc sandSweep*(w:var DustWake,a,b:Vec3,start,dt,bite:float32,grains=650) =
  ## Successive world-space lip positions on the bed. Launch packets
  ## along the segment, never trail a cloud attached to the tool.
  if not (isFinite(a) and isFinite(b) and dt>0 and isFinite(dt) and
          bite in 0'f32..1'f32 and grains>0):
    raise newException(ValueError,"Invalid sand sweep")
  let travel=vec3(b[0]-a[0],0,b[2]-a[2])
  let speed=length(travel)/dt
  if speed<0.04 or bite==0:return
  let energy=min(1'f32,speed/2.5)*bite
  # At high slip the lip sheds clumps rather than launching all the
  # material at the full speed of the tool.
  let eject=if speed<3:speed else:sqrt(3*speed)
  w.sandFan(a,travel,start,1.2+1.23*eject,0.065+0.87*energy,0.16*energy,
            max(1,round(grains.float32*energy).int))
  w.cues[^1].sweep=b-a
  w.cues[^1].span=dt
  w.cues[^1].clods=energy

type FanFlight = object
  origin,v:Vec3
  delay,up,restitution,radius:float32

func launch(c:DustCue,index,grain:int):FanFlight =
  let r=variation(691'u32+uint32(index),grain)
  let q=variation(9661'u32+index.uint32,grain div 24)
  # A packet shares its launch direction, then breaks up in flight.
  result.delay=q.draw(0,0,0.113)+r.draw(0,0,0.038)
  let strength=q.draw(1,0.34,1.14)*r.draw(1,0.76,1.12)
  let side=vec3(-c.velocity[2],0,c.velocity[0])
  result.v=(c.velocity+side*(q.draw(3,-0.48,0.48)+r.draw(3,-0.064,0.064)))*strength
  result.up=sqrt(19.62*c.lift)*q.draw(2,0.23,1.03)*r.draw(2,0.83,1.13)+result.v[1]
  result.v[1]=0
  result.origin=c.point+side*(q.draw(4,-0.031,0.031)+r.draw(4,-0.006,0.006))
  result.radius=0.0011+0.0044*pow(r.draw(5),2.4)
  if c.span>0:
    let u=q.draw(5)
    result.delay=u*c.span
    result.origin=result.origin+c.sweep*u
    # A few compacted lumps break out with the fines at the cutting edge.
    result.radius*=1+1.36*c.clods*pow(r.draw(7),3'f32)
  result.restitution=r.draw(6,0.11,0.3)

func position(g:FanFlight,wind:Vec3,t:float32,hit:Landing):Vec3 =
  let bounce=max(0'f32,t-hit.time)
  let travel=min(t,hit.time)
  let dist=(1-exp(-1.27*travel))/1.27+0.21*bounce
  result=g.origin+g.v*dist+wind*(0.18*travel*(travel+0.42*bounce))
  result[1]=if t<hit.time:g.origin[1]+t*(g.up-4.905*t)
            else:hit.height+bounce*((9.81*hit.time-g.up)*g.restitution-4.905*bounce)

proc landOn*(w:var DustWake,level:SandLevel) =
  ## Bake two intersections per fan grain against the animated bed. Only
  ## the replay stores the hits, so seeking across a cut never resimulates.
  if level==nil:raise newException(ValueError,"Expected a sand surface")
  w.landings.setLen(w.cues.len)
  for i,c in w.cues:
    w.landings[i].setLen(c.packetCount)
    for j in 0..<c.packetCount:
      let g=c.launch(i,j)
      var hit=Landing(time:c.duration,stop:c.duration)
      var last=0'f32
      for pass in 0..1:
        var airborne=false
        while last<c.duration:
          let next=min(last+1'f32/96,c.duration)
          let p=g.position(w.wind,next,hit)
          let h=level(p[0],p[2],c.start+g.delay+next)
          if not isFinite(h):raise newException(ValueError,"Invalid sand height")
          if p[1]>h+g.radius:
            airborne=true
          elif airborne or pass==1 or next>0.12:
            var lo=last
            var hi=next
            for k in 0..<7:
              let t=(lo+hi)*0.5
              let m=g.position(w.wind,t,hit)
              if m[1]>level(m[0],m[2],c.start+g.delay+t)+g.radius:lo=t
              else:hi=t
            if pass==0:
              hit.time=hi
              hit.height=g.origin[1]+hi*(g.up-4.905*hi)
            else:hit.stop=hi
            last=hi
            break
          last=next
      w.landings[i][j]=hit

func grainAt*(w:DustWake,index,grain:int,sec:float32):tuple[alive:bool,p:Vec3,r:float32] =
  let c=w.cues[index]
  let r=variation(691'u32+uint32(index),grain)
  if c.packetCount>0:
    let g=c.launch(index,grain)
    let t=sec-c.start-g.delay
    if t<0 or t>=c.duration:return
    let baked=index<w.landings.len and grain in 0..<w.landings[index].len
    let hit=if baked:w.landings[index][grain] else:
      Landing(time:(g.up+sqrt(g.up*g.up+19.62*max(0'f32,g.origin[1])))/9.81,stop:c.duration)
    result.p=g.position(w.wind,t,hit)
    result.r=g.radius
    result.alive=if baked:t<hit.stop else:result.p[1]>result.r
    return
  let t=sec-c.start-r.draw(0,0,0.135)
  if t<0 or t>=c.duration:return
  let vy=sqrt(19.62*c.lift)*r.draw(1,0.28,1.05)
  let a=Turn*r.draw(2)
  let v=c.velocity*r.draw(3,0.34,1.0)+vec3(cos(a),0,sin(a))*r.draw(4,0.12,1.93)
  result.p=c.point+v*((1-exp(-1.8*t))/1.8)+w.wind*(0.29*t*t)+vec3(0,t*(vy-4.905*t),0)
  result.r=r.draw(5,0.002,0.0095)
  result.alive=result.p[1]>result.r

proc grains*(w:DustWake,sec:float32,perJet=65):Mesh =
  ## Batch the ballistic fraction into one mesh, independent of frame order.
  result=Mesh()
  for i,c in w.cues:
    if sec<c.start or sec>=c.start+c.duration:continue
    let count=if c.packetCount>0:c.packetCount else:perJet
    for j in 0..<count:
      let g=w.grainAt(i,j,sec)
      if not g.alive:continue
      let k=int32(result.vertices.len)
      if c.span>0 and g.r>0.004:
        # Larger aggregates tumble. Vary the orientation and aspect
        # instead of presenting the same triangular face on every grain.
        let v=variation(uint32(i+745),j)
        let a=v.draw(0)*Turn+v.draw(1,-14,14)*(sec-c.start)
        let x=vec3(cos(a),sin(a),0)
        let y=vec3(-sin(a),cos(a),0)
        let z=vec3(0,0,1)
        let b=v.draw(2)*Turn
        let u=(x*cos(b)+z*sin(b))*v.draw(3,0.86,1.29)
        let h=(z*cos(b)-x*sin(b))*0.84
        for d in [u,y,-u,-y,h,-h]:
          result.vertices.add Point[Local](g.p+d*g.r)
          result.normals.add Normal[Local](unit(d))
          result.uv.add [0'f32,0'f32]
        for m in 0'i32..3'i32:
          let n=(m+1) mod 4
          result.triangles.add [k+m,k+n,k+4]
          result.triangles.add [k+n,k+m,k+5]
        continue
      for d in [vec3(1,1,1),vec3(-1,-1,1),vec3(-1,1,-1),vec3(1,-1,-1)]:
        result.vertices.add Point[Local](g.p+d*g.r)
        result.normals.add Normal[Local](unit(d))
        result.uv.add [0'f32,0'f32]
      for t in [[0'i32,1,3],[0'i32,2,1],[0'i32,3,2],[1'i32,2,3]]:
        result.triangles.add [k+t[0],k+t[1],k+t[2]]

type AirLight* = object
  ## What lights the air. One bright colour everywhere is what makes haze look like a
  ## video game: real haze is as dark as the shade it hangs in, and burns only toward the sun.
  shade*:Vec3       ## Haze looked at with the sun behind you.
  sunlit*:Vec3      ## Added looking straight at the sun.
  smokeShade*:Vec3  ## The same two for smoke and dust.
  smokeSunlit*:Vec3
  focus*:float32    ## How tightly the glow gathers round the sun. 4 is wide, 12 a shaft.

func airGlsl(l:AirLight,haze,smoke:var string) =
  func n(x:float32):string=formatFloat(x,ffScientific,8)
  func xyz(v:Vec3):string="vec3(" & n(v[0]) & "," & n(v[1]) & "," & n(v[2]) & ")"
  for v in [l.shade,l.sunlit,l.smokeShade,l.smokeSunlit]:
    if not isFinite(v) or min(v[0],min(v[1],v[2]))<0:raise newException(ValueError,"Air cannot give out less than no light")
  if not (l.focus>0 and isFinite(l.focus)):raise newException(ValueError,"The glow round the sun needs a positive focus")
  haze="(" & xyz(l.shade) & "+" & xyz(l.sunlit) & "*pow(back," & n(l.focus) & "))"
  smoke="(" & xyz(l.smokeShade) & "+" & xyz(l.smokeSunlit) & "*pow(back," & n(l.focus) & "))"

func dustGlsl*(w:DustWake,haze=0.004'f32,ceiling=0'f32,air=AirLight()):string =
  ## Compile a fixed cue table once. No per-frame shader rebuilds.
  ## A ceiling (try 40) caps the visible sun disc, so a low sun in frame blooms
  ## into a soft round glow and not a clipped square. 0 leaves highlights alone.
  ## `air` lights haze and smoke from the sun's side. Left out, both are evenly bright.
  if w.cues.len==0 or haze<0 or not isFinite(haze):raise newException(ValueError,"Expected dust cues and finite haze")
  func n(x:float32):string=formatFloat(x,ffScientific,8)
  func xyz(v:Vec3):string=n(v[0]) & "," & n(v[1]) & "," & n(v[2])
  result="#define SCULPT_CAMERA_AIR\nconst vec3 dustWind=vec3(" & xyz(w.wind) & ");\n" &
    "const float dustHaze=" & n(haze) & ";\nconst vec4 jets[]=vec4[](\n"
  for i,c in w.cues:
    # Each cue on its own line, with the seconds it is in the air. See `timed` in sameshot.
    result.add (if i>0:"," else:"") & "vec4(" & xyz(c.point) & "," & n(c.start) & "),vec4(" & xyz(c.velocity) & "," & n(c.duration) &
      "),vec4(" & n(c.radius) & "," & n(c.lift) & "," & n(c.density) & "," & n(float32(ord(c.packetCount>0))) & ") //@ " & n(c.start) & " " & n(c.start+c.duration) & "\n"
  result.add """);
vec3 cameraHaze(vec3 ray,float reach,vec3 color) {
  float back=max(0.,dot(ray,sunDirOneMinusCos.xyz));
  float farTau=dustHaze*max(0.,min(reach,480.)-13.)*exp(-max(0.,ray.y)*9.);
  /*ceiling*/return mix(color,vec3(1.23,1.01,.78)*(1.+back*back),1.-exp(-farTau));
}
vec4 cameraAir(vec3 eye,vec3 ray,float reach,float sec,out float depth) {
  float back=max(0.,dot(ray,sunDirOneMinusCos.xyz));
  vec3 light=vec3(1.11,.711,.346)*(1.+1.22*pow(back,4.));
  float tau=0., source=0., moment=0.;
  for(int i=0;i<jets.length();i+=3) {
    float t=sec-jets[i].w;
    float u=t/jets[i+1].w;
    if(u<=0. || u>=1.) continue;
    vec3 scale=jets[i+2].xyz;
    float rise=1.-exp(-4.3*t);
    float r=scale.x*(.17+rise*.67+.76*u);
    float h=scale.y*(.09+rise*(1.-.32*u));
    vec3 center=jets[i].xyz+jets[i+1].xyz*((1.-exp(-2.6*t))/2.6)
       +dustWind*(t-.51*(1.-exp(-1.96*t)))+vec3(0,.45*h,0);
    float sheet=jets[i+2].w;
    vec3 invSize=1./vec3(1.25*r,h,r);
    if(sheet>0.) {
      center.y=jets[i].y+.26*h-.28*u;
      invSize.y*=1.36;
    }
    vec3 a=(eye-center)*invSize, b=ray*invSize;
    float denom=dot(b,b), mid=-dot(a,b)/denom;
    vec3 nearest=a+b*mid;
    float d2=dot(nearest,nearest);
    if(d2>=1.) continue;
    float width=sqrt((1.-d2)/denom);
    float lo=max(0.,mid-width), hi=min(reach,mid+width);
    if(hi<=lo)continue;
    float mass=0.;
    for(int j=0;j<8;++j) {
      vec3 p=eye+ray*mix(lo,hi,(float(j)+.5)*.125);
      vec3 q=(p-center)*invSize;
      vec3 drift=p-dustWind*sec-vec3(0,.46*t,0);
      float curl=fbm3(drift*2.35+q*1.43,4,6607u);
      float edge=max(0.,1.-dot(q,q));
      float billow=fbm3(3.6*q+drift*5.8+curl*1.65,3,343u);
      float grains=max(0.,.55+1.68*curl+.91*billow);
      mass+=edge*edge*grains*smoothstep(-.035,.042,p.y);
    }
    float amount=mass*.125*(hi-lo)*scale.z*smoothstep(0.,.07,t)*(1.-smoothstep(.09,1.,u))/r;
    moment+=amount*.5*(hi+lo);
    tau+=amount;
    source+=amount*(.88+.48*nearest.y);
  }
  depth=moment/max(.001,tau);
  return vec4(light*source/max(.001,tau),1.-exp(-tau));
}
"""
  if air!=AirLight():
    var hazy,smoky:string
    air.airGlsl(hazy,smoky)
    let (flatHaze,flatSmoke)=("vec3(1.23,1.01,.78)*(1.+back*back)","vec3(1.11,.711,.346)*(1.+1.22*pow(back,4.))")
    doAssert result.count(flatHaze)==1 and result.count(flatSmoke)==1
    result=result.replace(flatHaze,hazy).replace(flatSmoke,smoky)
  result=result.replace("/*ceiling*/",if ceiling<=0:"" else:
    "float peak=max(color.r,max(color.g,color.b));\n  if(peak>" & n(ceiling) & ") color*=" & n(ceiling) & "/peak;\n  ")
