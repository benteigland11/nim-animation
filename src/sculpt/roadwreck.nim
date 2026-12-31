## A road that breaks under heavy characters and stays broken.
##
## Read the loads straight off the choreography with `footfalls`, add the blows
## that are not feet, cut the road once with `breakRoad`, then `emit` it at any
## time. Give the same road to each fighter's `ground` so soles sink with it.
import std/[algorithm,math,sequtils,strutils,tables]
import ./[compose,surface]
import ./[brawl,ragdoll,rows]
import ../../cg/modeling_pavement_break_nim/src/pavement_break_lib as pavementLib
from ../../cg/universal_structural_fingerprint_nim/src/structural_fingerprint_lib import fingerprint
export pavementLib.Pavement,pavementLib.stamp,pavementLib.drag,pavementLib.heightAt

type
  RoadLoad* = pavementLib.Blow ## A stamp or a drag.
  Tread* = object
    ## How hard one machine's soles load the road.
    radius*,depth*,heave*,hop*:float32
    chunks*:int
    throwing*:float32
    landing*:float32   ## Depth multiplier when a leap comes down.
  RoadStock* = object
    top*:Finish        ## The whole surface. Use the same finish as the street around it.
    broken*:Finish     ## Crack walls and undersides.
    dusted*:Finish     ## The surface where it only cracked: some dirt on it.
    strewn*:Finish     ## The surface right by a blow: mostly under dirt.
    scraped*:Finish    ## Ground-up plates at the bottom of a hole or trench.
    earth*:Finish      ## Seen through open joints.
    grit*:array[2,Finish] ## Gravel, dark bits of binder and pale bits of stone.

