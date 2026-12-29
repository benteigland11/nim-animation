## Actor-space muscle routes. Columns start at the sternum and wrap toward
## anatomical right. Half stations run from the collar to the pelvis.
import std/[math,macros]
import ./api
import ../../cg/modeling_contractile_path_nim/src/contractile_path_lib
export contractile_path_lib

const
  bodyColumns* = 40
  beltRing* = 18
  routeSamples* = 9

type
  BodyJoint* = enum lumbarFlex, spinalTwist, lateralBend, clavicleLift,
    shoulderFlex, elbowFlex, hipFlex, kneeFlex
  MotorCue* = enum curl, rotateIn, rotateOut, extendBack, liftArm, drawArm
  Landmark* = enum iliac, pubic, ribMargin, sternum, clavicle, scapula, humerus, sacrum
  JointRange* = object
    low*,high*:float32
  Attachment* = object
    bone*:Landmark
    column*,row*:int
  FibreRoute* = object
    name*:string
    side*:int
    drive*:MotorCue
    origin*,insertion*:Attachment
    radius*,shortening*:float32
    via*:array[routeSamples,int]
  Binding* = object
    vertex*,fibre*:int
    normal*,tangent*:float32
  AnatomyPlan* = object
    limits*:array[BodyJoint,JointRange]
    routes*:seq[FibreRoute]
    binding*:seq[Binding]
    fat*,stiffness*,damping*:float32
  RoutePose* = object
    path*:array[routeSamples,Vec3]
    state*:FibreState
    excitation*:float32
  BodyDrives* = array[2,array[MotorCue,float32]]

func jointRange*(lo,hi:float32):JointRange =
  ## Authored degrees become radians in the runtime rig.
  if not (lo in -180'f32..0'f32 and hi in 0'f32..180'f32 and lo<hi):
    raise newException(ValueError,"Joint range must include neutral")
  JointRange(low:degToRad(lo),high:degToRad(hi))

func attach*(bone:Landmark,col,row:int):Attachment =
  if col notin 0..bodyColumns div 2 or row notin 1..beltRing:
    raise newException(ValueError,"Attachment outside body grid")
  let valid=case bone
    of iliac,pubic,sacrum:row>=16
    of ribMargin:row in 10..14
    of sternum:row in 5..12
    of clavicle,scapula,humerus:row in 3..10
  if not valid:raise newException(ValueError,"Attachment misses its anatomical section")
  Attachment(bone:bone,column:col,row:row)

