## Rigid spectacles fitted once in the performer's neutral head coordinates.
## +Z faces the camera, +Y is up. Local lengths are metres.
import std/math
import ./acting, ./surface
from ./groom import raycastMesh
import ../../cg/modeling_projected_triangle_grid_nim/src/projected_triangle_grid_lib

type
  FramePart = tuple[name:string,mesh:Mesh,finish:Finish,pose:Pose]
  SpectacleFit* = ref object
    parts:seq[FramePart]
    centres*,noseContacts*,earSeats*:array[2,Vec3]
    radii*:array[2,float32]

dualSurface pane:
  # Evaluate at the actual ray angle, including the light reaching the eye.
  let grazingAngle=1-clamp(facing,0,1)
  let square=grazingAngle*grazingAngle
  opacity=0.007+0.993*square*square*grazingAngle

func at(p:Vec3):Pose = moveBy(p[0],p[1],p[2])

proc fitSpectacles*(role:Performer,dropMm=5'f32,tiltDeg=10'f32,
                    metal=enamel(vec3(0.287,0.189,0.102),0.83,0.265)):SpectacleFit =
  ## Fit from eye spacing, nasal slopes, brow relief and temple width.
  ## Positive tilt brings the lower edges closer to the cheeks.
  if role==nil or dropMm notin 0'f32..12'f32 or tiltDeg notin 0'f32..18'f32:
    raise newException(ValueError,"Expected a performer, 0–12 mm drop and 0–18 degree tilt")
  let middle=(role.eyes[0]+role.eyes[1])*0.5'f32
  let half=(role.eyes[1][0]-role.eyes[0][0])*0.5'f32
  if half notin 0.018'f32..0.045'f32:raise newException(ValueError,"Expected adult eye spacing")
  var head=role.perform(expression(),levels=2)
  var grid=projectedGrid[array[3,int32],64,32]([middle[0]-0.08'f32,middle[1]-0.04'f32],0.0025'f32)
  for tri in head.triangles:
    let a=head.vertices[tri[0]].rawVec3
    let b=head.vertices[tri[1]].rawVec3
    let c=head.vertices[tri[2]].rawVec3
    if max(a[2],max(b[2],c[2]))>=middle[2]-0.04:
      grid.insert(a,b,c,tri,0.0001)
  proc front(x,y:float32):auto =
    raycastMesh(addr head,grid.candidates(x,y),vec3(x,y,middle[2]+0.15),vec3(0,0,-1))
  let rx=clamp(half*0.90'f32,0.022'f32,0.026'f32)
  let ry=rx*0.755'f32
  let inset=clamp(half*0.30'f32,0.007'f32,0.010'f32)
  let cy=middle[1]-0.001'f32*dropMm
  var depth=middle[2]+0.024'f32
  var frames:array[2,Pose]
  # Solve a single frame depth for both lenses. The upper wire must clear
  # the brow even though the lower wire leans in toward the cheek.
  for i in 0..1:
    let sign=2*i.float32-1
    frames[i]=moveBy(middle[0]+sign*(inset+rx),cy,0)*
      yaw(radians(0.13*sign))*pitch(radians(tiltDeg*Turn/360))*stretch(rx,ry,1)
    for j in 0..<64:
      let a=Turn*j.float32/64
      let q=apply(frames[i],localPoint(cos(a),sin(a),0)).rawVec3
      let skin=front(q[0],q[1])
      if skin.hit:depth=max(depth,skin.pos[2]+0.0022'f32-q[2])
  new result
  result.radii=[rx,ry]
  let rim=torus(0.024,0.00079,96,10)
  let lens=patch(96,24,proc(u,v:float32):Point[Local] =
    let r=0.0004+0.9996*v
    localPoint(r*cos(Turn*u),r*sin(Turn*u),0.0029*(1-v*v)),true)
  let glass=enamel(vec3(0.69,0.74,0.76),1,0.123).withSurface(pane)
  let pad=ball(0.001,24,12)
  let amber=enamel(vec3(0.33,0.20,0.105),0.16,0.32)
  var ends:array[2,Vec3]
  for i in 0..1:
    let sign=2*i.float32-1
    let frame=moveBy(0,0,depth)*frames[i]
    let suffix = $i
    result.centres[i]=apply(frame,localPoint(0,0,0)).rawVec3
    # Scale the original millimetre wire profile independently of lens size.
    let wire=frame*stretch(1/0.024'f32,1/0.024'f32,1)*pitch(radians(Turn/4))
    result.parts.add ("rim"&suffix,rim,metal,wire)
    result.parts.add ("lens"&suffix,lens,glass,frame)
    func edge(side,angle:float32):Vec3 =
      apply(frame,localPoint(side*cos(angle),sin(angle),0)).rawVec3
    ends[i]=edge(-sign,0.31)
    let seat=front(middle[0]+sign*inset*0.88,cy-0.003)
    if not seat.hit:raise newException(ValueError,"Missing nasal support surface")
    result.noseContacts[i]=seat.pos
    let n=seat.normal
    let centre=seat.pos+n*0.00085
    let facing=yaw(radians(arctan2(n[0],n[2])))*pitch(radians(-arcsin(clamp(n[1],-1'f32,1'f32))))
    result.parts.add ("pad"&suffix,pad,amber,at(centre)*facing*stretch(1.55,3.55,0.95))
    let socket=edge(-sign,0.17)
    let support=sweep(proc(t:float32):Point[Local] =
      Point[Local](socket+(centre-socket)*t+vec3(sign*0.0008,0.0016,0)*sin(t*Turn/2)),0.00057,16)
    result.parts.add ("support"&suffix,support,metal,moveBy(0,0,0))
    let hinge=edge(sign,0.25)
    let earZ=middle[2]-0.072'f32
    let probe=raycastMesh(addr head,head.triangles,
      vec3(middle[0]+sign*0.15,middle[1]+0.010,earZ),vec3(-sign,0,0))
    if not probe.hit:raise newException(ValueError,"Missing temple support surface")
    let earX=probe.pos[0]+sign*0.0021'f32
    let top=raycastMesh(addr head,head.triangles,
      vec3(earX,middle[1]+0.022,earZ),vec3(0,-1,0))
    let earY=if top.hit:top.pos[1]+0.00155'f32 else:middle[1]+0.009'f32
    result.earSeats[i]=vec3(earX,earY,earZ)
    let arm=sweep(proc(t:float32):Point[Local] =
      # Sweep the endpiece outwards before the arm passes the cheek.
      let z=hinge[2]+(earZ-0.020'f32-hinge[2])*t
      let u=clamp((hinge[2]-z)/(hinge[2]-earZ),0'f32,1'f32)
      let bend=max(0'f32,(earZ-0.005'f32-z)/0.015'f32)
      localPoint(earX+(hinge[0]-earX)*pow(1-u,10'f32)-sign*0.002*bend*bend,
        hinge[1]+(earY-hinge[1])*u-0.019*bend*bend,z),0.00105,64)
    result.parts.add ("arm"&suffix,arm,metal,moveBy(0,0,0))
    result.parts.add ("hinge"&suffix,pad,metal,at(hinge)*stretch(1.55,1.9,1.45))
  let bridge=sweep(proc(t:float32):Point[Local] =
    Point[Local](ends[0]+(ends[1]-ends[0])*t+vec3(0,0.0038,0.0012)*sin(t*Turn/2)),0.00093,24)
  result.parts.add ("bridge",bridge,metal,moveBy(0,0,0))

proc wearSpectacles*(art:var Sculpture,site:Mount,fit:SpectacleFit) =
  ## Parent to the same head pose as the face. No per-frame surface searches.
  if fit==nil:raise newException(ValueError,"Fit the frame before dressing the actor")
  for p in fit.parts:art.put(site,p.name,p.mesh,p.finish,p.pose)
