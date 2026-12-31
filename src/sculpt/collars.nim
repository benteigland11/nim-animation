## The fitting surface comes from the actor's subdivided, posed throat.
## Skin and both cloth layers share angular stations from the centre front.
import std/math
import ./subtext, ./dynamics, ./clayclothes

const
  neckCols* = 40
  neckRows* = 5
  rollStart* = 6 # leave the front open for the tie and shirt points
  rollCols* = neckCols-2*rollStart+1
  rollRows* = neckRows-1
  shirtGap* = 0.0022'f32
  jacketGap* = 0.0036'f32

type
  CollarRig* = ref object
    stand:bool
    sim:Simulation
    shirt,jacket:Fabric
    skin:SurfaceTrack
  CollarFrame* = ref object
    ## In the actor's collar coordinates, metres. The jacket starts one
    ## course below the shirt and terminates at the lapels.
    stand*:bool
    skin*,shirt*,jacket*:seq[Vec3]
    report*:SimulationReport
  NeckSeat* = object
    turn*,bank*,incline*:float32
    lift*:array[2,float32]
  NeckTrack* = proc(t:Tick):NeckSeat {.closure,noSideEffect.}

func shirtIndex*(j:int,stand=false):int =
  if stand:
    (1+j div (neckCols+1))*neckCols+(j mod (neckCols+1)) mod neckCols
  else:
    (1+j div rollCols)*neckCols+rollStart+j mod rollCols

func intercept(o,d,a,b,c:Vec3):float32 =
  # Horizontal ray from inside the throat. Ignore the opposite side.
  if o[1]<min(a[1],min(b[1],c[1])) or o[1]>max(a[1],max(b[1],c[1])):return
  let e=b-a
  let f=c-a
  let h=cross(d,f)
  let det=dot(e,h)
  if abs(det)<1e-12:return
  let u=dot(o-a,h)/det
  if u < -1e-5 or u>1.00001:return
  let k=cross(o-a,e)
  let v=dot(d,k)/det
  if v < -1e-5 or u+v>1.00001:return
  dot(f,k)/det

proc throatSections*(role:Performer,note:ActingPose,seat:NeckSeat):seq[Point[Local]] =
  ## Actor-local points from the posed head, shared by the study skin and collar.
  let b=note.body
  let back=inverse(b.collar)
  if back.issues.len>0:raise newException(ValueError,"Invalid collar transform")
  let into=back.value*b.head
  let mesh=role.perform(b.face,1,role.reactionMotion(b,note.crown))
  var points=newSeq[Vec3](mesh.vertices.len)
  for i,q in mesh.vertices:points[i]=apply(into,q).rawVec3
  var faces:seq[array[3,int32]]
  for tri in mesh.triangles:
    if max(points[tri[0]][1],max(points[tri[1]][1],points[tri[2]][1])) >= -0.17 and
        min(points[tri[0]][1],min(points[tri[1]][1],points[tri[2]][1])) <= -0.06:
      faces.add tri
  var previous,slope:array[neckCols,float32]
  for row in 0..neckRows:
    for col in 0..<neckCols:
      let a= -Turn*col.float32/neckCols
      let s=sin(a)
      let c=cos(a)
      let facing=a+0.46*seat.turn
      let d=vec3(sin(facing),0,cos(facing))
      let y= -(0.102+0.024*c+0.007*c*c+(0.0036+0.0002*c*c)*row.float32)+
        0.021*(seat.bank*s-seat.incline*c)+seat.lift[int(s>0)]*s*s
      let o=vec3(0,y,0)
      var radius=0'f32
      for f in faces:
        let r=intercept(o,d,points[f[0]],points[f[1]],points[f[2]])
        radius=max(radius,r)
      # Some head shells end before the seam. Extrapolate only the
      # bottom two courses, following the last measured taper.
      if radius==0 and row>=neckRows-1:
        radius=previous[col]+clamp(slope[col],-0.002'f32,0.002'f32)
      slope[col]=radius-previous[col]
      previous[col]=radius
      if not (radius in 0.008'f32..0.13'f32):
        raise newException(ValueError,"No neck section at " & $[row,col] & " height " & $y)
      result.add apply(b.collar,Point[Local](o+d*radius))
  # Ease over the shallow tendon grooves. Never average across courses.
  for pass in 0..1:
    let raw=result
    for i,p in result.mpairs:
      let k=i mod neckCols
      let l=i-k+(k+neckCols-1) mod neckCols
      let r=i-k+(k+1) mod neckCols
      p=lerp(raw[i],lerp(raw[l],raw[r],0.5),0.35)

