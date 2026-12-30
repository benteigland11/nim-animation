## Ordinary cars that hold up next to a hero: a sedan, a taxi, an SUV and a van. One body
## surface is measured from a few curves, then cut along its shut lines into panels with
## turned-in edges. Lamps and grilles are wells in it, the glass has an interior behind it,
## and the doors, bonnet and boot are on hinges.
##
## `cityCar(body)` builds one, once. `put` places it: steering, wheel spin, brake lights, who
## is driving, which doors hang open, where it was dented and which windows have gone.
##
## Metres. The road is y=0, the middle of the car is z=0 and its nose points along +Z, so +X
## is its left, the driver's side.
import std/[math,algorithm,sequtils]
import ./[api,forms,plating,wreckage]
from ./surface import lerp,smoothstep
from ./brawl import spin,point,aim,invert
from ./motorist import Body,outside
from ../../cg/modeling_automotive_body_nim/src/automotive_body_lib import buildSpokeRimMesh
from ./auto_body import toSculptAutoMesh
export Body

type
  CarTrim* {.pure.} = enum
    paint,glass,gloss,black,chrome,under,reflector,lens,lamp,tail,brake,amber,white,rubber,rim,cloth,card,sign,ink,skin,coat
  CarPart* = object
    name*:string
    group*:string   ## Moves with this door, bonnet or boot, "driver", or "" for the shell.
    trim*:CarTrim
    mesh*:Mesh      ## In the car's space. A wheel's is about its own axle.
    wheel*:int      ## 0 and 1 in front, left first. -1 if it is not on a wheel.
  Hinge* = object
    group*:string
    at*,axis*:Vec3
    swing*:float32  ## Degrees, all the way open.
  CityCar* = object
    body*:Body
    parts*:seq[CarPart]
    hinges*:seq[Hinge]
    hubs*:array[4,Vec3]
  Bodywork* = ref object
    ## One car's own bent panels, kept from picture to picture. Give each car its own in
    ## `CarState.bodywork`; without one the panels are pushed in again every time.
    dents:seq[Dent]
    seed:uint32
    panels:seq[Mesh]
  CarState* = object
    steer*:float32            ## Degrees, left is positive.
    rolled*:array[4,float32]  ## How far each wheel has turned, in radians.
    sunk*:array[4,float32]    ## Metres each wheel is up into its arch.
    braking*,lit*:bool
    driver*:bool
    open*:seq[tuple[group:string,share:float32]]
    dents*:seq[Dent]          ## In the car's space.
    bodywork*:Bodywork        ## Optional: where to keep the panels once they stop bending.
    gone*:seq[string]         ## Windows that have shattered, by group and name.
  Keys=seq[array[2,float32]]
  Shape=object
    front,rear,half,noseDepth,tailDepth,square,shoulder,sill,rake,tuck:float32
    top:Keys                  ## Height of the shoulder, tail to nose.
    axle:array[2,float32]
    wheel,arch,track,wide:float32
    glassFront,glassRear:float32          ## Where the screens meet the body.
    roofFront,roofRear,roofHalf,height:float32
    doors:seq[float32]                    ## Shut lines along the side, front to back.
    rows:int                              ## Doors on each side.
    seat:float32
    cladding:bool

const n0=2.7'f32 ## How square the corners are, seen from above.

func at(k:Keys,z:float32):float32 =
  ## Through every key, without overshooting one.
  if z<=k[0][0]:return k[0][1]
  if z>=k[^1][0]:return k[^1][1]
  func slope(i:int):float32 =
    if i==0 or i==k.high:return 0
    let a=(k[i][1]-k[i-1][1])/(k[i][0]-k[i-1][0])
    let b=(k[i+1][1]-k[i][1])/(k[i+1][0]-k[i][0])
    if a*b<=0:0'f32 else:2*a*b/(a+b)
  for i in 1..k.high:
    if z<=k[i][0]:
      let h=k[i][0]-k[i-1][0]
      let u=(z-k[i-1][0])/h
      let (u2,u3)=(u*u,u*u*u)
      return (2*u3-3*u2+1)*k[i-1][1]+(u3-2*u2+u)*h*slope(i-1)+(3*u2-2*u3)*k[i][1]+(u3-u2)*h*slope(i)