func routePair*(plan:var AnatomyPlan,name:string,a,b:Attachment,drive:MotorCue,
                radiusMm,shortening:float32) =
  if name.len==0 or not (radiusMm in 2'f32..55'f32 and shortening in 0.01'f32..0.5) or
      (a.column==b.column and a.row==b.row):
    raise newException(ValueError,"Invalid fibre path or material")
  for r in plan.routes:
    if r.name==name:raise newException(ValueError,"Duplicate muscle " & name)
  for side in 0..1:
    let sign=1-2*side
    var r=FibreRoute(name:name,side:side,origin:a,insertion:b,drive:drive,
                     radius:radiusMm*0.001,shortening:shortening)
    let dx=float32(b.column-a.column)
    let dy=float32(b.row-a.row)
    let norm=dx*dx+dy*dy
    for j in 0..<routeSamples:
      let t=j.float32/(routeSamples-1)
      let x=int(round(float32(a.column)+t*dx))
      let y=int(round(float32(a.row)+t*dy))
      r.via[j]=y*bodyColumns+(sign*x+bodyColumns) mod bodyColumns
    # Sparse skin bindings are compiled once, including the posterior seam.
    for row in 2..<beltRing:
      for col in 0..<bodyColumns:
        let x=float32((sign*col-a.column+bodyColumns*2+bodyColumns div 2) mod bodyColumns-bodyColumns div 2)
        let y=float32(row-a.row)
        let t=(x*dx+y*dy)/norm
        if t<=0 or t>=1:continue
        let d2=((x-dx*t)*20)^2+((y-dy*t)*24)^2
        let w=exp(-d2/(2*radiusMm*radiusMm))*sin(PI.float32*t)
        if w>0.008:
          plan.binding.add Binding(vertex:row*bodyColumns+col,fibre:plan.routes.len,
            normal:w,tangent:w*(0.5-t))
    plan.routes.add r

func finishPlan*(p:AnatomyPlan):AnatomyPlan =
  for j,v in p.limits:
    if v.low>=v.high:raise newException(ValueError,"Missing limit " & $j)
  if p.routes.len==0 or p.binding.len==0 or not (p.fat in 0.001'f32..0.045 and
      p.stiffness in 100'f32..15000'f32 and p.damping in 1'f32..180'f32):
    raise newException(ValueError,"Incomplete muscle or tissue specification")
  p

macro humanAnatomy*(body:untyped):untyped =
  ## Compile named landmarks and bilateral muscles to a checked constant.
  ## First collect attachments so authors can use forward references.
  let p=genSym(nskVar,"actorPlan")
  var marks,limits,names:seq[string]
  var terms:seq[NimNode]
  var tissue=false
  var code=newStmtList()
  code.add quote do:
    var `p`:AnatomyPlan
  for line in body:
    if line.kind notin {nnkCall,nnkCommand}:error("Expected anatomy directive",line)
    let key=line[0].strVal
    if key=="anchor":
      if line.len!=5:error("anchor name, landmark, column, row",line)
      if line[1].strVal in marks:error("Duplicate anchor",line[1])
      marks.add line[1].strVal
      let call=newCall(bindSym"attach",line[2],line[3],line[4])
      call.copyLineInfo(line)
      terms.add call
  for line in body:
    let key=line[0].strVal
    case key
    of "anchor":continue
    of "limit":
      if line.len!=4:error("limit joint, minimum, maximum",line)
      if line[1].strVal in limits:error("Duplicate joint",line[1])
      limits.add line[1].strVal
      let j=line[1]
      let lo=line[2]
      let hi=line[3]
      code.add quote do:
        `p`.limits[`j`]=jointRange(`lo`,`hi`)
    of "tissue":
      if tissue or line.len!=4:error("One tissue thicknessMm, stiffness, damping",line)
      tissue=true
      let mm=line[1]
      let k=line[2]
      let c=line[3]
      code.add quote do:
        `p`.fat=float32(`mm`)*0.001
        `p`.stiffness=`k`
        `p`.damping=`c`
    of "pair":
      if line.len!=7:error("pair name, origin, insertion, drive, radiusMm, shortening",line)
      if line[1].strVal in names:error("Duplicate muscle",line[1])
      names.add line[1].strVal
      for i in 2..3:
        if line[i].strVal notin marks:error("Unknown attachment",line[i])
      code.add newCall(bindSym"routePair",p,newLit(line[1].strVal),
        terms[marks.find(line[2].strVal)],terms[marks.find(line[3].strVal)],line[4],line[5],line[6])
    else:error("Unknown anatomy directive " & key,line)
    code[^1].copyLineInfo(line)
  code.add newCall(bindSym"finishPlan",p)
  result=quote do:
    block:
      const compiled=block:
        `code`
      compiled
  when defined(showAnatomyExpansion): echo result.repr

const humanFrame* = humanAnatomy:
  limit lumbarFlex, -32, 64
  limit spinalTwist, -48, 48
  limit lateralBend, -38, 38
  limit clavicleLift, -16, 26
  limit shoulderFlex, -65, 162
  limit elbowFlex, 0, 156
  limit hipFlex, -50, 130
  limit kneeFlex, 0, 158
  anchor symphysis, pubic, 1, 18
  anchor crest, iliac, 7, 18
  anchor flank, iliac, 4, 18
  anchor floating, ribMargin, 8, 11
  anchor costal, ribMargin, 2, 12
  anchor lumbar, sacrum, 18, 18
  anchor blade, scapula, 16, 6
  anchor breast, sternum, 1, 9
  anchor collar, clavicle, 5, 5
  anchor armHead, humerus, 10, 8
  pair rectus, symphysis, costal, curl, 24, 0.26
  pair externalOblique, flank, floating, rotateOut, 26, 0.25
  pair internalOblique, crest, costal, rotateIn, 21, 0.24
  pair erector, lumbar, blade, extendBack, 24, 0.20
  pair pectoralis, breast, armHead, drawArm, 32, 0.27
  pair deltoid, collar, armHead, liftArm, 30, 0.28
  pair latissimus, lumbar, armHead, drawArm, 35, 0.23
  tissue 9, 2200, 34

func restricted*(p:AnatomyPlan,j:BodyJoint,x:float32):float32 =
  if not isFinite(x):raise newException(ValueError,"Nonfinite joint")
  clamp(x,p.limits[j].low,p.limits[j].high)