proc prepareCollars*(role:Performer,acting:ActingTrack,seat:NeckTrack,duration:Tick,
                     weight=1'f32,flex=1'f32,stand=false,easeMm=2'f32):CollarRig =
  ## Cache only the small collar sections. Interpolate the skin between
  ## film samples and integrate contacts on the 480 Hz scene clock.
  if role==nil or acting==nil or seat==nil or int64(duration)<=0:
    raise newException(ValueError,"Expected a cast performance with a duration")
  if not (easeMm in 0'f32..5'f32):raise newException(ValueError,"Expected 0..5 mm of collar ease")
  const stride=2000
  var keys:seq[seq[Point[Local]]]
  let film=if movementOnly:1'i64 else:(int64(duration)+stride-1) div stride
  for i in 0..film:
    let t=Tick(min(int64(duration),i*stride))
    keys.add role.throatSections(acting(t),seat(t))
  func atSkin(t:Tick,k:int):Point[Local] =
    let at=clamp(int64(t),0'i64,int64(duration))
    let i=min(int(at div stride),keys.high-1)
    let u=float32(at-i*stride)/float32(min(int64(stride),int64(duration)-i*stride))
    lerp(keys[i][k],keys[i+1][k],u)
  let each=movementOnly
  var (lastAt,last)=(-1'i64,newSeq[Point[Local]]())
  func skin(t:Tick):seq[Point[Local]] =
    if each:
      # Clay asks for a few frames, so measure those instead of the whole
      # film, and once for the shirt, the jacket and the throat together.
      let at=clamp(int64(t),0'i64,int64(duration))
      {.cast(noSideEffect).}:
        if at!=lastAt:
          last=role.throatSections(acting(Tick(at)),seat(Tick(at)))
          lastAt=at
        return last
    for k in 0..<keys[0].len:result.add atSkin(t,k)
  func seam(k:int,delta:Vec3):PathFn =
    result=func(t:Tick):Point[Local]=Point[Local](atSkin(t,k).rawVec3+delta)
  let width=if stand:neckCols+1 else:rollCols
  func outside(t:Tick):seq[Point[Local]] =
    let whole=if each:skin(t) else: @[]
    for i in 0..<width*(rollRows+1):
      let k=shirtIndex(i,stand)
      result.add(if each:whole[k] else:atSkin(t,k))
  var model:System
  result=CollarRig(skin:skin,stand:stand)
  template cutBand(outer:static bool,cols,rows:int,track:untyped,
                   kilograms,compliance,clearance,travel,friction:float32):Fabric =
    block:
      let q=track(Tick(0))
      let pattern=patch(cols-ord(outer),rows,proc(u,v:float32):Point[Local]=
        q[int(round(v*rows))*cols+int(round(u*float32(cols-ord(outer))))],not outer)
      for i,p in pattern.vertices.mpairs:
        # Keep the button and nape seated. Distribute the cutting ease
        # around the sides and leave it free to close under contact.
        let k=when outer:shirtIndex(i,stand) else:i
        let side=sin(Turn*float32(k mod neckCols)/neckCols)
        let extra=easeMm*0.001*(0.30+0.70*side*side)
        let allowance=clearance+extra+0.0006+float32(i div cols)*0.0003+(when outer:shirtGap else:0'f32)
        p=Point[Local](p.rawVec3+pattern.normals[i].rawVec3*allowance)
      let cloth=model.fabric(pattern,mass=kilograms,stretch=0.000012,flex=compliance)
      var lining:seq[Particle]
      when outer:
        for i in 0..<q.len:lining.add result.shirt.node(shirtIndex(i,stand))
      model.drapeOver(cloth,track,pattern.vertices,metres(clearance),metres(travel),friction,lining)
      for i in countup(cols*rows,q.high,2):
        let k=when outer:shirtIndex(i,stand) else:i
        let delta=pattern.vertices[i].rawVec3-q[i].rawVec3
        # Allow the throat seam to slide sideways during a turn.
        let slack=when outer:0.006'f32 else:0.0035+0.0025*max(0'f32,cos(Turn*float32(k mod neckCols)/neckCols))
        model.guideNode(cloth.node(i),seam(k,delta),Tick(0),metres(slack))
      cloth
  result.shirt=cutBand(false,neckCols,neckRows,skin,0.018,0.002,shirtGap,0.008,0.34)
  result.jacket=cutBand(true,width,rollRows,outside,0.041*weight,0.0008*flex,jacketGap,0.011,0.46)
  result.sim=model.simulate(settings(stepTicks=100,iterations=16,damping=15,
    airDensity=0,checkpointSteps=48,maxCheckpoints=40),start=Tick(-14400))

proc sampleCollars*(rig:CollarRig,t:Tick,back:Pose):CollarFrame =
  let frame=rig.sim.sample(t)
  result=CollarFrame(stand:rig.stand,report:rig.sim.report("collars",frame))
  for i,p in rig.skin(t):
    result.skin.add apply(back,p).rawVec3
    result.shirt.add apply(back,frame.position(rig.shirt.node(i))).rawVec3
  let width=if rig.stand:neckCols+1 else:rollCols
  for i in 0..<width*(rollRows+1):
    result.jacket.add apply(back,frame.position(rig.jacket.node(i))).rawVec3
