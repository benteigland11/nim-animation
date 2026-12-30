## What a simulated fight does to metal. Dents, torn plates and sparks are read off
## the contacts of a RagdollTake, so nothing is damaged that was not hit, and hard
## blows do more. Damage stays.
import std/[math,tables,algorithm]
import ./compose
import ./[brawl,ragdoll]

type
  Dent* = object
    ## Metal driven in, in the space of the struck body.
    first*,last*:float32 ## Seconds on the take's clock. It deepens between them.
    at*,push*:Vec3       ## Push is direction times depth in metres.
    radius*:float32
  Flash* = object
    ## Contact between two bodies over a few hundredths of a second.
    t*:float32
    at*,normal*,slip*:Vec3
    energy*:float32      ## Joules given up. A family car at 50 km/h is about 150 000.
    speed*:float32
    a*,b*:string

proc behind*(r:RagdollTake,i:int):float32 =
  ## Kilograms a body brings to a blow: its own, and all it is jointed to. A fist hits
  ## with the machine on the end of it.
  if i<0:return 0
  var joined= @[r.nameOf(i)]
  var k=0
  while k<joined.len:
    for l in r.plan.links:
      if l.support==joined[k] and l.load notin joined:joined.add l.load
      if l.load==joined[k] and l.support notin joined:joined.add l.support
    inc k
  for j,m in r.plan.masses:
    if m.name in joined:result+=m.mass