func tread*(radius,depth:float32,heave=0.45'f32,hop=0.8'f32,chunks=8,throwing=1.8'f32,
            landing=2.2'f32):Tread =
  ## Heave is a share of the depth.
  Tread(radius:radius,depth:depth,heave:heave,hop:hop,chunks:chunks,throwing:throwing,landing:landing)

func footfalls*(f:Fighter,w:Tread):seq[RoadLoad] =
  ## Every planted sole as a stamp and every skidding sole as a drag.
  for side in RigSide:
    for i,s in f.steps[side]:
      let p=s.at+f.skidAt(s.touch)
      let k=if s.air:w.landing else:1'f32
      result.add stamp(p[0],p[2],s.touch,w.radius*(0.75'f32+0.25'f32*k),w.depth*k,w.depth*k*w.heave,
        (if i==0:0'f32 else:w.hop*sqrt(k)),(if i==0:0 else:int(w.chunks.float32*k)),w.throwing*sqrt(k))
    for z in f.skids:
      var k=0
      while k<f.steps[side].high and f.steps[side][k+1].touch<=z.start+0.12'f32:inc k
      let s=f.steps[side][k]
      let a=s.at+f.skidAt(max(z.start,s.touch))
      let b=s.at+f.skidAt(z.stop)
      let d=w.depth*w.landing
      result.add drag(a[0],a[2],b[0],b[2],max(z.start,s.touch),z.stop,w.radius*0.62'f32,d,d*0.8'f32,
        w.hop,w.chunks*5,w.throwing*1.6'f32)

proc skidded*(path:proc(t:float32):Vec3,start,stop:float32,radius=0.42'f32,depth=0.10'f32,heave=0.05'f32,
              hop=0.25'f32,chunks=46,throwing=4'f32,pieces=5):seq[RoadLoad] =
  ## The trench under one claw, wheel or knee that an authored move drags along `path`.
  ## A curved skid needs more pieces. Where the path stands still there is no trench.
  if stop<=start or pieces<1:raise newException(ValueError,"A skid needs time and at least one piece")
  let step=(stop-start)/pieces.float32
  for i in 0..<pieces:
    let t=start+step*i.float32
    let (a,b)=(path(t),path(t+step))
    if hypot(b[0]-a[0],b[2]-a[2])<0.08:continue
    result.add drag(a[0],a[2],b[0],b[2],t,t+step,radius,depth,heave,hop,chunks div pieces,throwing)

proc gouged*(r:RagdollTake,start=0'f32,hop=0.35'f32,rough=1'f32,spare:openArray[string]=[]):seq[RoadLoad] =
  ## Every place the simulated ground gave way, as holes and trenches on a clock
  ## where the take begins at `start`. Bake the take on a `street` first. `spare` names
  ## bodies too light to break it, such as cars that only stand there.
  type Run = object
    p0,p1:Vec3
    t0,t1,depth,radius,speed:float32
  let row=r.plan.every.float32/r.plan.hz.float32
  var open:seq[tuple[body:int,run:Run]]
  var loads:seq[RoadLoad]
  proc close(b:Run) =
    let long=length(b.p1-b.p0)
    let size=min(1'f32,b.depth*3)
    let lumps=int(rough*(5+(b.radius*20+long*14)*size))
    if long<0.55 or b.t1-b.t0<0.03:
      loads.add stamp(b.p1[0],b.p1[2],start+b.t0,b.radius*1.12'f32,b.depth,b.depth*0.42'f32,hop*size,lumps,1.6'f32+7*size+b.speed*0.2'f32)
    else:
      loads.add drag(b.p0[0],b.p0[2],b.p1[0],b.p1[2],start+b.t0,start+b.t1,b.radius,b.depth,b.depth*0.6'f32,
        hop*size,lumps,min(9'f32,1.6'f32+b.speed*0.6'f32))
  var light:seq[int]
  for name in spare:light.add r.plan.massOf(name)
  for g in r.gouges:
    if g.a in light:continue
    let t=g.row.float32*row
    let speed=length(Vec3(g.slip))
    var k= -1
    for i,o in open:
      if o.body==g.a:k=i
    if k>=0:
      let b=open[k].run
      if t-b.t1>0.07 or length(Vec3(g.p)-b.p0)>2.2 or (g.depth>b.depth*1.7'f32 and length(b.p1-b.p0)>0.8):
        b.close
        open.delete k
        k= -1
    if k<0:
      open.add (g.a,Run(p0:g.p,t0:t))
      k=open.high
    let b=addr open[k].run
    b.p1=g.p
    b.t1=t
    b.depth=max(b.depth,g.depth)
    b.radius=max(b.radius,g.radius)
    b.speed=max(b.speed,speed)
  for o in open:o.run.close
  loads

proc breakRoad*(lo,hi:array[2,float32],blows:openArray[RoadLoad],coarse=1.7'f32,seed=1'u32,
                mixed=0.8'f32,ragged=0.2'f32,gravel=26):Pavement =
  ## The breakable rectangle, x and z in metres. Leave a matching hole in the street.
  ## Real rubble is mostly small: `mixed` cuts uneven lumps
  ## instead of even slabs, `ragged` roughens the edges and `gravel` is crumbs for each thrown chunk.
  pavementLib.breakUp(lo,hi,blows,coarse,seed,mixed,ragged,gravel)

proc ground*(road:Pavement):Ground =
  ## The surface for a fighter's soles and shin armour.
  let r=new Pavement
  r[]=road
  result=proc(x,z,t:float32):float32 {.closure,gcsafe,raises:[],noSideEffect.}=r[].heightAt(x,z,t)

type
  Bearer* = object
    ## What one drawn piece belongs to when it meets the ground.
    part*:string    ## Moves up as one. Empty leaves the piece alone.
    on*:string      ## The part it hangs from. It goes up at least as far as that does.
    pit*:string     ## Pieces that press one hole together. Empty never breaks the road.
    dig*:float32    ## The deepest hole it may press, metres.
  Bears* = proc(id:string):Bearer {.closure.}
  Sunk = object
    deep:float32
    lo,hi:array[2,float32]
    m:array[6,float64] ## Depth-weighted: weight, x, z, xx, zz, xz.

proc sunkOf(a:Sculpture,first:int,road:Pavement,t:float32,key:proc(id:string):string):Table[string,Sunk] =
  ## How far each part is under the broken road, and where.
  var id,k:string
  for i in first..<a.pieces.len:
    let p {.cursor.}=a.pieces[i]
    if p.mesh==nil:continue
    var keyed=false
    let c=p.toWorld.cols
    for v in p.mesh.vertices:
      let r=v.rawVec3
      if c[0][1]*r[0]+c[1][1]*r[1]+c[2][1]*r[2]+c[3][1]>= -0.02:continue
      let q=p.toWorld.apply(v).rawVec3
      if not keyed:
        keyed=true
        id=p.id.string
        k=key(id)
      if k.len==0:break
      let deep=min(0'f32,road.heightAt(q[0],q[2],t))-q[1]
      if deep<=0.02:continue
      var s=result.getOrDefault(k,Sunk(lo:[q[0],q[2]],hi:[q[0],q[2]]))
      s.deep=max(s.deep,deep)
      for j,w in [q[0],q[2]]:
        s.lo[j]=min(s.lo[j],w)
        s.hi[j]=max(s.hi[j],w)
      let (w,x,z)=(deep.float64,q[0].float64,q[2].float64)
      for j,u in [w,w*x,w*z,w*x*x,w*z*z,w*x*z]:s.m[j]+=u
      result[k]=s

proc keepAbove*(a:var Sculpture,first:int,road:Pavement,t:float32,bears:Bears,give=0.05'f32):seq[tuple[part:string,up:float32]] {.discardable.} =
  ## Nothing passes through the road: whatever in `a.pieces[first..^1]` is deeper than `give`
  ## under it, holes and all, rides up on it with the rest of its part. It depends on t alone,
  ## so frames can be drawn in any order. Returns how far each part went up. Cut the holes heavy parts should leave with `pressed`.
  let sunk=a.sunkOf(first,road,t,proc(id:string):string=bears(id).part)
  if sunk.len==0:return
  for i in first..<a.pieces.len:
    let b=bears(a.pieces[i].id.string)
    if b.part.len==0:continue
    let up=max(sunk.getOrDefault(b.part).deep,sunk.getOrDefault(b.on).deep)-give
    if up<=0:continue
    a.pieces[i].toWorld.cols[3][1]+=up
    if result.len==0 or result.allIt(it.part!=b.part):result.add (b.part,up)

proc pressed*(frames:proc(t:float32):Sculpture,start,stop:float32,road:Pavement,bears:Bears,
              hz=24'f32,least=0.06'f32):seq[RoadLoad] =
  ## The holes a drawn machine must leave, for wherever its armour goes under a road that did
  ## not break there. The solver only knows its plain shapes. Break the road again with these.
  type Run=object
    from0,last:float32
    s:Sunk
  var open:Table[string,Run]
  var dig:Table[string,float32]
  var loads:seq[RoadLoad]
  proc shut(k:string,r:Run) =
    let deep=min(r.s.deep,dig[k])
    let m=r.s.m
    let (x,z)=(m[1]/m[0],m[2]/m[0])
    let (xx,zz,xz)=(m[3]/m[0]-x*x,m[4]/m[0]-z*z,m[5]/m[0]-x*z)
    # The middle, the way it lies, and half its length and width, as if it were a bar.
    let turn=0.5*arctan2(2*xz,xx-zz)
    let far=sqrt(max(0.0,((xx-zz)/2)^2+xz*xz))
    let long=sqrt(3*max(0.0,(xx+zz)/2+far)).float32
    let wide=sqrt(3*max(0.0,(xx+zz)/2-far)).float32
    let radius=clamp(wide*1.6'f32+0.3'f32,0.4,1.5)
    let reach=max(0'f32,min(long,2.2'f32)-radius*0.3'f32)
    let (dx,dz)=(cos(turn).float32*reach,sin(turn).float32*reach)
    let t=if r.from0<=start:start-9 else:r.from0-1/hz
    # All of it lands at once, so the far end is no later than the near one.
    loads.add drag(x.float32-dx,z.float32-dz,x.float32+dx,z.float32+dz,t,t+(if reach>0.05:0.001'f32 else:0'f32),
      radius,deep,deep*0.3'f32,deep,int(60*deep),1.5'f32+4*deep)
  let key=proc(id:string):string=
    let b=bears(id)
    if b.dig>0 and b.pit.len>0:
      dig[b.pit]=b.dig
      result=b.pit
  for n in 0..int((stop-start)*hz):
    let t=start+n.float32/hz
    for k,s in frames(t).sunkOf(0,road,t,key):
      if s.deep<least:continue
      if k in open:
        var r=open[k]
        var both=r.s
        for j in 0..1:
          both.lo[j]=min(both.lo[j],s.lo[j])
          both.hi[j]=max(both.hi[j],s.hi[j])
        both.deep=max(both.deep,s.deep)
        for j in 0..5:both.m[j]+=s.m[j]
        # It has moved on: that hole is finished, and the next one starts.
        if t-r.last<2.5'f32/hz and max(both.hi[0]-both.lo[0],both.hi[1]-both.lo[1])<=max(1.8'f32,1.3'f32*max(r.s.hi[0]-r.s.lo[0],r.s.hi[1]-r.s.lo[1])):
          open[k]=Run(from0:r.from0,last:t,s:both)
          continue
        shut(k,r)
      open[k]=Run(from0:t,last:t,s:s)
  for k,r in open:shut(k,r)
  loads

proc rubbleDye*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  ## Crushed stone in dark binder. `wreckGlsl` is the same on the graphics card.
  r.dye=r.dye*(1+0.6*valueNoise3(p.position.rawVec3*38,411))
proc dustedDye*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=lerp(r.dye,vec3(0.155,0.141,0.121),0.3)
proc strewnDye*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=lerp(r.dye,vec3(0.155,0.141,0.121),0.75)

func argumentNames(hook:string):seq[(string,string)] =
  ## A film names the hook's arguments as it likes. Follow it.
  let list=hook[hook.find('(')+1..<hook.find(')')].split(',')
  const ours=["","worldAt","","dyeAt","roughAt","metalAt","coatAt"]
  for i,name in ours:
    if name.len>0:result.add (name,list[i].strip.split(' ')[^1])

func wreckGlsl*(street:string,first:int,road=1):string =
  ## Adds broken road to a film's `evalProceduralMaterial`. List `rubbleDye,dustedDye,strewnDye`
  ## in `shaderBindings` from place `first` (the first binding is 1). `road` is the
  ## street's own number there: dirt lies on top of whatever that draws.
  const open="inout vec3 N) {\n"
  doAssert street.count(open)==1 and street.strip.endsWith("}")
  let body=street.strip
  let id=body[body.find("(uint ")+6..<body.find(",")]
  body[0..<body.len-1].replace(open,open & """
  uint wreck=ID>=FIRSTu&&ID<=FIRSTu+2u?ID-FIRSTu+1u:0u;
  if(wreck>1u)ID=ROADu;
""".multiReplace(("ID",id),("FIRST",$first),("ROAD",$road))) & """
  if(wreck==1u){
    // Stones of two sizes in dark binder.
    float big=valueNoise3(worldAt*31.,411u);
    float fine=valueNoise3(worldAt*88.,412u);
    float stone=smoothstep(.02,.34,big)*.7+smoothstep(.1,.5,fine)*.45;
    dyeAt*=.55+1.15*stone+.35*fbm3(worldAt*1.9,3,415u);
    roughAt=.93; metalAt=0.; coatAt=0.;
    N=normalize(N+.42*vec3(big,valueNoise3(worldAt*31.,413u),valueNoise3(worldAt*31.,414u))
                 +.30*vec3(fine,valueNoise3(worldAt*88.,416u),valueNoise3(worldAt*88.,417u)));
  } else if(wreck>1u){
    float drift=fbm3(worldAt*vec3(1.6,1.6,1.6),4,421u)+.22*valueNoise3(worldAt*17.,422u);
    float under=wreck==3u?smoothstep(-.42,.02,drift):.75*smoothstep(-.02,.42,drift);
    float grain=valueNoise3(worldAt*95.,423u);
    float bit=smoothstep(.34,.55,valueNoise3(worldAt*46.,424u))*under;
    dyeAt=mix(dyeAt,vec3(.155,.141,.121)*(1.+.45*grain)+.09*bit,under*.9);
    roughAt=mix(roughAt,.94,under); metalAt*=1.-under; coatAt*=1.-under;
    N=normalize(mix(N,normalize(N+vec3(.34*grain+.4*bit,0.,.34*valueNoise3(worldAt*95.,425u))),under));
  }
}
""".multiReplace(argumentNames(body))

func roadStock*(top:Finish,broken=vec3(0.105,0.098,0.090),scraped=vec3(0.150,0.138,0.122),
                earth=vec3(0.050,0.039,0.029)):RoadStock =
  result=RoadStock(top:top,broken:enamel(broken,0,0.93),scraped:enamel(scraped,0,0.93),earth:enamel(earth,0,1),
    dusted:top,strewn:top,grit:[enamel(vec3(0.060,0.057,0.054),0,0.9),enamel(vec3(0.21,0.196,0.175),0,0.9)])
  result.broken.shader=rubbleDye
  result.scraped.shader=rubbleDye
  result.dusted.shader=dustedDye
  result.strewn.shader=strewnDye

proc face(m:Mesh,poly:openArray[Vec3]) =
  var n=vec3(0,0,0)
  for i in 1..<poly.high:n=n+cross(poly[i]-poly[0],poly[i+1]-poly[0])
  if dot(n,n)<1e-14:return
  n=unit(n)
  let k=int32(m.vertices.len)
  for p in poly:
    m.vertices.add Point[Local](p)
    m.normals.add Normal[Local](n)
    m.uv.add [0'f32,0'f32]
  for i in 1..<poly.high:
    let c=cross(poly[i]-poly[0],poly[i+1]-poly[0])
    if dot(c,c)>1e-13:m.triangles.add [k,k+int32(i),k+int32(i)+1]

proc fan(m:Mesh,middle:Vec3,n:Vec3,rim:openArray[Vec3]) =
  ## A ragged plate's top. Its edge is not convex, so it hangs together at the middle.
  let k=int32(m.vertices.len)
  m.vertices.add Point[Local](middle)
  for p in rim:m.vertices.add Point[Local](p)
  for i in 0..rim.len:
    m.normals.add Normal[Local](n)
    m.uv.add [0'f32,0'f32]
  for i in 0..rim.high:
    let j=(i+1) mod rim.len
    let c=cross(rim[i]-middle,rim[j]-middle)
    if dot(c,c)>1e-13:m.triangles.add [k,k+1+int32(i),k+1+int32(j)]

type
  RoadParts=array[8,Mesh] ## top, dusted, strewn, broken, scraped, bed, grit, gravel.
  Lump=object
    ## Part of the road that is drawn and kept as one.
    plates:seq[int]
    chunks:seq[array[2,int]]
    crumbs:seq[int]
    lies:float32                 ## From here on none of its loose bits is flying.
    stirs:seq[array[2,float32]]  ## When the ground under it moves, in order, not touching.
    held:float32
    parts:RoadParts
  RoadWorks* = ref object
    ## A broken road in lumps, so that what lies still is made once. See `roadWorks`.
    road:Pavement
    lumps:seq[Lump]
  Floors=Table[int32,PlateState]

const partNames=["top","dusted","strewn","broken","scraped","bed","grit","gravel"]
func newParts():RoadParts=
  for m in result.mitems:m=Mesh()

proc layPlate(m:RoadParts,road:Pavement,i:int,s:PlateState,t,thick:float32,low,mid,high,under:var seq[Vec3]) =
  ## One plate with broken edges, and the churned ground under it.
  template p:untyped=road.plates[i]
  let n=vec3(s.normal[0],s.normal[1],s.normal[2])
  let at=vec3(p.centre[0]+s.offset[0],s.offset[1],p.centre[1]+s.offset[2])
  let c=cos(s.yaw)*s.shrink
  let d=sin(s.yaw)*s.shrink
  let whole=s.shrink>=1
  high.setLen 0
  for v in p.outline:
    let x=v[0]*c+v[1]*d
    let z=v[1]*c-v[0]*d
    # Stay on the tilted plane straight above the plan position.
    high.add at+vec3(x,-(n[0]*x+n[2]*z)/n[1],z)
  m[if s.crush>0.62'f32:4 elif whole:0 elif s.crack>0.62'f32:2 else:1].fan(at,n,high)
  if whole:return
  # The surface course breaks clean, the stone under it crumbles back and spills out.
  low.setLen 0
  mid.setLen 0
  under.setLen 0
  let r=variation(uint32(i)+71,0)
  for j,q in high:
    let outward=unit(vec3(q[0]-at[0],0,q[2]-at[2]))
    let k=uint32(j*4)
    mid.add q-n*(thick*r.draw(k,0.28,0.55))+outward*r.draw(k+1,-0.028,0.004)
    low.add q-n*(thick*r.draw(k+2,0.9,1.25))+outward*r.draw(k+3,-0.02,0.035)
    let v=p.outline[j]
    let h=road.bedAt(i,v,t)
    under.add vec3(p.centre[0]+v[0],h-thick-0.15'f32*max(0'f32,-h),p.centre[1]+v[1])
  for j in 0..high.high:
    let k=(j+1) mod high.len
    m[3].face([high[j],mid[j],mid[k]])
    m[3].face([high[j],mid[k],high[k]])
    m[4].face([mid[j],low[j],low[k]])
    m[4].face([mid[j],low[k],mid[k]])
  let h=road.bedAt(i,[0'f32,0],t)
  m[5].fan(vec3(p.centre[0],h-thick-0.15'f32*max(0'f32,-h),p.centre[1]),vec3(0,1,0),under)

proc layChunk(m:RoadParts,c:Chunk) =
  let turn=spin(c.spin[0]*360/Turn,c.spin[1]*360/Turn,c.spin[2]*360/Turn)
  let at=vec3(c.at[0],c.at[1],c.at[2])
  let r=variation(c.seed,0)
  # A chipped lump: two uneven rings between two off-centre peaks. Road breaks into
  # flat bits more than round ones.
  const n=7
  let flat=r.draw(50,0.45,1.05)
  let slim=r.draw(51,0.55,1)
  var up,down:array[n,Vec3]
  for k in 0..<n:
    let b= -(k.float32+r.draw(uint32(k),-0.38,0.38))/n.float32*Turn
    let g=c.size*r.draw(uint32(k+10),0.6,1.25)
    let h=c.size*r.draw(uint32(k+20),0.12,0.42)
    up[k]=at+turn.aim(vec3(cos(b)*g*r.draw(uint32(k+60),0.6,0.95),h*flat,sin(b)*g*0.8'f32*slim))
    down[k]=at+turn.aim(vec3(cos(b+0.2'f32)*g,(h-c.size*r.draw(uint32(k+30),0.35,0.7))*flat,sin(b+0.2'f32)*g*slim))
  let peak=at+turn.aim(vec3(r.draw(40,-0.3,0.3),r.draw(41,0.34,0.5)*flat,r.draw(42,-0.3,0.3)*slim)*c.size)
  let foot=at+turn.aim(vec3(r.draw(43,-0.2,0.2),-0.42*flat,r.draw(44,-0.2,0.2)*slim)*c.size)
  let m=if r.draw(9)<0.45:m[3] else:m[4]
  for k in 0..<n:
    let j=(k+1) mod n
    m.face([peak,up[k],up[j]])
    m.face([foot,down[j],down[k]])
    m.face([up[k],down[k],down[j]])
    m.face([up[k],down[j],up[j]])

proc layCrumb(m:RoadParts,road:Pavement,i:int,floors:var Floors,t:float32) =
  template c:untyped=road.crumbs[i]
  if t<=c.born:return
  if c.plate notin floors:floors[c.plate]=road.stateAt(c.plate.int,t)
  let s=road.crumbAt(i,floors[c.plate],t)
  if not s.thrown:return
  let r=variation(c.seed,0)
  let at=vec3(s.at[0],s.at[1],s.at[2])
  let turn=r.draw(0)*Turn+s.turned
  let tip=vec3(r.draw(1,-0.3,0.3),r.draw(2,0.5,0.95),r.draw(3,-0.3,0.3))*c.size
  # Three-sided chips. At this size nobody can count the faces.
  var rim:array[3,Vec3]
  for k in 0..2:
    let b=turn-(k.float32+r.draw(uint32(k+4),-0.2,0.2))/3*Turn
    rim[k]=at+vec3(cos(b),r.draw(uint32(k+8),-0.3,0.25),sin(b))*(c.size*r.draw(uint32(k+12),0.7,1.35))
  let m=m[6+ord(r.draw(16)<0.4)]
  for k in 0..2:
    m.face([at+tip,rim[k],rim[(k+1) mod 3]])
    m.face([at-tip*0.8'f32,rim[(k+1) mod 3],rim[k]])

proc draw(l:Lump,m:RoadParts,road:Pavement,t,thick:float32) =
  var low,mid,high,under:seq[Vec3]
  var floors:Floors
  for i in l.plates:m.layPlate(road,i,road.stateAt(i,t),t,thick,low,mid,high,under)
  for q in l.chunks:
    let c=road.chunkAt(q[0],q[1],t)
    if c.thrown:m.layChunk(c.chunk)
  for i in l.crumbs:m.layCrumb(road,i,floors,t)

proc put(a:var Sculpture,site:Mount,m:RoadParts,stock:RoadStock,ending="") =
  for k,finish in [stock.top,stock.dusted,stock.strewn,stock.broken,stock.scraped,stock.scraped,stock.grit[0],stock.grit[1]]:
    if m[k].triangles.len>0:a.put(site,partNames[k] & ending,m[k],finish,moveBy(0,0,0))
proc putEarth(a:var Sculpture,site:Mount,road:Pavement,stock:RoadStock) =
  let w=vec3(road.hi[0]-road.lo[0],0.1,road.hi[1]-road.lo[1])
  a.put(site,"earth",blockMesh(w),stock.earth,moveBy((road.lo[0]+road.hi[0])*0.5,-1.35,(road.lo[1]+road.hi[1])*0.5))

proc emit*(a:var Sculpture,road:Pavement,t:float32,stock:RoadStock,thick=0.13'f32,name="road") =
  ## Plates with broken edges, lumps, gravel, and the churned ground under them. A film
  ## draws the same road many times over: give it `roadWorks`, which only makes what moves.
  let m=newParts()
  var all:Lump
  for i in 0..road.plates.high:all.plates.add i
  for j,b in road.blows:
    if t<=b.start:continue
    for i in 0..<b.chunks:all.chunks.add [j,i]
  for i in 0..road.crumbs.high:all.crumbs.add i
  all.draw(m,road,t,thick)
  let site=root().child(name,moveBy(0,0,0))
  a.putEarth(site,road,stock)
  a.put(site,m,stock)

proc roadWorks*(road:Pavement,tile=2.5'f32,batch=0.25'f32):RoadWorks =
  ## The road in square lumps of plates, and lumps of loose bits that come to rest together.
  ## A lump that nothing is moving is drawn from the same meshes every time, so neither the
  ## film nor the card has to do any work for it. What a time looks like never depends on
  ## which times were drawn before. Loose bits are held within half a millimetre.
  result=RoadWorks(road:road)
  let across=int(ceil((road.hi[0]-road.lo[0])/tile))
  func tileOf(x,z:float32):int=
    int(clamp((z-road.lo[1])/tile,0'f32,1e4'f32))*across+int(clamp((x-road.lo[0])/tile,0'f32,across.float32-1))
  var plates:OrderedTable[int,Lump]
  for i,p in road.plates:
    let k=tileOf(p.centre[0],p.centre[1])
    var l=addr plates.mgetOrPut(k,Lump(lies: -1e9))
    l.plates.add i
    l.stirs.add road.stirsOf(i)
  # A bit lies down at the end of its batch, on ground that others may move later.
  var loose:OrderedTable[(int,int),Lump]
  template lying(rest:float32,x,z:float32):ptr Lump =
    let n=int(floor(rest/batch))+1
    addr loose.mgetOrPut((n,int(x/tile/3)*4096+int(z/tile/3)),Lump(lies:n.float32*batch))
  for j,b in road.blows:
    for i in 0..<b.chunks:
      let (rest,at)=road.chunkRests(j,i)
      let l=lying(rest,at[0],at[1])
      l.chunks.add [j,i]
      l.stirs.add road.stirsAt(at)
  for i,c in road.crumbs:
    let at=c.resting
    let l=lying(road.crumbRests(i),at[0],at[1])
    l.crumbs.add i
    l.stirs.add road.stirsOf(c.plate.int)
  loose.sort(proc(a,b:((int,int),Lump)):int=cmp(a[0],b[0]))
  for l in plates.values:result.lumps.add l
  for l in loose.values:result.lumps.add l
  for l in result.lumps.mitems:
    l.held=NaN
    l.stirs.sort(proc(a,b:array[2,float32]):int=cmp(a[0],b[0]))
    var merged:seq[array[2,float32]]
    for s in l.stirs:
      if merged.len>0 and s[0]<=merged[^1][1]:merged[^1][1]=max(merged[^1][1],s[1])
      else:merged.add s
    l.stirs=merged

type
  Drawn = object
    ## What one core made of one lump. Plain memory, so that nothing belonging to a
    ## thread that has ended is left in the picture.
    sizes:array[8,array[2,int]]  ## Vertices and triangles of each part.
    room:pointer
  Chore = tuple[lump:int,t:float32]

const vertexBytes=sizeof(Point[Local])+sizeof(Normal[Local])+sizeof(array[2,float32])

# Made on one thread and let go on another. Nim's own allocator holds on to such blocks, which
# cost a film 16 MB a pass.
proc takeRoom(bytes:csize_t):pointer {.importc:"malloc",header:"<stdlib.h>".}
proc giveBack(p:pointer) {.importc:"free",header:"<stdlib.h>".}

proc pack(m:RoadParts):Drawn =
  var bytes=0
  for k,q in m:
    result.sizes[k]=[q.vertices.len,q.triangles.len]
    bytes+=q.vertices.len*vertexBytes+q.triangles.len*sizeof(array[3,int32])
  if bytes==0:return
  result.room=takeRoom(bytes.csize_t)
  if result.room==nil:raise newException(OutOfMemDefect,"No room for a road lump")
  var at=cast[uint](result.room)
  template lay(values:untyped)=
    if values.len>0:
      copyMem(cast[pointer](at),unsafeAddr values[0],values.len*sizeof(values[0]))
      at+=uint(values.len*sizeof(values[0]))
  for q in m:
    lay q.vertices
    lay q.normals
    lay q.uv
    lay q.triangles

proc unpack(m:RoadParts,drawn:openArray[Drawn]) =
  ## The lumps one after another, just as if they had been drawn into `m` in turn.
  for k,q in m:
    var v,f=0
    for d in drawn:
      v+=d.sizes[k][0]
      f+=d.sizes[k][1]
    q.vertices.setLen v
    q.normals.setLen v
    q.uv.setLen v
    q.triangles.setLen f
  var v0,f0:array[8,int]
  for d in drawn:
    var at=cast[uint](d.room)
    template take(values:untyped,first,count:int)=
      if count>0:
        copyMem(addr values[first],cast[pointer](at),count*sizeof(values[0]))
        at+=uint(count*sizeof(values[0]))
    for k,q in m:
      let (v,f)=(d.sizes[k][0],d.sizes[k][1])
      take q.vertices,v0[k],v
      take q.normals,v0[k],v
      take q.uv,v0[k],v
      take q.triangles,f0[k],f
      if v0[k]>0:
        for tri in q.triangles.toOpenArray(f0[k],f0[k]+f-1).mitems:
          for c in tri.mitems:c+=v0[k].int32
      v0[k]+=v
      f0[k]+=f

proc drawAll(works:RoadWorks,chores:openArray[Chore],thick:float32):seq[Drawn] =
  ## Every lump on whichever core is free. A lump looks the same whoever draws it.
  result=newSeq[Drawn](chores.len)
  if chores.len==0:return
  let todo=cast[ptr UncheckedArray[Chore]](unsafeAddr chores[0])
  let done=cast[ptr UncheckedArray[Drawn]](addr result[0])
  let lumps=cast[ptr UncheckedArray[Lump]](addr works.lumps[0])
  let road=addr works.road
  let count=chores.len
  var next=0
  let turn=addr next
  try:
    acrossRows(min(count,12),proc(first,past:int) {.gcsafe,raises:[ValueError].} =
      while true:
        let i=atomicFetchAdd(turn,1,ATOMIC_RELAXED)
        if i>=count:break
        let m=newParts()
        try:
          {.cast(gcsafe).}:lumps[todo[i].lump].draw(m,road[],todo[i].t,thick)
        except Exception as e:raise newException(ValueError,"Road lump " & $todo[i].lump & ": " & e.msg)
        done[i]=m.pack
    ,least=1)
  except ValueError:
    for d in result:
      if d.room!=nil:giveBack(d.room)
    raise

proc emit*(a:var Sculpture,works:RoadWorks,t:float32,stock:RoadStock,thick=0.13'f32,name="road") =
  ## The same road at the same time as the plain one.
  let site=root().child(name,moveBy(0,0,0))
  a.putEarth(site,works.road,stock)
  # What has to be made now: the lumps still flying first, then those that something is
  # moving, and those that have come to rest since they were last made.
  var flying,others:seq[Chore]
  var ways=newSeq[int8](works.lumps.len) # 0 flying, 1 stirred, 2 just come to rest, 3 kept.
  for n,l in works.lumps.mpairs:
    if t<l.lies:
      flying.add (n,t)
      continue
    # Still since then: the last thing to move it, or when it came to rest.
    var still=l.lies
    var stirred=false
    for s in l.stirs:
      if t<=s[0]:break
      if t<s[1]:stirred=true
      still=max(still,s[1])
    if stirred:
      ways[n]=1
      l.held=NaN
      others.add (n,t)
    elif l.held!=still:
      ways[n]=2
      l.held=NaN # Until it is really there.
      others.add (n,still)
    else:ways[n]=3
  let whole=fingerprint((works.road.lo,works.road.hi,thick))
  let drawn=works.drawAll(flying & others,thick)
  defer:
    for d in drawn:
      if d.room!=nil:giveBack(d.room)
  var at=flying.len
  for n,l in works.lumps.mpairs:
    if ways[n]==0:continue
    if ways[n]==3:
      a.put(site,l.parts,stock,"." & $n)
      continue
    let m=newParts()
    m.unpack(drawn.toOpenArray(at,at))
    if ways[n]==2:
      l.parts=m
      l.held=others[at-flying.len].t
      for q in m:
        if q.triangles.len>0:q.keep
    # A plate nothing has moved yet is flat street from edge to edge. Its joints cannot be seen.
    if m[0].triangles.len>0:m[0].keep(whole)
    a.put(site,m,stock,"." & $n)
    inc at
  let live=newParts()
  live.unpack(drawn.toOpenArray(0,flying.high))
  a.put(site,live,stock,".flying")

proc putSlab*(a:var Sculpture,at:Pose,size:Vec3,stock:RoadStock,name="slab",seed=1'u32) =
  ## One plate of the road torn loose, to stand on end, drive up or throw. `at` is the
  ## middle of its near edge, on the surface; it runs `size` across, thick and along +z.
  ## The surface keeps the street's own finish and all four sides are broken.
  let r=variation(seed,0)
  var rim:seq[array[2,float32]] # Clockwise from above, the winding of the road's plates.
  proc side(x0,z0,x1,z1:float32) =
    let long=hypot(x1-x0,z1-z0)
    let n=max(2,int(long/0.4))
    for k in 0..<n:
      let u=(k.float32+(if k>0:r.draw(uint32(rim.len),-0.3,0.3) else:0))/n.float32
      let bite=r.draw(uint32(rim.len+100),0,0.16) # Always inward, so the size given is the most it takes up.
      let (nx,nz)=((z1-z0)/long,-(x1-x0)/long)
      rim.add [lerp(x0,x1,u)+nx*bite,lerp(z0,z1,u)+nz*bite]
  let w=size[0]/2
  side(-w,0,-w,size[2])
  side(-w,size[2],w,size[2])
  side(w,size[2],w,0)
  side(w,0,-w,0)
  var ring:array[4,seq[Vec3]] # The surface, the base course under it, the rubble under that, the bottom.
  for i,v in rim:
    let inward=unit(vec3(-v[0],0,size[2]/2-v[1]))
    for k,drop in [0'f32,0.32,0.62,1]:
      let deep=if k==0:0'f32 else:r.draw(uint32(i*4+k+300),-0.05,0.13)+0.05'f32*k.float32
      let y= -size[1]*(drop+(if k in {1,2}:r.draw(uint32(i*4+k+700),-0.09,0.09) else:0'f32))
      ring[k].add vec3(v[0],y,v[1])+inward*deep
  let top=Mesh()
  let wall=Mesh()
  let worn=Mesh()
  let middle=vec3(0,0,size[2]/2)
  for i in 0..rim.high:
    let j=(i+1) mod rim.len
    top.face([middle,ring[0][i],ring[0][j]])
    worn.face([middle-vec3(0,size[1],0),ring[3][j],ring[3][i]])
    for k in 0..2:
      # Triangles: four jittered corners are not flat.
      let m=if k==0:wall else:worn
      m.face([ring[k][i],ring[k+1][i],ring[k+1][j]])
      m.face([ring[k][i],ring[k+1][j],ring[k][j]])
  let site=root().child(name,at)
  a.put(site,"top",top,stock.top,moveBy(0,0,0))
  a.put(site,"broken",wall,stock.broken,moveBy(0,0,0))
  a.put(site,"scraped",worn,stock.scraped,moveBy(0,0,0))