func shapeOf(b:Body):Shape =
  case b
  of sedan,taxi:
    Shape(front:2.40,rear: -2.40,half:0.91,noseDepth:0.52,tailDepth:0.40,square:n0,shoulder:0.075,sill:0.21,rake:0.13,tuck:0.055,
      top: @[[-2.40'f32,0.99],[-1.7'f32,1.025],[-0.6'f32,0.985],[0.6'f32,0.955],[1.1'f32,0.935],[1.75'f32,0.865],[2.15'f32,0.775],[2.40'f32,0.70]],
      axle:[1.42'f32,-1.38],wheel:0.335,arch:0.385,track:0.80,wide:0.225,glassFront:1.12,glassRear: -1.86,
      roofFront:0.36,roofRear: -1.02,roofHalf:0.60,height:1.47,doors: @[0.92'f32,-0.13,-1.16],rows:2,seat:0.50)
  of suv:
    Shape(front:2.45,rear: -2.48,half:0.98,noseDepth:0.46,tailDepth:0.30,square:3.1,shoulder:0.075,sill:0.31,rake:0.10,tuck:0.05,
      top: @[[-2.48'f32,1.17],[-1.0'f32,1.16],[0.6'f32,1.12],[1.1'f32,1.10],[1.8'f32,1.04],[2.2'f32,0.97],[2.45'f32,0.90]],
      axle:[1.47'f32,-1.43],wheel:0.385,arch:0.45,track:0.84,wide:0.255,glassFront:1.16,glassRear: -2.34,
      roofFront:0.46,roofRear: -2.02,roofHalf:0.70,height:1.80,doors: @[0.94'f32,-0.12,-1.12],rows:2,seat:0.72,cladding:true)
  of van:
    Shape(front:2.88,rear: -2.88,half:1.03,noseDepth:0.55,tailDepth:0.16,square:3.4,shoulder:0.06,sill:0.33,rake:0.14,tuck:0.03,
      top: @[[-2.88'f32,1.30],[1.2'f32,1.28],[1.75'f32,1.24],[2.3'f32,1.10],[2.88'f32,0.93]],
      axle:[1.88'f32,-1.72],wheel:0.37,arch:0.43,track:0.87,wide:0.235,glassFront:2.02,glassRear: -2.80,
      roofFront:1.18,roofRear: -2.72,roofHalf:0.87,height:2.46,doors: @[1.42'f32,0.42,-0.92],rows:1,seat:0.95,cladding:true)

# ------------------------------------------------ The surface everything is cut from
type Ring=object ## A rounded rectangle seen from above.
  front,rear,half,df,dr,n:float32
func walk(r:Ring,k:float32):tuple[x,z,nx,nz:float32] =
  ## Round it from the middle of the nose, 0, by the left side, 1 to 2, to the middle of the
  ## tail, 3, and back up the right.
  var u=k-6*floor(k/6)
  let side=if u>3: -1'f32 else:1'f32
  if u>3:u=6-u
  let p=2/r.n
  if u<=1:
    let a=u*PI.float32/2
    let (s,c)=(max(sin(a),0),max(cos(a),0))
    result=(r.half*pow(s,p),r.front-r.df+r.df*pow(c,p),pow(s,2-p)/r.half,pow(c,2-p)/r.df)
  elif u<=2:result=(r.half,lerp(r.front-r.df,r.rear+r.dr,u-1),1'f32,0'f32)
  else:
    let a=(u-2)*PI.float32/2
    let (s,c)=(max(sin(a),0),max(cos(a),0))
    result=(r.half*pow(c,p),r.rear+r.dr-r.dr*pow(s,p),pow(c,2-p)/r.half,-pow(s,2-p)/r.dr)
  let l=max(hypot(result.nx,result.nz),1e-6)
  result.x*=side
  result.nx*=side/l
  result.nz/=l
func beside(r:Ring,z:float32):float32=1+(r.front-r.df-z)/(r.front-r.df-r.rear-r.dr) ## Where along the side that is.
func edgeZ(r:Ring,x:float32,ahead:bool):float32 =
  let e=pow(max(0'f32,1-pow(min(1'f32,abs(x)/r.half),r.n)),1/r.n)
  if ahead:r.front-r.df+r.df*e else:r.rear+r.dr-r.dr*e

func hull(s:Shape):Ring=Ring(front:s.front,rear:s.rear,half:s.half,df:s.noseDepth,dr:s.tailDepth,n:s.square)
func archAt(s:Shape,z:float32):float32 =
  for a in s.axle:
    let d=abs(z-a)
    if d<s.arch:return s.wheel+sqrt(s.arch*s.arch-d*d)
func wall(s:Shape,k,h:float32):Vec3 =
  ## The body side, the bumpers and the shoulder. `h` is 0 at the sill, 0.8 where the
  ## shoulder starts to turn over and 1 where it lies flat.
  let q=s.hull.walk(k)
  let facing=q.nz*q.nz
  let rake=(if q.nz>0:s.rake else:s.rake*0.45)*facing
  let yt=s.top.at(q.z-q.nz*(s.shoulder+rake))
  let straight=yt-s.shoulder
  var y,off:float32
  if h<=0.8:
    y=lerp(s.sill,straight,h/0.8)
    let low=max(0'f32,1-(y-s.sill)/0.24)
    off=s.tuck*low*low
    # Out to a crease two thirds of the way up, then in again.
    let g=h/0.8
    off+=0.020'f32*(1-facing)*(if g<0.70:(0.70-g)/0.70 else:(g-0.70)/0.30*1.3'f32)
    # Bumpers stand out. The nose leans back above them.
    let lean=smoothstep(0.52,1.0,g)
    off+=rake*lean+0.035*facing*smoothstep(0.42,0.0,g)
  else:
    let a=(h-0.8)/0.2*PI.float32/2
    y=straight+s.shoulder*sin(a)
    off=0.026'f32*(1-facing)+rake+s.shoulder*(1-cos(a))
  vec3(q.x-q.nx*off,y,q.z-q.nz*off)
func heightOf(s:Shape,k,y:float32):float32 =
  ## The `h` at which the wall is `y` high.
  let q=s.hull.walk(k)
  let yt=s.top.at(q.z-q.nz*s.shoulder)-s.shoulder
  clamp((y-s.sill)/(yt-s.sill)*0.8,0,0.8)

func glassRing(s:Shape,v:float32):Ring =
  let low=Ring(front:s.glassFront,rear:s.glassRear,half:s.wall(1.5,1)[0]-0.004,df:0.30,dr:min(0.24'f32,abs(s.glassRear-s.rear)*0.6+0.10),n:2.9)
  let high=Ring(front:s.roofFront,rear:s.roofRear,half:s.roofHalf,df:0.17,dr:0.14,n:2.9)
  Ring(front:lerp(low.front,high.front,v),rear:lerp(low.rear,high.rear,v),half:lerp(low.half,high.half,v),
    df:lerp(low.df,high.df,v),dr:lerp(low.dr,high.dr,v),n:2.9)
func cabin(s:Shape,k,v:float32):Vec3 =
  ## Screens, pillars and side windows. The top tenth rolls over into the roof.
  let straight=min(v,0.9'f32)/0.9'f32
  let q=s.glassRing(straight).walk(k)
  let foot=s.glassRing(0).walk(k)
  let y0=s.top.at(foot.z)-0.012
  # The roof's edge: tight over the doors, a long easy curve over the screens.
  let facing=q.nz*q.nz
  let (inward,rise)=(lerp(0.055,0.11,facing),lerp(0.055,(if s.height>2.2:0.05'f32 else:0.020'f32),facing))
  let eave=s.height-0.05'f32-rise
  if v<=0.9:
    let out0=0.030'f32*sin(PI.float32*straight*0.9)
    vec3(q.x+q.nx*out0,lerp(y0,eave,straight),q.z+q.nz*out0)
  else:
    let a=(v-0.9)/0.1*PI.float32/2
    let off=inward*(1-cos(a))-0.030'f32*sin(PI.float32*0.9)*(1-(v-0.9)*10)
    vec3(q.x-q.nx*off,eave+rise*sin(a),q.z-q.nz*off)

type Skin=proc(u,v:float32):Vec3
proc crown(s:Shape,u,v:float32):Vec3 =
  ## The roof, across by along.
  let half=s.cabin(1.5,1)[0]
  let e=clamp(u*2-1,-0.9995,0.9995)
  let x=e*half
  proc rim(a,b:float32):float32 =
    var (lo,hi)=(a,b)
    for _ in 0..13:
      let m=(lo+hi)/2
      if s.cabin(m,1)[0]<abs(x):lo=m else:hi=m
    s.cabin((lo+hi)/2,1)[2]
  let (zb,zf)=(rim(3,2),rim(0,1))
  let z=lerp(zb,zf,v)
  func fall(d:float32):float32=(let q=1-clamp(d/0.45,0,1);1-q*q)
  vec3(x,s.height-0.05'f32+0.05'f32*(1-abs(e*e*e))*fall(zf-z)*fall(z-zb),z)
proc deck(s:Shape,ahead:bool):Skin =
  ## The bonnet or the boot lid, from the glass out to the edge of the wall.
  let base=s.glassRing(0)
  let half=s.wall(1.5,1)[0]
  result=proc(u,v:float32):Vec3 =
    let e=clamp(u*2-1,-0.9995,0.9995)
    let x=e*half
    # Where the wall's top edge is at this x.
    var (lo,hi)=(if ahead:(0'f32,1'f32) else:(3'f32,2'f32))
    for _ in 0..13:
      let m=(lo+hi)/2
      if s.wall(m,1)[0]<abs(x):lo=m else:hi=m
    let rim=s.wall((lo+hi)/2,1)[2]
    let inner=base.edgeZ(min(abs(x),base.half),ahead)+(if ahead: -0.03'f32 else:0.03)
    let z=lerp(inner,rim,v)
    let edge=clamp(abs(rim-z)/0.5,0,1)
    let swell=(1-e*e)*(1-(1-edge)*(1-edge))
    # Two soft creases run up the bonnet.
    let rib=if ahead:0.010'f32*exp(-pow((abs(x)-0.46)/0.05,2))*edge else:0'f32
    vec3(x,s.top.at(z)+(if ahead:0.042'f32 else:0.022)*swell+rib,z)

# ---------------------------------------------------------------- Cutting it up
type Bench=object
  shape:Shape
  parts:seq[CarPart]
  group:string
  plate:string
  coarse:bool ## For one that is never near the lens.
proc add(b:var Bench,trim:CarTrim,m:Mesh,name="",wheel= -1) =
  if m!=nil and m.triangles.len>0:b.parts.add CarPart(name:name,group:b.group,trim:trim,mesh:m,wheel:wheel)
proc moved(m:Mesh,p:Pose):Mesh =
  ## A rigid copy, or a stretched one.
  m.deform(proc(q:Point[Local],u,v:float32):Point[Local]=apply(p,q))
proc quads(result:Mesh,rows:seq[seq[int32]],flip:bool) =
  for j in 0..<rows.high:
    for i in 0..<rows[j].high:
      let (a,b,c,d)=(rows[j][i],rows[j][i+1],rows[j+1][i+1],rows[j+1][i])
      for t in (if flip:[[a,c,b],[a,d,c]] else:[[a,b,c],[a,c,d]]):
        let (p,q,r)=(result.vertices[t[0]].rawVec3,result.vertices[t[1]].rawVec3,result.vertices[t[2]].rawVec3)
        if length(cross(q-p,r-p))>1e-9:result.triangles.add t
proc vertex(m:Mesh,p,n:Vec3,u,v:float32):int32 =
  result=m.vertices.len.int32
  m.vertices.add localPoint(p[0],p[1],p[2])
  m.normals.add localNormal(n[0],n[1],n[2])
  m.uv.add [u,v]

proc sheet(skin:Skin,us,vs:seq[float32],low:proc(u:float32):float32=nil,sink=0'f32,flange=0.022'f32,gap=0.0022'f32,inside=vec3(0,0.6,0)):Mesh =
  ## One panel: the skin over a grid, set back by `sink`, its edges turned in by `flange`
  ## and held `gap` short of its neighbour. `low` lifts the bottom edge over a wheel.
  result=Mesh()
  let (nu,nv)=(us.high,vs.high)
  let (um,vm)=((us[0]+us[^1])/2,(vs[0]+vs[^1])/2)
  let wide=max(length(skin(us[^1],vm)-skin(us[0],vm)),0.01'f32)
  let tall=max(length(skin(um,vs[^1])-skin(um,vs[0])),0.01'f32)
  let du=min(gap/wide,0.2'f32)*(us[^1]-us[0])
  let dv=min(gap/tall,0.2'f32)*(vs[^1]-vs[0])
  func into(x,a,b,d:float32):float32=clamp(x,min(a,b)+abs(d),max(a,b)-abs(d))
  let (eu,ev)=((us[^1]-us[0])*0.004'f32,(vs[^1]-vs[0])*0.004'f32)
  proc normal(u,v:float32):Vec3 =
    let (a,b)=(skin(u+eu,v)-skin(u-eu,v),skin(u,v+ev)-skin(u,v-ev))
    var n=cross(a,b)
    let l=length(n)
    n=if l<1e-12:vec3(0,1,0) else:n*(1/l)
    # Outward, whichever way the grid runs.
    let p=skin(u,v)
    let from0=vec3(p[0],p[1]-inside[1],clamp(p[2],-1,1)*0.12+(if abs(p[2])>1.6:p[2] else:0))
    if dot(n,from0)<0:n*(-1) else:n
  var grid:seq[seq[int32]]
  var spots:seq[seq[tuple[p,n:Vec3]]]
  for j,v0 in vs:
    var row:seq[int32]
    var spot:seq[tuple[p,n:Vec3]]
    for i,u0 in us:
      let u=u0.into(us[0],us[^1],du)
      var v=v0.into(vs[0],vs[^1],dv)
      if low!=nil:
        let floor=low(u)
        if floor>vs[0]:
          v=lerp(min(floor+abs(dv),vs[^1]-abs(dv)),max(vs[0],vs[^1])-abs(dv),(v0-vs[0])/(vs[^1]-vs[0]))
      let n=normal(u,v)
      let p=skin(u,v)-n*sink
      row.add result.vertex(p,n,(u-us[0])/(us[^1]-us[0]),(v-vs[0])/(vs[^1]-vs[0]))
      spot.add (p,n)
    grid.add row
    spots.add spot
  # Which way round is outward?
  var way=0'f32
  for j in 0..<nv:
    for i in 0..<nu:
      let (a,b,c)=(spots[j][i],spots[j][i+1],spots[j+1][i+1])
      way+=dot(cross(b.p-a.p,c.p-a.p),a.n)
  let flip=way<0
  result.quads(grid,flip)
  if flange>0:
    # The rim goes round the panel with normals of its own, so its edge stays crisp.
    var rim:seq[tuple[p,n:Vec3]]
    for i in 0..<nu:rim.add spots[0][i]
    for j in 0..<nv:rim.add spots[j][nu]
    for i in countdown(nu,1):rim.add spots[nv][i]
    for j in countdown(nv,1):rim.add spots[j][0]
    var rows:seq[seq[int32]]= @[newSeq[int32](),newSeq[int32]()]
    let c=rim.len
    for i in 0..c:
      let q=rim[i mod c]
      let along=rim[(i+1) mod c].p-rim[(i+c-1) mod c].p
      var o=cross(along,q.n)
      if length(o)<1e-9:o=q.n
      o=unit(o)*(if flip: -1'f32 else:1'f32)
      rows[0].add result.vertex(q.p,o,i.float32/c.float32,0)
      rows[1].add result.vertex(q.p-q.n*flange,o,i.float32/c.float32,1)
    result.quads(rows,not flip)

func thin(b:Bench,n:int):int=(if b.coarse:max(1,(n+1) div 2) else:n)
func even(a,b:float32,n:int):seq[float32] =
  for i in 0..n:result.add lerp(a,b,i.float32/n.float32)
func heights(a,b:float32,n:int):seq[float32] =
  ## Closer together where the shoulder turns.
  if a<0.8 and b>0.86:
    result=even(a,0.8,max(3,n-6))
    for q in even(0.8,b,6)[1..^1]:result.add q
  else:result=even(a,b,n)

proc side(b:Bench,right:bool):Skin =
  let s=b.shape
  result=proc(k,h:float32):Vec3=s.wall((if right:6-k else:k),h)
proc stations(b:Bench,a,c:float32,n:int):seq[float32] =
  ## Columns along the side, with some exactly where each arch begins and ends.
  let s=b.shape
  result=even(a,c,n)
  let r=s.hull
  for z in s.axle:
    var ks:seq[float32]
    let n=if b.coarse:8 else:14
    for i in 0..n:ks.add r.beside(z+s.arch*cos(i.float32/n.float32*PI.float32)*0.9999'f32)
    for d in [-1'f32,1]:ks.add r.beside(z+d*s.arch*1.0002'f32)
    for k in ks:
      if k>a+0.002 and k<c-0.002:result.add k
  result.sort
  var kept:seq[float32]
  for k in result:
    if kept.len==0 or k-kept[^1]>2e-5:kept.add k
  result=kept
proc overWheel(b:Bench):proc(k:float32):float32 =
  let s=b.shape
  result=proc(k:float32):float32 =
    let y=s.archAt(s.hull.walk(k).z)
    if y>s.sill:s.heightOf(k,y) else:0'f32
proc panel(b:var Bench,right:bool,k0,k1,h0,h1:float32,trim=CarTrim.paint,sink=0'f32,nu=14,nv=12,gap=0.0022'f32,flange=0.022'f32) =
  var skin=b.side(right)
  b.add trim,sheet(skin,b.stations(k0,k1,b.thin(nu)),heights(h0,h1,b.thin(nv)),b.overWheel,sink=sink,gap=gap,flange=flange)
proc across(b:var Bench,k0,k1,h0,h1:float32,trim=CarTrim.paint,sink=0'f32,nu=24,nv=8,gap=0.0022'f32,flange=0.022'f32) =
  ## A panel across the nose, from -k0 to k0, or across the tail, either side of 3.
  let s=b.shape
  b.add trim,sheet(proc(k,h:float32):Vec3=s.wall(k,h),even(k0,k1,b.thin(nu)),heights(h0,h1,b.thin(nv)),sink=sink,gap=gap,flange=flange)
proc glazed(b:var Bench,k0,k1,v0,v1:float32,trim=CarTrim.paint,sink=0'f32,nu=10,nv=8,gap=0.0012'f32,flange=0.02'f32,name="") =
  let s=b.shape
  b.add trim,sheet(proc(k,v:float32):Vec3=s.cabin(k,v),even(k0,k1,b.thin(nu)),(if v1>0.92:even(v0,0.9,max(1,nv-5)) & even(0.9,v1,5)[1..^1] else:even(v0,v1,b.thin(nv))),
    sink=sink,gap=gap,flange=flange,inside=vec3(0,0.9,0)),name
proc window(b:var Bench,k0,k1,v0,v1:float32,name:string,rim=0.032'f32,trim=CarTrim.gloss) =
  ## A pane in a rubber-edged frame.
  let s=b.shape
  let wide=length(s.cabin(k1,(v0+v1)/2)-s.cabin(k0,(v0+v1)/2))
  let tall=length(s.cabin((k0+k1)/2,v1)-s.cabin((k0+k1)/2,v0))
  let (mk,mv)=(rim/wide*(k1-k0),rim/tall*(v1-v0))
  b.glazed(k0,k1,v0,v0+mv,trim,nv=1,gap=0)
  b.glazed(k0,k1,v1-mv,v1,trim,nv=1,gap=0)
  b.glazed(k0,k0+mk,v0+mv,v1-mv,trim,nu=1,gap=0)
  b.glazed(k1-mk,k1,v0+mv,v1-mv,trim,nu=1,gap=0)
  b.glazed(k0+mk*0.9,k1-mk*0.9,v0+mv*0.9,v1-mv*0.9,CarTrim.glass,sink=0.005,flange=0,name=name)

proc box(b:var Bench,trim:CarTrim,at,size:Vec3,bevel=0.006'f32,turn=vec3(0,0,0)) =
  let r=min(bevel,min(size[0],min(size[1],size[2]))*0.45'f32)
  b.add trim,blockMesh(size,metres(r),2).moved(moveBy(at[0],at[1],at[2])*spin(turn[0],turn[1],turn[2]))
proc egg(b:var Bench,trim:CarTrim,at,size:Vec3,turn=vec3(0,0,0)) =
  b.add trim,ball(0.5,(if b.coarse:10 else:18),(if b.coarse:6 else:10)).moved(moveBy(at[0],at[1],at[2])*spin(turn[0],turn[1],turn[2])*stretch(size[0],size[1],size[2]))
proc onWall(s:Shape,k,h:float32,off=0'f32):Pose =
  ## Stands on the body: +Z out of it, +Y up it.
  const e=0.004'f32
  let p=s.wall(k,h)
  let up=unit(s.wall(k,h+e)-s.wall(k,h-e))
  let along=unit(s.wall(k+e,h)-s.wall(k-e,h))
  var n=unit(cross(along,up))
  if n[0]*p[0]*0.3'f32+n[2]*p[2]<0:n=n*(-1)
  let yawed=arctan2(n[0],n[2])*180/PI.float32
  let tilt= -arcsin(clamp(n[1],-1,1))*180/PI.float32
  moveBy(p[0]+n[0]*off,p[1]+n[1]*off,p[2]+n[2]*off)*spin(tilt,yawed,0)
proc stud(b:var Bench,trim:CarTrim,place:Pose,size:Vec3,bevel=0.004'f32) =
  b.add trim,blockMesh(size,metres(min(bevel,min(size[0],min(size[1],size[2]))*0.45'f32)),2).moved(place)

const glyphs:array[16,(char,array[5,int])]=[('0',[7,5,5,5,7]),('1',[2,6,2,2,7]),('2',[7,1,7,4,7]),('3',[7,1,3,1,7]),('4',[5,5,7,1,1]),
  ('5',[7,4,7,1,7]),('6',[7,4,7,5,7]),('7',[7,1,1,2,2]),('8',[7,5,7,5,7]),('9',[7,5,7,1,7]),('T',[7,2,2,2,2]),('A',[2,5,7,5,5]),
  ('X',[5,5,2,5,5]),('I',[7,2,2,2,7]),('K',[5,5,6,5,5]),('R',[6,5,6,5,5])]
proc letters(b:var Bench,trim:CarTrim,place:Pose,text:string,tall:float32,narrow=1'f32) =
  ## Pressed characters, on a face that looks along +Z.
  let dot0=tall/5
  let across=dot0*narrow
  let step=across*4
  let left= -step*text.len.float32/2+across*0.5'f32
  for i,ch in text:
    for g in glyphs:
      if g[0]!=ch:continue
      for row,bits in g[1]:
        for col in 0..2:
          if (bits and (4 shr col))!=0:
            b.add trim,blockMesh(vec3(across*1.02,dot0*1.02,0.003),metres(0),1).moved(place*moveBy(left+i.float32*step+(col.float32+0.5)*across,(2-row.float32)*dot0,0))
proc licence(b:var Bench,place:Pose,text:string) =
  b.stud(CarTrim.chrome,place*moveBy(0,0,0.003),vec3(0.325,0.170,0.010))
  b.stud(CarTrim.white,place*moveBy(0,0,0.007),vec3(0.305,0.152,0.010),0.003)
  b.letters(CarTrim.ink,place*moveBy(0,-0.004,0.0125),text,0.070,0.60)

# ---------------------------------------------------------------- The pieces
proc nose(b:var Bench) =
  let s=b.shape
  let end0=s.hull.beside(s.axle[0]+s.arch*0.72'f32)
  let van=s.height>2.2
  let skirt=if s.cladding:CarTrim.black else:CarTrim.paint
  # Under the lamps: a lip, an intake across the middle and the bumper over it.
  b.across(-1,1,0,0.07,CarTrim.black,nv=2,gap=0)
  for right in [false,true]:
    b.panel(right,1,end0,0,0.07,CarTrim.black,nu=5,nv=2,gap=0)
    b.panel(right,1,end0,0.07,0.52,skirt,nu=5,nv=8,gap=0)
    b.panel(right,0.60,1,0.07,0.30,skirt,nu=8,nv=5,gap=0)
    # Fog lamp in a dark pocket.
    let fog=s.onWall((if right:5.27'f32 else:0.73),0.18,-0.004)
    b.stud(CarTrim.gloss,fog,vec3(0.11,0.066,0.012),0.005)
    b.add CarTrim.reflector,ball(0.5,16,10).moved(fog*moveBy(0,0,0.003)*stretch(0.052,0.052,0.018))
  b.across(-0.60,0.60,0.07,0.30,CarTrim.under,sink=0.055,nv=3)
  for i in 0..3:
    let h=0.10+0.05*i.float32
    b.across(-0.60,0.60,h,h+0.016,CarTrim.black,sink=0.018,nv=1,gap=0,flange=0.012)
  b.across(-1,1,0.30,0.52,(if s.cladding and van:CarTrim.black else:CarTrim.paint),nv=6,gap=0)
  # Grille between the lamps.
  let (g0,g1)=(0.535'f32,0.80'f32)
  let grille=if van:0.40'f32 else:0.36'f32
  b.across(-grille,grille,g0,g1,CarTrim.under,sink=0.06,nv=4)
  let slats=if van:3 else:5
  for i in 0..<slats:
    let h=lerp(g0+0.03,g1-0.035,i.float32/(slats-1).float32)
    b.across(-grille+0.012,grille-0.012,h-0.009,h+0.009,(if van:CarTrim.black else:CarTrim.chrome),sink=0.012,nv=2,gap=0,flange=0.016)
  for (a,c,h0,h1) in [(-grille,grille,g0-0.008,g0+0.008),(-grille,grille,g1-0.008,g1+0.008)]:
    b.across(a,c,h0,h1,(if van:CarTrim.gloss else:CarTrim.chrome),sink= -0.004,nv=2,gap=0,flange=0.03)
  for side in [-1'f32,1]:
    let k=side*grille
    b.across(k-0.010,k+0.010,g0,g1,(if van:CarTrim.gloss else:CarTrim.chrome),sink= -0.004,nu=2,nv=6,gap=0,flange=0.03)
  b.add CarTrim.chrome,ball(0.5,24,12).moved(s.onWall(0,0.675,0.004)*stretch(0.135,0.085,0.026))
  b.add CarTrim.gloss,ball(0.5,24,12).moved(s.onWall(0,0.675,0.009)*stretch(0.108,0.060,0.026))
  # A lamp is a well with a bright strip along its brow and a projector behind the lens.
  for right in [false,true]:
    let (l0,l1)=(grille+0.035'f32,(if van:0.98'f32 else:1.07'f32))
    b.panel(right,grille+0.012,l0,g0-0.015,g1+0.01,CarTrim.paint,nu=2,nv=4,gap=0)
    b.panel(right,l0,l1,g0+0.02,g1,CarTrim.reflector,sink=0.050,nu=12,nv=5)
    b.panel(right,l0,l1,g0-0.015,g0+0.02,CarTrim.paint,nu=12,nv=2,gap=0)
    b.panel(right,l0+0.02,l1-0.03,g1-0.055,g1-0.030,CarTrim.lamp,sink=0.016,nu=12,nv=1,flange=0.012)
    for i in 0..1:
      let k=lerp(l0,l1,0.24+0.34*i.float32)
      let eye=s.onWall((if right:6-k else:k),0.645,-0.026)
      b.add CarTrim.chrome,torus(0.038,0.006,24,8).moved(eye*pitch(radians(PI.float32/2)))
      b.add CarTrim.lens,ball(0.5,20,12).moved(eye*stretch(0.072,0.072,0.040))
      b.add CarTrim.lamp,ball(0.5,14,8).moved(eye*moveBy(0,0,-0.004)*stretch(0.040,0.040,0.034))
    b.panel(right,l1-0.075,l1-0.004,g0+0.03,g1-0.07,CarTrim.amber,sink=0.020,nu=4,nv=4,flange=0.012)
    b.panel(right,l0,l1,g0+0.02,g1,CarTrim.lens,sink=0.001,nu=14,nv=6,flange=0)
    # Bodywork from the lamp back to the wheel, and the strip over the top of it.
    b.panel(right,l1,end0,0.52,1,CarTrim.paint,nu=5,nv=12,gap=0)
    b.panel(right,0,l1,g1+0.004,1,CarTrim.paint,nu=16,nv=8,gap=0)
  b.licence(s.onWall(0,0.42,0.004),b.plate)
  # What is under the bonnet, for when it is open.
  let deckY=s.top.at(s.axle[0])
  b.box(CarTrim.under,vec3(0,deckY-0.30,s.axle[0]-0.02),vec3(s.half*1.15,0.30,0.80),0.03)
  b.box(CarTrim.black,vec3(0.02,deckY-0.125,s.axle[0]),vec3(0.62,0.07,0.46),0.025)
  for i in 0..3:b.box(CarTrim.gloss,vec3(0.02-0.21+0.14*i.float32,deckY-0.088,s.axle[0]),vec3(0.05,0.012,0.36),0.005)
  b.box(CarTrim.reflector,vec3(0,deckY-0.15,s.axle[0]+0.42),vec3(s.half*1.1,0.05,0.07),0.015)
  b.box(CarTrim.gloss,vec3(-0.50,deckY-0.15,s.axle[0]-0.24),vec3(0.18,0.16,0.26),0.012)
  b.box(CarTrim.white,vec3(0.52,deckY-0.15,s.axle[0]-0.20),vec3(0.16,0.14,0.18),0.03)
  b.box(CarTrim.under,vec3(0,s.sill+0.20,s.front-0.48),vec3(s.half*1.62,0.36,0.62))
  b.box(CarTrim.under,vec3(0,s.sill+0.16,s.front-0.20),vec3(s.half*1.18,0.26,0.16))

proc flanks(b:var Bench) =
  let s=b.shape
  let r=s.hull
  let end0=r.beside(s.axle[0]+s.arch*0.72'f32)
  let end1=r.beside(s.axle[1]-s.arch*0.80'f32)
  let van=s.height>2.2
  var cuts:seq[float32]
  for z in s.doors:cuts.add r.beside(z)
  let sash=0.11'f32 # The rocker, under the doors.
  for right in [false,true]:
    let right=right # closures need their own copy
    b.group=""
    b.panel(right,end0,cuts[0],0,1,nu=16,nv=16)
    b.panel(right,cuts[0],r.beside(s.axle[1]+s.arch),0,sash,(if s.cladding:CarTrim.black else:CarTrim.paint),nu=18,nv=4)
    # Doors, each with its handle, and a rubbing strip low down.
    for d in 0..<cuts.high:
      let slider=van and d==1
      if not slider:b.group="door." & $(d*2+ord(right))
      b.panel(right,cuts[d],cuts[d+1],sash,1,nu=16,nv=16)
      let grip=if slider:cuts[d]+0.06'f32 else:cuts[d+1]-0.085'f32
      let hold=s.onWall((if right:6-grip else:grip),0.665,0.010)
      b.stud(CarTrim.gloss,hold*moveBy(0,0,-0.010),vec3(0.20,0.045,0.008))
      b.stud(CarTrim.paint,hold*moveBy(0,0,0.016),vec3(0.195,0.030,0.015),0.007)
      for e in [-0.08'f32,0.08]:b.stud(CarTrim.paint,hold*moveBy(e,0,0.004),vec3(0.028,0.026,0.026),0.006)
      let (a,c)=(cuts[d]+0.006'f32,cuts[d+1]-0.006'f32)
      b.panel(right,a,c,0.20,0.255,(if s.cladding:CarTrim.black else:CarTrim.paint),sink= -0.009,nu=10,nv=3,gap=0,flange=0.012)
      # The inside of the door.
      b.panel(right,cuts[d]+0.02,cuts[d+1]-0.02,sash+0.02,0.93,CarTrim.card,sink=0.075,nu=8,nv=6,flange=0)
      b.group=""
    # The quarter, over the back wheel to the tail lamp.
    b.panel(right,cuts[^1],2.0,0,1,nu=18,nv=16)
    if van: # The rail the side door runs on.
      b.panel(right,cuts[2]+0.02,1.90,0.70,0.735,CarTrim.gloss,sink= -0.003,nu=10,nv=2,gap=0)
    # Lips and wells of the arches.
    for w,z in s.axle:
      let x=if right: -1'f32 else:1'f32
      let (top,rad)=(s.wheel,s.arch)
      proc lip(u,v:float32):Vec3 =
        let a=lerp(-0.22'f32,PI.float32+0.22,u)
        let q=vec3(0,top+rad*sin(a),z+rad*cos(a))
        let k=r.beside(clamp(q[2],s.rear+s.tailDepth,s.front-s.noseDepth))
        let flush=abs(s.wall(k,s.heightOf(k,max(q[1],s.sill)))[0])
        let grow=if s.cladding:0.055'f32 else:0.018'f32
        let R=rad+grow*(1-v)-0.004'f32*v
        vec3(x*(flush+(if v<0.5:0.002'f32+0.010*sin(v*2*PI.float32) else:0.002'f32-(v-0.5)*0.09'f32)),top+R*sin(a),z+R*cos(a))
      b.add (if s.cladding:CarTrim.black else:CarTrim.paint),patch(36,8,proc(u,v:float32):Point[Local]=(let p=lip((if right:1-u else:u),v);localPoint(p[0],p[1],p[2])))
      proc well(u,v:float32):Point[Local] =
        let a=lerp(-0.30'f32,PI.float32+0.30,if right:u else:1-u)
        localPoint(x*lerp(s.half-0.05,s.half-0.42,v),top+(rad+0.012)*sin(a),z+(rad+0.012)*cos(a))
      b.add CarTrim.under,patch(28,2,well)
      b.box(CarTrim.under,vec3(x*(s.half-0.43),top+0.10,z),vec3(0.02,rad*1.5,rad*2.0))
    # Repeater on the wing, and the filler flap.
    let rep=r.beside(s.doors[0]+0.13)
    b.stud(CarTrim.amber,s.onWall((if right:6-rep else:rep),0.60,0.002),vec3(0.075,0.022,0.012),0.005)
  let flap=s.onWall(r.beside(s.axle[1]-0.02),0.72,0.0008)
  b.add CarTrim.gloss,torus(0.074,0.0022,32,6).moved(flap*pitch(radians(PI.float32/2)))

proc tail(b:var Bench) =
  let s=b.shape
  let r=s.hull
  let end1=2.0'f32
  let upright=s.glassRear-s.rear<0.3 # A tailgate, not a boot.
  let skirt=if s.cladding:CarTrim.black else:CarTrim.paint
  let (t0,t1)=(if upright:(0.50'f32,0.985'f32) else:(0.545'f32,0.80'f32))
  let lamp=if upright:2.42'f32 else:2.60'f32
  for right in [false,true]:
    b.panel(right,end1,2.35,0,0.10,CarTrim.black,nu=6,nv=2,gap=0)
    b.panel(right,end1,2.35,0.10,0.30,skirt,nu=6,nv=4,gap=0)
    b.panel(right,end1,2.35,0.30,0.50,CarTrim.paint,nu=6,nv=4,gap=0)
    b.panel(right,end1+0.03,lamp,t0,t1,CarTrim.under,sink=0.038,nu=10,nv=5)
    # Three bars in it: stop, indicator, reversing.
    let span=t1-t0
    b.panel(right,end1+0.05,lamp-0.02,t0+span*0.62,t0+span*0.90,CarTrim.brake,sink=0.012,nu=10,nv=3,flange=0.02)
    b.panel(right,end1+0.05,lerp(end1,lamp,0.55),t0+span*0.34,t0+span*0.56,CarTrim.amber,sink=0.012,nu=6,nv=3,flange=0.02)
    b.panel(right,lerp(end1,lamp,0.60),lamp-0.02,t0+span*0.34,t0+span*0.56,CarTrim.white,sink=0.012,nu=6,nv=3,flange=0.02)
    b.panel(right,end1+0.05,lamp-0.02,t0+span*0.08,t0+span*0.29,CarTrim.brake,sink=0.012,nu=10,nv=3,flange=0.02)
    b.panel(right,end1+0.03,lamp,t0,t1,CarTrim.tail,sink=0.001,nu=12,nv=6,flange=0)
    b.panel(right,end1,end1+0.03,0.50,1,nu=2,nv=12,gap=0)
    if t0>0.505:b.panel(right,end1+0.03,lamp,0.50,t0,nu=8,nv=2,gap=0)
    if t1<0.95:b.panel(right,end1+0.03,lamp,t1,1,nu=8,nv=8,gap=0)
  b.across(2.35,3.65,0,0.10,CarTrim.black,nv=2,gap=0)
  b.across(2.35,3.65,0.10,0.30,skirt,nv=4,gap=0)
  b.across(2.35,3.65,0.30,0.50,CarTrim.paint,nv=4,gap=0)
  b.across(2.45,3.55,0.455,0.495,CarTrim.black,sink= -0.006,nv=2,gap=0,flange=0.012)
  if not s.cladding:b.across(2.42,3.58,0.02,0.17,CarTrim.black,sink= -0.004,nv=4,gap=0,flange=0.01)
  for right in [false,true]:b.panel(right,2.28,2.50,0.25,0.29,CarTrim.brake,sink= -0.003,nu=6,nv=2,gap=0,flange=0.008)
  b.group="boot"
  b.across(lamp,6-lamp,0.50,1,nv=14)
  b.stud(CarTrim.gloss,s.onWall(3,(if upright:0.70'f32 else:0.66),-0.002),vec3(0.42,0.20,0.010))
  b.licence(s.onWall(3,(if upright:0.70'f32 else:0.66),0.004),b.plate)
  b.stud(CarTrim.chrome,s.onWall(3,(if upright:0.86'f32 else:0.785),0.006),vec3(0.50,0.022,0.018),0.007)
  b.group=""
  for x in (if s.height>2.2: @[0.55'f32] elif s.cladding: @[-0.56'f32,0.56] else: @[0.52'f32]):
    b.add CarTrim.chrome,torus(0.032,0.005,24,8).moved(moveBy(x,s.sill+0.015,s.rear+0.075)*pitch(radians(PI.float32/2)))
    b.add CarTrim.under,torus(0.018,0.016,20,8).moved(moveBy(x,s.sill+0.015,s.rear+0.09)*pitch(radians(PI.float32/2)))
  b.box(CarTrim.under,vec3(0,s.sill+0.20,s.rear+0.42),vec3(s.half*1.5,0.32,0.4))

proc lids(b:var Bench) =
  let s=b.shape
  let bonnet=s.deck(true)
  let boot=s.deck(false)
  let e=0.90'f32 # The shut line runs just inside the wings.
  let (lo,hi)=((1-e)/2,(1+e)/2)
  let cowl=0.10'f32
  b.group="bonnet"
  b.add CarTrim.paint,sheet(bonnet,even(lo,hi,30),even(cowl,1,20))
  b.group=""
  for (a,c) in [(0.0006'f32,lo),(hi,0.9994'f32)]:b.add CarTrim.paint,sheet(bonnet,even(a,c,3),even(cowl*0.2,1,20))
  b.add CarTrim.black,sheet(bonnet,even(lo,hi,20),even(0,cowl,3),sink=0.010)
  if abs(s.glassRear-s.rear)>0.3:
    b.group="boot"
    b.add CarTrim.paint,sheet(boot,even(0.06,0.94,24),even(0.08,1,10))
    b.group=""
    for (a,c) in [(0.0006'f32,0.06'f32),(0.94'f32,0.9994'f32)]:b.add CarTrim.paint,sheet(boot,even(a,c,3),even(0,1,10))
    b.add CarTrim.black,sheet(boot,even(0.06,0.94,16),even(0,0.08,2),sink=0.004)
  else:b.add CarTrim.paint,sheet(boot,even(0.0006,0.9994,16),even(0,1,3))

proc greenhouse(b:var Bench) =
  let s=b.shape
  let base=s.glassRing(0)
  let van=s.height>2.2
  let upright=abs(s.glassRear-s.rear)<0.3
  let post=0.80'f32 # Where the screen ends and the pillar begins.
  func at(z:float32):float32=base.beside(z)
  let brow=if van:0.70'f32 else:0.90'f32
  b.window(-post,post,0.0,brow,"screen",rim=0.040)
  if van:b.glazed(-post,post,brow,0.90,nu=20,nv=6)
  for right in [false,true]:
    let right=right # closures need their own copy
    func k(q:float32):float32=(if right:6-q else:q)
    template strip(a,c,v0,v1:float32,trim=CarTrim.paint,n=6)=
      b.glazed(min(k(a),k(c)),max(k(a),k(c)),v0,v1,trim,nu=n,gap=0.001)
    template glass(a,c,v0,v1:float32,name:string)=b.window(min(k(a),k(c)),max(k(a),k(c)),v0,v1,name)
    let a0=1.04'f32
    strip(post,a0,0,0.90,n=8)
    let mid=at(s.doors[1])
    let back=min(at(s.doors[2]),1.93)
    b.group="door." & $(ord(right))
    glass(a0,mid-0.022,0,brow,"glass")
    if van:strip(a0,mid-0.022,brow,0.90,n=8)
    b.group=""
    strip(mid-0.022,mid+0.022,0,brow,CarTrim.gloss,2)
    if van:strip(mid-0.022,mid+0.022,brow,0.90,n=2)
    if van:
      strip(mid+0.022,2.12,0,0.90,n=18) # Panelled behind the driver.
      strip(2.12,2.42,0,0.90,n=5)
      for q in [0.30'f32,0.60]: # Pressed ribs keep a big flat side from drumming.
        b.glazed(min(k(mid+0.10),k(1.95)),max(k(mid+0.10),k(1.95)),q-0.012,q+0.012,CarTrim.paint,sink= -0.005,nu=14,nv=2,gap=0,flange=0.01)
    else:
      b.group="door." & $(2+ord(right))
      glass(mid+0.022,back,0,0.90,"glass")
      b.group=""
      if upright:
        strip(back,back+0.045,0,0.90,CarTrim.gloss,2)
        glass(back+0.045,2.02,0.03,0.88,"quarter." & $ord(right))
        strip(back+0.045,2.02,0,0.03,n=6)
        strip(back+0.045,2.02,0.88,0.90,n=6)
        strip(2.02,2.34,0,0.90,n=8)
      else:strip(back,2.30,0,0.90,n=14)
  b.group=if upright:"boot" else:""
  if van:
    b.glazed(2.42,3.58,0,0.36,nu=12)
    for (a,c,n) in [(2.46'f32,2.98'f32,"rear.0"),(3.02'f32,3.54'f32,"rear.1")]:b.window(a,c,0.38,0.86,n)
    b.glazed(2.42,3.58,0.86,0.90,nu=12,nv=1)
    b.glazed(2.42,2.46,0.36,0.86,nu=2)
    b.glazed(3.54,3.58,0.36,0.86,nu=2)
    b.glazed(2.98,3.02,0.36,0.86,nu=2)
  elif upright:b.window(2.34,3.66,0.04,0.86,"rear")
  else:b.window(2.30,3.70,0,0.88,"rear")
  if not van:
    let v=(if upright:0.86'f32 else:0.88'f32)
    b.glazed((if upright:2.34'f32 else:2.30),(if upright:3.66'f32 else:3.70),v,0.90,nu=16,nv=1)
    if upright:b.glazed(2.34,3.66,0,0.04,nu=16,nv=1)
  b.group=""
  # Drip rail all the way round, then the roof.
  b.add CarTrim.paint,sheet(proc(k,v:float32):Vec3=s.cabin(k,v),even(0,6,108),even(0.90,1,6),gap=0,flange=0,inside=vec3(0,s.height-0.4,0))
  b.add CarTrim.paint,sheet(proc(u,v:float32):Vec3=s.crown(u,v),even(0,1,22),even(0,1,22),gap=0,flange=0)
  let eave=s.height-0.05'f32
  if s.cladding and not van: # Rails.
    for x in [-1'f32,1]:
      let x=x # closures need their own copy
      b.add CarTrim.gloss,sweep(proc(t:float32):Point[Local] =
        let lift=min(1'f32,min(t,1-t)*9)
        localPoint(x*(s.roofHalf-0.10),eave+0.010+0.060*lift,lerp(s.roofRear+0.18,s.roofFront-0.22,t)),0.014,40,10)
  if s.cladding and not van: # A lip over the tailgate.
    b.box(CarTrim.paint,vec3(0,eave-0.004,s.roofRear-0.02),vec3(s.roofHalf*1.62,0.030,0.22),0.013,vec3(4,0,0))
    b.box(CarTrim.brake,vec3(0,eave-0.012,s.roofRear-0.128),vec3(0.30,0.012,0.012),0.004)
  if van:
    for i in 0..4:b.box(CarTrim.paint,vec3(0,eave+0.050,lerp(s.roofRear+0.5,s.roofFront-0.6,i.float32/4)),vec3(1.30,0.016,0.05),0.007)
  # Aerial and wipers.
  b.box(CarTrim.gloss,vec3(0,s.height+0.028,s.roofRear+0.26),vec3(0.035,0.055,0.14),0.014,vec3(-14,0,0))
  for x in [0.52'f32,-0.10]:
    let a=s.cabin((if x>0:0.42'f32 else:5.93),0.06)
    let c=s.cabin((if x>0:5.93'f32 else:5.42),0.16)
    let way=c-a
    b.add CarTrim.gloss,sweep(proc(t:float32):Point[Local] =
      let p=a+way*t+vec3(0,0.012,0.018+0.02*sin(PI.float32*t))
      localPoint(p[0],p[1],p[2]),0.006,12,6)
  # Mirrors go with the doors they are bolted to.
  for right in [false,true]:
    b.group="door." & $(ord(right))
    let x=if right: -1'f32 else:1'f32
    let q=s.cabin((if right:6-1.09'f32 else:1.09),0.13)
    let tall=if van:0.30'f32 elif s.cladding:0.18'f32 else:0.145'f32
    b.box(CarTrim.gloss,q+vec3(x*0.055,-0.01,0.01),vec3(0.13,0.035,0.055),0.012,vec3(0,0,x*8))
    b.egg((if s.cladding:CarTrim.black else:CarTrim.paint),q+vec3(x*0.185,tall*0.28,0.012),vec3(0.235,tall,0.150),vec3(0,x*10,0))
    b.egg(CarTrim.chrome,q+vec3(x*0.183,tall*0.28,-0.042),vec3(0.192,tall*0.78,0.055),vec3(0,x*10,0))
    b.box(CarTrim.amber,q+vec3(x*0.225,tall*0.30,0.078),vec3(0.10,0.012,0.010),0.004,vec3(0,x*24,0))
    b.group=""

proc inside(b:var Bench) =
  let s=b.shape
  let van=s.height>2.2
  let floor0=s.sill+0.07
  let front=if van:1.02'f32 else:0.08'f32 # The front cushions.
  let dash=s.glassFront-0.42'f32
  let belt=s.top.at(0)
  b.box(CarTrim.under,vec3(0,s.sill+0.03,0),vec3(s.half*1.80,0.05,s.axle[0]-s.axle[1]-2*s.arch-0.02))
  b.box(CarTrim.under,vec3(0,s.sill+0.05,0),vec3(s.half*0.95,0.06,(s.front-s.rear)*0.86))
  # What shows when it is on its roof: the pipe and its silencer, the shaft, the tank, the
  # back axle, the cross members and the arms of the front wheels.
  let (fore,aft,low)=(s.axle[0],s.axle[1],s.sill-0.022'f32)
  b.box(CarTrim.rim,vec3(-0.27,low,(fore+aft)/2-0.1),vec3(0.055,0.05,fore-aft-0.5),0.02)
  b.box(CarTrim.rim,vec3(-0.27,low-0.005,(fore+aft)/2-0.35),vec3(0.16,0.07,0.52),0.03)
  b.box(CarTrim.rim,vec3(-0.36,low+0.02,s.rear+0.34),vec3(0.52,0.13,0.24),0.045)
  b.box(CarTrim.rim,vec3(-0.27,low+0.05,(aft+s.rear)/2+0.1),vec3(0.05,0.05,abs(s.rear-aft)-0.1),0.02)
  b.box(CarTrim.gloss,vec3(0.02,low+0.005,(fore+aft)/2-0.05),vec3(0.07,0.07,fore-aft-0.35),0.025)
  b.box(CarTrim.gloss,vec3(0.30,low+0.01,aft+0.62),vec3(0.62,0.09,0.44),0.035)
  b.box(CarTrim.rim,vec3(0,s.wheel,aft),vec3(s.track*1.75,0.085,0.085),0.035)
  b.box(CarTrim.rim,vec3(0.02,s.wheel,aft),vec3(0.24,0.21,0.27),0.07)
  b.box(CarTrim.gloss,vec3(0,low+0.03,fore+0.02),vec3(0.52,0.10,0.46),0.04)
  for x in [-1'f32,1]:
    b.box(CarTrim.gloss,vec3(x*0.50,low+0.03,fore),vec3(0.46,0.05,0.09),0.02,vec3(0,x*14,0))
    b.box(CarTrim.gloss,vec3(x*0.50,low+0.03,aft+0.24),vec3(0.055,0.05,0.62),0.02,vec3(0,x*8,0))
    b.box(CarTrim.rubber,vec3(x*(s.half-0.16),low+0.005,(fore+aft)/2),vec3(0.05,0.035,(fore-aft)*0.62),0.01)
  for i in 0..3:b.box(CarTrim.rubber,vec3(0,low+0.008,lerp(aft+0.55,fore-0.55,i.float32/3)),vec3(s.half*1.66,0.025,0.07),0.01)
  b.box(CarTrim.card,vec3(0,floor0+0.02,(front-1.4)/2+0.5),vec3(s.half*1.66,0.03,(if van:1.7'f32 else:2.5)))
  # Dashboard, with a hood over the instruments and a console between the seats.
  b.box(CarTrim.card,vec3(0,belt-0.13,dash),vec3(s.half*1.62,0.21,0.42),0.07)
  b.box(CarTrim.card,vec3(0.37,belt-0.015,dash-0.10),vec3(0.38,0.09,0.20),0.035)
  b.box(CarTrim.gloss,vec3(0,belt-0.02,dash-0.185),vec3(0.25,0.15,0.018),0.006,vec3(-8,0,0))
  b.box(CarTrim.card,vec3(0,floor0+0.20,front+0.16),vec3(0.22,0.30,0.9),0.04)
  let rim=moveBy(0.37,belt-0.05,dash-0.36)*spin(-64,0,0)
  b.add CarTrim.card,torus(0.182,0.0145,40,10).moved(rim)
  b.add CarTrim.card,ball(0.5,18,10).moved(rim*stretch(0.15,0.05,0.13))
  for a in [0'f32,180,270]:b.add CarTrim.card,blockMesh(vec3(0.17,0.016,0.032),metres(0.006),2).moved(rim*spin(0,a,0)*moveBy(0.10,0,0))
  proc chair(b:var Bench,x,z,wide:float32,rests:int) =
    b.box(CarTrim.cloth,vec3(x,s.seat-0.04,z+0.02),vec3(wide,0.15,0.50),0.055,vec3(-7,0,0))
    b.box(CarTrim.cloth,vec3(x,s.seat+0.27,z-0.29),vec3(wide,0.60,0.13),0.055,vec3(-15,0,0))
    for i in 0..<rests:
      let rx=x+(if rests==1:0'f32 else:(i.float32/(rests-1).float32-0.5)*wide*0.72)
      b.box(CarTrim.cloth,vec3(rx,s.seat+0.665,z-0.39),vec3(0.26,0.17,0.09),0.040,vec3(-12,0,0))
      for d in [-0.05'f32,0.05]:b.box(CarTrim.chrome,vec3(rx+d,s.seat+0.57,z-0.375),vec3(0.010,0.10,0.010),0.004,vec3(-12,0,0))
  for x in [-0.37'f32,0.37]:b.chair(x,front,0.50,1)
  if van:b.box(CarTrim.card,vec3(0,s.sill+1.02,front-0.62),vec3(s.half*1.68,1.75,0.03),0.008) # Bulkhead.
  else:
    b.chair(0,front-0.90,s.half*1.36,3)
    if abs(s.glassRear-s.rear)>0.3:b.box(CarTrim.card,vec3(0,belt-0.045,front-1.45),vec3(s.half*1.40,0.03,0.52),0.010)
  # Lining under the roof, and a mirror on the screen.
  b.add CarTrim.card,sheet(proc(u,v:float32):Vec3=s.crown(u,v)-vec3(0,0.045,0),even(0.02,0.98,10),even(0.03,0.97,10),flange=0)
  let glassTop=s.cabin(0,0.80)
  b.box(CarTrim.gloss,glassTop+vec3(0,-0.02,-0.09),vec3(0.21,0.062,0.026),0.011)

proc somebody(b:var Bench) =
  ## At the wheel. Seen through glass, in a hurry.
  let s=b.shape
  let van=s.height>2.2
  let front=if van:1.02'f32 else:0.08'f32
  let belt=s.top.at(0)
  let dash=s.glassFront-0.42'f32
  let y=s.seat
  b.group="driver"
  let chest=vec3(0.37,y+0.36,front-0.13)
  b.egg(CarTrim.coat,chest,vec3(0.42,0.56,0.26),vec3(-10,0,0))
  b.egg(CarTrim.coat,chest+vec3(0,0.16,0),vec3(0.47,0.20,0.22),vec3(-6,0,0))
  b.egg(CarTrim.skin,vec3(0.37,y+0.665,front-0.10),vec3(0.11,0.16,0.11))
  b.egg(CarTrim.skin,vec3(0.37,y+0.785,front-0.065),vec3(0.155,0.225,0.190),vec3(4,0,0))
  b.egg(CarTrim.ink,vec3(0.37,y+0.835,front-0.088),vec3(0.176,0.175,0.200),vec3(-14,0,0))
  let grip=vec3(0.37,belt-0.02,dash-0.40)
  for x in [-1'f32,1]:
    let a=chest+vec3(x*0.21,0.16,0)
    let elbow=vec3(0.37+x*0.27,y+0.22,front+0.10)
    let hand=grip+vec3(x*0.165,0.01,0)
    for (p,q,r) in [(a,elbow,0.050'f32),(elbow,hand,0.038'f32)]:
      let (p0,q0)=(p,q)
      b.add CarTrim.coat,sweep(proc(t:float32):Point[Local]=(let v=lerp(p0,q0,t);localPoint(v[0],v[1],v[2])),r,6,10)
    b.egg(CarTrim.skin,hand,vec3(0.07,0.09,0.09))
  b.egg(CarTrim.ink,vec3(0.37,y+0.09,front+0.16),vec3(0.40,0.19,0.56))
  b.group=""

proc rubber(b:var Bench) =
  ## Four wheels, each about its own axle, the outside face along +X.
  let s=b.shape
  let (r,w)=(s.wheel,s.wide)
  let rimR=r*(if s.height>2.2:0.60'f32 elif s.cladding:0.66'f32 else:0.655'f32)
  var tyre:seq[Profile]
  let hw=w/2
  let ring:seq[array[2,float32]]= @[[rimR-0.012'f32,-hw*0.78'f32],[rimR+0.006'f32,-hw*0.90'f32],[lerp(rimR,r,0.45'f32),-hw],[r-0.030'f32,-hw*0.965'f32],[r-0.010'f32,-hw*0.86'f32],[r-0.001'f32,-hw*0.70'f32],
            [r,-hw*0.50'f32],[r-0.008'f32,-hw*0.47'f32],[r-0.008'f32,-hw*0.40'f32],[r,-hw*0.37'f32],[r,-hw*0.05'f32],[r-0.008'f32,-hw*0.03'f32],
            [r-0.008'f32,hw*0.03'f32],[r,hw*0.05'f32],[r,hw*0.37'f32],[r-0.008'f32,hw*0.40'f32],[r-0.008'f32,hw*0.47'f32],[r,hw*0.50'f32],
            [r-0.001'f32,hw*0.70'f32],[r-0.010'f32,hw*0.86'f32],[r-0.030'f32,hw*0.965'f32],[lerp(rimR,r,0.45'f32),hw],[rimR+0.006'f32,hw*0.90'f32],[rimR-0.012'f32,hw*0.78'f32]]
  for q in ring:
    tyre.add (radius:q[0].float32,height:q[1].float32)
  let axle=roll(radians(-PI.float32/2)) # A revolve stands on Y. Lay it along X.
  let tread=revolve(tyre,(if b.coarse:24 else:52)).moved(axle)
  let alloy=toSculptAutoMesh(buildSpokeRimMesh(rimR=rimR,hubR=rimR*0.27,width=w*0.90,spokePairs=(if s.height>2.2:4 elif s.cladding:6 else:5),dishDepth=w*0.12,sides=(if b.coarse:24 else:48)))
  alloy.varying=newSeq[Vec3]()
  let disc=revolve(@[(radius:0.012'f32,height: -0.010'f32),(radius:rimR*0.76'f32,height: -0.010'f32),(radius:rimR*0.76'f32,height:0.010'f32),(radius:0.012'f32,height:0.010'f32)],36).moved(axle)
  let drum=revolve(@[(radius:0.012'f32,height: -w*0.30'f32),(radius:rimR*0.93'f32,height: -w*0.30'f32),(radius:rimR*0.93'f32,height: -w*0.24'f32),(radius:0.012'f32,height: -w*0.24'f32)],30).moved(axle)
  let cap=ball(0.5,20,10).moved(moveBy(w*0.5-w*0.12-0.012,0,0)*stretch(0.03,rimR*0.34,rimR*0.34))
  for i in 0..3:
    b.group=""
    b.add CarTrim.rubber,tread,"tyre",i
    b.add CarTrim.rim,merged([alloy,disc]),"rim",i
    b.add CarTrim.under,drum,"drum",i
    b.add CarTrim.gloss,cap,"cap",i

proc livery(b:var Bench) =
  ## What makes a yellow sedan a taxi.
  let s=b.shape
  b.box(CarTrim.black,vec3(0,s.height+0.018,-0.18),vec3(0.60,0.035,0.17),0.012)
  b.group="sign" # It comes off: put its parts' label, "sign.", in `gone`.
  b.box(CarTrim.sign,vec3(0,s.height+0.100,-0.18),vec3(0.56,0.135,0.13),0.030)
  for back in [false,true]:
    b.letters(CarTrim.ink,moveBy(0,s.height+0.100,-0.18+(if back: -0.0655'f32 else:0.0655))*spin(0,(if back:180'f32 else:0),0),"TAXI",0.080)
  b.group=""
  let r=s.hull
  for right in [false,true]:
    for d in 0..1:
      b.group="door." & $(d*2+ord(right))
      let (a,c)=(r.beside(s.doors[d])+0.008'f32,r.beside(s.doors[d+1])-0.008'f32)
      for i in 0..<16:
        for row in 0..1:
          if (i+row) mod 2==0:continue
          let k=lerp(a,c,i.float32/16)
          b.panel(right,k,lerp(a,c,(i+1).float32/16),0.475+0.045*row.float32,0.520+0.045*row.float32,CarTrim.ink,sink= -0.0014,nu=1,nv=1,gap=0,flange=0)
      if d==0:
        let q=s.onWall((if right:6-lerp(a,c,0.5) else:lerp(a,c,0.5)),0.37,0.002)
        b.letters(CarTrim.ink,q,"TAXI",0.115)
    b.group=""

proc cityCar*(body:Body,plate="4R7 X209",coarse=false):CityCar =
  ## Builds one. Do it once and share it: every car of a kind is the same meshes. `coarse`
  ## is a third of the weight, for the far end of the street.
  var b=Bench(shape:shapeOf(body),plate:plate,coarse:coarse)
  let s=b.shape
  b.nose
  b.flanks
  b.tail
  b.lids
  b.greenhouse
  b.inside
  if not coarse:b.somebody
  if body==taxi:b.livery
  b.rubber
  # One mesh for each finish of each thing that moves. Panes stay single, to be broken.
  var made:seq[CarPart]
  var piles:seq[tuple[part:CarPart,meshes:seq[Mesh]]]
  for p in b.parts:
    if p.wheel>=0 or p.trim==CarTrim.glass:
      made.add p
      continue
    var found=false
    for q in piles.mitems:
      if q.part.group==p.group and q.part.trim==p.trim:
        q.meshes.add p.mesh
        found=true
    if not found:piles.add (p,@[p.mesh])
  for q in piles:
    var p=q.part
    p.name=system.`$`(p.trim)
    p.mesh=merged(q.meshes)
    made.add p
  for p in made:p.mesh.keep
  result=CityCar(body:body,parts:made)
  let k=s.track
  result.hubs=[vec3(k,s.wheel,s.axle[0]),vec3(-k,s.wheel,s.axle[0]),vec3(k,s.wheel,s.axle[1]),vec3(-k,s.wheel,s.axle[1])]
  for d in 0..<s.rows:
    for right in 0..1:
      let x=if right==1: -1'f32 else:1'f32
      let e=s.wall(s.hull.beside(s.doors[d]),0.4)
      result.hinges.add Hinge(group:"door." & $(d*2+right),at:vec3(x*(e[0]-0.05),0.6,s.doors[d]-0.02),axis:vec3(0,x,0),swing: -62)
  result.hinges.add Hinge(group:"bonnet",at:vec3(0,s.top.at(s.glassFront)+0.01,s.glassFront-0.02),axis:vec3(1,0,0),swing: -48)
  let upright=abs(s.glassRear-s.rear)<0.3
  result.hinges.add Hinge(group:"boot",at:(if upright:vec3(0,s.height-0.05,s.roofRear) else:vec3(0,s.top.at(s.glassRear),s.glassRear+0.05)),
    axis:vec3(1,0,0),swing:(if upright:78'f32 else:62))

proc about(h:Hinge,share:float32):Pose =
  let a=h.swing*share
  moveBy(h.at[0],h.at[1],h.at[2])*spin(h.axis[0]*a,h.axis[1]*a,h.axis[2]*a)*moveBy(-h.at[0],-h.at[1],-h.at[2])

let trims:array[CarTrim,Finish]=[
  CarTrim.paint:enamel(vec3(0.5,0.5,0.5),0.2,0.24,coat=1,coatRoughness=0.03),
  CarTrim.glass:enamel(vec3(0.010,0.018,0.020),0.05,0.02,coat=1,coatRoughness=0.01,ior=1.52).coated(opacity=0.42),
  CarTrim.gloss:enamel(vec3(0.012,0.012,0.013),0.05,0.16,coat=0.8,coatRoughness=0.05),
  CarTrim.black:enamel(vec3(0.026,0.027,0.029),0.0,0.60),
  CarTrim.chrome:enamel(vec3(0.80,0.81,0.83),0.97,0.10),
  CarTrim.under:enamel(vec3(0.012,0.012,0.013),0.1,0.78),
  CarTrim.reflector:enamel(vec3(0.52,0.54,0.57),0.92,0.16),
  CarTrim.lens:enamel(vec3(0.02,0.025,0.03),0.02,0.012,coat=1,coatRoughness=0.006,ior=1.54).coated(opacity=0.16),
  CarTrim.lamp:enamel(vec3(0.8,0.82,0.85),0.1,0.2),
  CarTrim.tail:enamel(vec3(0.16,0.004,0.003),0.05,0.05,coat=1,coatRoughness=0.012).coated(opacity=0.48),
  CarTrim.brake:enamel(vec3(0.42,0.010,0.006),0.05,0.22,glow=vec3(0.16,0.003,0.001)),
  CarTrim.amber:enamel(vec3(0.80,0.26,0.02),0.05,0.22,coat=0.8,coatRoughness=0.03),
  CarTrim.white:enamel(vec3(0.78,0.78,0.75),0.0,0.35,coat=0.4),
  CarTrim.rubber:enamel(vec3(0.016,0.016,0.018),0.0,0.72),
  CarTrim.rim:enamel(vec3(0.50,0.51,0.53),0.90,0.26,coat=0.4,coatRoughness=0.08),
  CarTrim.cloth:enamel(vec3(0.050,0.048,0.047),0.0,0.88),
  CarTrim.card:enamel(vec3(0.034,0.033,0.033),0.0,0.74),
  CarTrim.sign:enamel(vec3(0.86,0.83,0.70),0.0,0.35,coat=0.5,glow=vec3(0.55,0.50,0.32)),
  CarTrim.ink:enamel(vec3(0.014,0.014,0.016),0.0,0.45),
  CarTrim.skin:enamel(vec3(0.46,0.27,0.18),0.0,0.55),
  CarTrim.coat:enamel(vec3(0.07,0.09,0.13),0.0,0.85)]
let
  lampLit=enamel(vec3(0.9,0.92,0.95),0,0.2,glow=vec3(7.5,7.9,8.6))
  brakeLit=enamel(vec3(0.6,0.02,0.01),0,0.2,glow=vec3(8.5,0.14,0.05))

proc put*(a:var Sculpture,site:Mount,car:CityCar,paint:Finish,state=CarState(),t=1e6'f32,seed=1'u32) =
  ## `site` is the road under the middle of it. `t` is the clock `state.dents` run on.
  # Metal that has finished bending looks the same from then on.
  let shop=state.bodywork
  let settled=shop!=nil and state.dents.len>0 and state.dents.allIt(t-it.first>=max(it.last-it.first,0.03))
  if settled and (shop.dents!=state.dents or shop.seed!=seed or shop.panels.len!=car.parts.len):
    shop.dents=state.dents
    shop.seed=seed
    shop.panels=newSeq[Mesh](car.parts.len)
  for i,p in car.parts:
    if p.group=="driver" and not state.driver:continue
    let label=(if p.group.len>0:p.group & "." else:"") & p.name
    if label in state.gone:continue
    let stock=case p.trim
      of CarTrim.paint:paint
      of CarTrim.lamp:(if state.lit:lampLit else:trims[p.trim])
      of CarTrim.brake:(if state.braking:brakeLit else:trims[p.trim])
      else:trims[p.trim]
    var place=moveBy(0,0,0)
    if p.wheel>=0:
      let h=car.hubs[p.wheel]
      let left=p.wheel mod 2==0
      let turned=state.rolled[p.wheel]*180/PI.float32
      place=moveBy(h[0],h[1]+state.sunk[p.wheel],h[2])*spin(0,(if p.wheel<2:state.steer else:0'f32)+(if left:0'f32 else:180),0)*spin((if left:turned else: -turned),0,0)
      a.put(site,"wheel." & $p.wheel & "." & p.name,p.mesh,stock,place)
      continue
    for h in car.hinges:
      if h.group!=p.group:continue
      for q in state.open:
        if q.group==p.group:place=h.about(q.share)
    var mesh=p.mesh
    if settled and shop.panels[i]!=nil:mesh=shop.panels[i]
    elif state.dents.len>0:
      mesh=p.mesh.crumple(moveBy(0,0,0),state.dents,t,seed)
      if settled:
        if mesh.triangles.len>0:mesh.keep
        shop.panels[i]=mesh
    if mesh.triangles.len>0:a.put(site,label & "." & $i,mesh,stock,place)
func paneNames*(car:CityCar):seq[string] =
  ## Every window, as `gone` wants it.
  for p in car.parts:
    if p.trim==CarTrim.glass:result.add (if p.group.len>0:p.group & "." else:"") & p.name