proc dents*(r:RagdollTake,name:string,give=0.011'f32,deepest=0.6'f32,radius=0.95'f32,light=2500'f32,road=0'f32):seq[Dent] =
  ## Every place a body was hit or leaned on. Give is metres of crush per metre per
  ## second of shove. Weight resting on a roof keeps pressing it down. Whatever brings less
  ## than `light` to the blow leaves no mark: lower it for one car running into another.
  ## `road` is metres of crush per metre per second it comes down on the street at, for
  ## something thrown. It goes by the speed, because a street that gives way shoves for longer.
  let i=r.plan.massOf(name)
  var brings:Table[int,float32]
  for c in r.touches:
    if c.a!=i and c.b!=i:continue
    let other=if c.a==i:c.b else:c.a
    let ground=other<0 or r.weightOf(other)==0
    if ground:
      if road<=0 or c.speed<4:continue
    elif brings.mgetOrPut(other,r.behind(other))<light:continue
    let dv=c.impulse/r.weightOf(i)
    if not ground and dv<0.35:continue
    let t=r.timeOf(c)
    let into=r.bodyAt(name,t).invert
    let at=into.point(c.p)
    let way=into.aim(Vec3(c.n)*(if c.a==i:1'f32 else: -1'f32))
    let deeper=if ground:c.speed*road else:dv*give
    let wide=if ground:radius*1.35'f32 else:radius # Flat, and as big as the car is.
    var home= -1
    for k,d in result:
      if length(d.at-at)<radius*0.75 and dot(unit(d.push),way)>0.4:home=k
    if home<0:
      result.add Dent(first:t,last:t,at:at,push:way*0.02,radius:wide)
      home=result.high
    let d=addr result[home]
    d.last=t+(if ground:0.05'f32 else:0.03'f32)
    d.push=unit(d.push*4+way)*min(deepest,length(d.push)+deeper)

proc finely*(m:Mesh,longest=0.28'f32,where:proc(a,b:Vec3):bool=nil):Mesh =
  ## Split triangles until no edge is longer. Flat panels need points to bend at. `where`
  ## picks the edges worth it, by their ends.
  result=Mesh(vertices:m.vertices,normals:m.normals,uv:m.uv,triangles:m.triangles)
  for pass in 0..5:
    var next:seq[array[3,int32]]
    var mids:Table[(int32,int32),int32]
    var split=false
    let old=result.triangles
    for t in old:
      var cut:array[3,int32]
      var n=0
      for k in 0..2:
        cut[k]= -1
        let (a,b)=(t[k],t[(k+1) mod 3])
        let (pa,pb)=(result.vertices[a].rawVec3,result.vertices[b].rawVec3)
        if length(pa-pb)<=longest or where!=nil and not where(pa,pb):continue
        let key=(min(a,b),max(a,b))
        if key notin mids:
          mids[key]=int32(result.vertices.len)
          result.vertices.add Point[Local]((result.vertices[a].rawVec3+result.vertices[b].rawVec3)*0.5)
          let v=result.normals[a].rawVec3+result.normals[b].rawVec3
          result.normals.add Normal[Local](if length(v)>1e-4:unit(v) else:result.normals[a].rawVec3)
          if result.uv.len>0:result.uv.add [(result.uv[a][0]+result.uv[b][0])*0.5'f32,(result.uv[a][1]+result.uv[b][1])*0.5'f32]
        cut[k]=mids[key]
        inc n
      if n==0:
        next.add t
        continue
      split=true
      if n==3:
        next.add [t[0],cut[0],cut[2]]
        next.add [cut[0],t[1],cut[1]]
        next.add [cut[2],cut[1],t[2]]
        next.add [cut[0],cut[1],cut[2]]
      else:
        for k in 0..2:
          let (a,b,c)=(t[k],t[(k+1) mod 3],t[(k+2) mod 3])
          let (ab,bc)=(cut[k],cut[(k+1) mod 3])
          if n==1 and ab>=0:
            next.add [a,ab,c]
            next.add [ab,b,c]
          if n==2 and ab>=0 and bc>=0:
            next.add [ab,b,bc]
            next.add [a,ab,bc]
            next.add [a,bc,c]
    result.triangles=next
    if not split:break

type Blow=tuple[at,way,side,up:Vec3,deep,reach,run:float32]
func blow(d:Dent,share=1'f32):Blow =
  result.at=d.at
  result.way=unit(d.push)
  result.deep=length(d.push)*share
  result.side=unit(cross(result.way,if abs(result.way[1])<0.8:vec3(0,1,0) else:vec3(0,0,1)))
  result.up=cross(result.way,result.side)
  # The whole blow decides how far the metal round it is drawn in.
  result.reach=d.radius*(0.75'f32+length(d.push)*0.9'f32)
  result.run=max(0.7'f32,length(d.push)*2.6'f32) # Longer than twice the depth, or metal would pass through metal.
func ridge(x:float32):float32 =
  ## Folded and folded back: straight between creases, -1 to 1.
  let f=x-floor(x)
  1-4*abs(f-0.5'f32)
func driven(p:Vec3,blows:openArray[Blow],seed:float32):Vec3 =
  ## Where a point of the metal ends up. What was hit goes in flat, as one piece. Behind it
  ## the car shortens: walls fold like a concertina and bow out, and creases run away from
  ## the blow. It is one field, so panels, glass and trim stay together.
  result=p
  for d in blows:
    let v=result-d.at
    let s=dot(v,d.way)
    if s>=d.run:continue
    let (x,y)=(dot(v,d.side),dot(v,d.up))
    let r=hypot(x,y)
    if r>=d.reach:continue
    let lat=1-smoothstep(d.reach*0.28'f32,d.reach,r)
    let far=if s<=0:1'f32 else:(1-s/d.run)*(1-s/d.run)
    let w=lat*far
    let strain=d.deep*w*(1-w)*4 # Most where it is neither carried along nor left alone.
    let fold=min(0.055'f32,strain*0.17'f32)
    let off=if r>1e-4:(d.side*x+d.up*y)*(1/r) else:vec3(0,0,0)
    let free=smoothstep(0,0.25,r)
    let drift=0.35'f32*sin(result[0]*2.3'f32+result[1]*3.1'f32+result[2]*1.7'f32+seed)
    let walls=smoothstep(0,0.18,s) # The folds are across the walls, the creases across the face.
    let around=ridge(arctan2(y,x)*(5/Turn)+seed*0.37'f32+drift)
    result=result+d.way*(d.deep*w-fold*0.8'f32*around*free*(1-walls))+
      off*(free*(strain*0.13'f32+fold*walls*ridge(s/0.34'f32+drift)))

proc crumple*(m:Mesh,place:Pose,dents:openArray[Dent],t:float32,seed=1'u32,longest=0.075'f32):Mesh =
  ## Crush a panel where it was hit. `place` takes the mesh to the struck body's space.
  ## It splits what has to bend to `longest`, in metres, so it can be given a panel as
  ## modelled. Metal out of reach keeps its shape and its polish.
  var live,whole:seq[Blow]
  for d in dents:
    if t<=d.first or dot(d.push,d.push)<1e-8:continue
    let u=clamp((t-d.first)/max(d.last-d.first,0.03),0'f32,1'f32)
    live.add d.blow(u)
    whole.add d.blow
  if live.len==0:return m
  let back=place.invert
  let shift=seed.float32*1.7'f32
  proc reached(a,b:Vec3):bool =
    let (p,q)=(place.point(a),place.point(b))
    let c=(p+q)*0.5'f32
    let near=length(p-q)*0.5'f32
    for d in whole:
      let v=c-d.at
      let s=dot(v,d.way)
      if s<d.run+near and length(v-d.way*s)<d.reach+near:return true
  result=m.finely(longest,reached)
  for i in 0..result.vertices.high:
    let p=place.point(result.vertices[i].rawVec3)
    let q=p.driven(live,shift)
    let went=q-p
    if dot(went,went)<1e-10:continue
    # The surface turns with the metal under it.
    let n=unit(place.aim(result.normals[i].rawVec3))
    let a=unit(cross(n,if abs(n[1])<0.8:vec3(0,1,0) else:vec3(1,0,0)))
    let b=cross(n,a)
    const h=0.012'f32
    let now=cross((p+a*h).driven(live,shift)-(p-a*h).driven(live,shift),(p+b*h).driven(live,shift)-(p-b*h).driven(live,shift))
    result.vertices[i]=Point[Local](back.point(q))
    if dot(now,now)>1e-16:result.normals[i]=Normal[Local](unit(back.aim(unit(now))))
  var kept:seq[array[3,int32]]
  for tri in result.triangles:
    let n=cross(result.vertices[tri[1]].rawVec3-result.vertices[tri[0]].rawVec3,result.vertices[tri[2]].rawVec3-result.vertices[tri[0]].rawVec3)
    if dot(n,n)>=1e-16:kept.add tri
  result.triangles=kept

proc flashes*(r:RagdollTake,least=1500'f32,window=0.045'f32):seq[Flash] =
  ## Contacts worth seeing and hearing, in time order. Each pair of bodies gives at
  ## most one per window, at its hardest instant.
  var open:Table[(int,int),tuple[slot:int,peak:float32]]
  for c in r.touches:
    let t=r.timeOf(c)
    let rush=max(c.speed,length(Vec3(c.slip)))
    let e=0.5'f32*c.impulse*rush
    if e<least*0.1:continue
    let key=(c.a,c.b)
    if key in open and t-result[open[key].slot].t<window:
      let f=addr result[open[key].slot]
      f.energy+=e
      f.speed=max(f.speed,rush)
      if e>open[key].peak:
        open[key].peak=e
        f.at=c.p
        f.normal=c.n
        f.slip=c.slip
    else:
      open[key]=(result.len,e)
      result.add Flash(t:t,at:c.p,normal:c.n,slip:c.slip,energy:e,speed:rush,a:r.nameOf(c.a),b:r.nameOf(c.b))
  var kept:seq[Flash]
  for f in result:
    if f.energy>=least:kept.add f
  kept.sort(proc(a,b:Flash):int=cmp(a.t,b.t))
  kept

proc scraped*(path:proc(t:float32):Vec3,start,stop:float32,who:string,energy=2.2e4'f32,at=14'f32,
              step=0.03'f32):seq[Flash] =
  ## Steel an authored move drags over the road, as contacts for sparks and sound. Energy
  ## is joules a contact at `at` metres a second, and falls with the square of the speed.
  if stop<=start or step<=0:raise newException(ValueError,"A scrape needs time")
  for k in 0..<int((stop-start)/step):
    let t=start+k.float32*step
    let p=path(t)
    var slip=(path(t+step*0.5'f32)-path(t-step*0.5'f32))*(1/step)
    slip[1]=0
    let fast=length(slip)
    if fast<1:continue
    result.add Flash(t:t,at:vec3(p[0],0.05,p[2]),normal:vec3(0,1,0),slip:slip,
      energy:energy*(fast/at)*(fast/at),speed:fast,a:who,b:"ground")

proc scrapBurst*(at,force:Vec3,age:float32,count=24,seed=3'u32,speed=8'f32,size=0.22'f32,
                 floor=0.03'f32,grit=0.35'f32):Mesh =
  ## Bent plates and slivers torn loose. They tumble under gravity, bounce once,
  ## scrape to rest and stay. Nil before the blow.
  if age<=0 or count<=0:return nil
  result=Mesh()
  let n=unit(force)
  for i in 0..<count:
    let r=variation(seed,i)
    let a=r.draw(2)*Turn
    let z=r.draw(3,-0.2,1)
    let h=sqrt(max(0'f32,1-z*z))
    let side=unit(cross(n,if abs(n[1])<0.9:vec3(0,1,0) else:vec3(1,0,0)))
    let up=cross(side,n)
    let v=(n*z+(side*cos(a)+up*sin(a))*(h*0.75'f32)+vec3(0,0.45,0))*(speed*r.draw(4,0.2,1))
    let drop=max(at[1]-floor,0'f32)
    let land=(v[1]+sqrt(v[1]*v[1]+2*gravity*drop))/gravity
    let hop=max(0'f32,(gravity*land-v[1])*0.22'f32)
    let second=2*hop/gravity
    var p:Vec3
    var turns:float32
    let rate=r.draw(5,3,15)
    if age<land:
      p=at+v*age+vec3(0,-0.5*gravity*age*age,0)
      turns=rate*age
    else:
      let s=age-land
      let flat=vec3(v[0],0,v[2])
      let run=flat*(0.173'f32*(1-exp(-min(s,3'f32)*2.6'f32)))
      let y=if s<second:hop*s-0.5'f32*gravity*s*s else:0'f32
      p=vec3(at[0],floor,at[2])+flat*land+run+vec3(0,y,0)
      turns=rate*(land+(1-exp(-s*3.2'f32))/6.4'f32)
    let resting=if age>land:1-exp(-(age-land)*5) else:0'f32
    let turn=spin(360*r.draw(6)+turns*57*(1-resting*0.9'f32)*r.draw(7,0.4,1),turns*40+360*r.draw(8),360*r.draw(9)*(1-resting))
    let tilt=if resting>0.98:spin(6*r.draw(10,-1,1),360*r.draw(8)+turns*40,6*r.draw(11,-1,1)) else:turn
    let narrow=if r.draw(13)<grit:0.3'f32 else:1'f32
    let w=size*r.draw(12,0.25,1)*narrow
    let l=size*r.draw(14,0.5,1.5)
    let bend=l*r.draw(15,-0.3,0.3)
    # Three stations of a creased plate, both faces.
    var pts:array[6,Vec3]
    for j in 0..2:
      let x=(j.float32-1)*l*0.5'f32
      let y=if j==1:bend else:0'f32
      let half=w*0.5'f32*r.draw(uint32(16+j),0.45,1)
      pts[j*2]=p+tilt.aim(vec3(x,y,-half))
      pts[j*2+1]=p+tilt.aim(vec3(x,y,half))
    var low=1e9'f32
    for q in pts:low=min(low,q[1])
    if low<floor*0.4:
      for q in pts.mitems:q[1]+=floor*0.4-low
    for face in 0..1:
      for j in 0..1:
        let quad=[pts[j*2],pts[j*2+1],pts[j*2+3],pts[j*2+2]]
        const thick=0.006'f32
        var m=cross(quad[1]-quad[0],quad[3]-quad[0])
        if dot(m,m)<1e-10:continue
        m=unit(m)*(if face==0:1'f32 else: -1'f32)
        let s=int32(result.vertices.len)
        for q in quad:
          result.vertices.add Point[Local](q+m*thick)
          result.normals.add Normal[Local](m)
          result.uv.add [0'f32,0'f32]
        for t in [[0'i32,1,2],[0'i32,2,3]]:
          let c=cross(quad[t[1]]-quad[t[0]],quad[t[2]]-quad[t[0]])
          if dot(c,c)<=1e-10:continue
          if face==0:result.triangles.add [s+t[0],s+t[1],s+t[2]]
          else:result.triangles.add [s+t[0],s+t[2],s+t[1]]
  if result.triangles.len==0:return nil
