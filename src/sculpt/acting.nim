## Cast performance on an authored control cage. Coordinates in metres.
## A performance is sampled at absolute time, with no simulation history.
import std/[math, strutils]
import ./hit_program
import ./strand_pose
import ./face, ./effects, ./facialtissue, ./ocular
from ./living import VertexStrain, livingSkinResponse, attachStrain, bindMetrics
export face, facialtissue, ocular

type
  EyeOptics* = enum projectedIris, layeredCornea
  OrbitFit* = object
    heightMm*, depthMm*:float32  ## Positive raises or recesses both eye centres.
    lidBias*:float32  ## Fraction of blink added to the outer opening, removed inside.
  BrowStyle* = object
    tint*:Vec3
    thickness*:float32
    heightMm*,archMm*,spreadMm*:float32  ## Offsets from the fitted brow in millimetres.
  Muscle* = enum
    closeL = "eye-left-closure", closeR = "eye-right-closure",
    narrowL = "eye-left-slit", narrowR = "eye-right-slit",
    innerL = "eyebrows-left-inner-up", innerR = "eyebrows-right-inner-up",
    downL = "eyebrows-left-down", downR = "eyebrows-right-down",
    partLips = "mouth-open", seal = "mouth-compression",
    roundLips = "mouth-pursing", corners = "mouth-corner-puller",
    breatheL = "nose-left-dilatation", breatheR = "nose-right-dilatation",
    wideL = "eye-left-opened-up",
    wideR = "eye-right-opened-up",
    outerL = "eyebrows-left-extern-up",
    outerR = "eyebrows-right-extern-up",
    browL = "eyebrows-left-up",
    browR = "eyebrows-right-up",
    lowerStretch = "mouth-depression-retraction",
    lowerLipDown = "mouth-depression",
    upperLipUp = "mouth-elevation",
    lipRollOut = "mouth-eversion",
    speak = "mouth-parling",
    lipsApart = "mouth-part-later",
    protrude = "mouth-protusion",
    retract = "mouth-retraction",
    upperStretch = "mouth-upward-retraction",
    neckTension = "neck-platysma",
    pinchNose = "nose-compression",
    lowerNose = "nose-depression",
    wrinkleL = "nose-left-elevation",
    wrinkleR = "nose-right-elevation"
  Expression* = array[Muscle,float32]
  TissueMotion* = proc(cage:var ControlCage,expression:Expression,orbits:array[2,Pose]) {.closure.}
  NeckShape* = object
    width,depth,flare:float32
  Performer* = ref object
    neck:NeckShape
    rest,atlas:ControlCage
    anchors:FaceAnchors
    rolls:array[2,int]
    anatomy*:ref FaceAnatomy
    units:array[Muscle,ActionUnit]
    hasLower:bool
    margin,lower:array[2,array[9,int]]
    eyes*:array[2,Vec3]
  FaceLayout* = ref object
    role:Performer
    levels:int
    refinement:SubdivisionPlan
    source:seq[int32]
    uv:seq[array[2,float32]]
    triangles:seq[array[3,int32]]
  EyeLine* = object
    yaw*,pitch*:float32
  PigmentMap* = object
    offsets:array[16384,int32]
    data:string

const defaultBrow* = BrowStyle(tint:vec3(0.046,0.031,0.023),thickness:0.69)

func beat*(start,peak,hold,stop,t:float32):float32 =
  ## Ease in, hold and ease out. A single ledge is valid at peak == hold.
  if not (isFinite(t) and isFinite(start) and isFinite(stop) and start<peak and peak<=hold and hold<stop):
    raise newException(ValueError,"Invalid gesture times")
  ease(start,peak,t)-ease(hold,stop,t)

func blinkAt*(t,onset:float32,duration=0.174'f32):float32 =
  beat(onset,onset+0.36*duration,onset+0.47*duration,onset+duration,t)

func expression*(blink=0'f32,narrow=0'f32,concern=0'f32,frown=0'f32,
    jaw=0'f32,press=0'f32,purse=0'f32,smile=0'f32,inhale=0'f32):Expression =
  ## Left/right values can subsequently be adjusted independently.
  for u in [closeL,closeR]:result[u]=blink
  for u in [narrowL,narrowR]:result[u]=narrow
  for u in [innerL,innerR]:result[u]=concern
  for u in [downL,downR]:result[u]=frown
  for u in [breatheL,breatheR]:result[u]=inhale
  result[partLips]=jaw
  result[seal]=press
  result[roundLips]=purse
  result[corners]=smile

func lipRounding*(drive:Expression):float32 =
  ## Shared by the lip surface, independent corner pulls and enamel shading.
  ease(0.10,0.62,max(drive[roundLips],drive[protrude]))

func lateralFreedom*(drive:Expression):float32 =
  ## Keep the same antagonist response for the painted and independent pulls.
  1-0.88*drive.lipRounding

func articulation*(pose:Expression,unit:Muscle):float32 =
  ## A full blink wins over lid opening, including an overlapping held look.
  case unit
  of wideL:pose[unit]*(1-pose[closeL])
  of wideR:pose[unit]*(1-pose[closeR])
  of corners:pose[unit]*pose.lateralFreedom
  else:pose[unit]

func lineTo*(origin,target:Vec3):EyeLine =
  ## Angles in degrees. Target is head-local. Positive pitch looks up, positive yaw toward +X.
  let d = target-origin
  if not isFinite(d) or d[2]<=0:raise newException(ValueError,"Fixation must be in front of the eyes")
  EyeLine(yaw:arctan2(d[0],d[2])*360/Turn,pitch:arctan2(d[1],sqrt(d[0]^2+d[2]^2))*360/Turn)

proc readPerformer*(mesh,rig:string):Performer =
  ## The .mesh file supplies the rest positions. The companion .acting
  ## binding supplies quads, UVs, eye centres and sparse movement deltas.
  let verts = mesh.splitLines()
  let data = rig.splitLines()
  proc fields(lines:seq[string],index,count:int):seq[string] =
    if index notin 0..<lines.len:raise newException(ValueError,"Truncated cast data")
    result = lines[index].splitWhitespace()
    if result.len!=count:raise newException(ValueError,"Expected " & $count & " fields at row " & $(index+1))
  let dims = fields(data,0,3)
  let n = parseInt(dims[0])
  if n<=0 or n>=verts.len or n!=parseInt(verts[0]) or parseInt(dims[1])<1 or parseInt(dims[2])<n:raise newException(ValueError,"Cast binding and rest mesh disagree")
  new result
  proc xyz(row:seq[string],j=0):Vec3 =
    result = vec3(parseFloat(row[j]),parseFloat(row[j+1]),parseFloat(row[j+2]))
    if not isFinite(result):raise newException(ValueError,"Invalid cast coordinate")
  for i in 0..1:
    result.eyes[i] = xyz(fields(data,1+i,3))
  for i in 0..<n:
    let pos = xyz(fields(verts,1+i,3))+xyz(fields(data,3+i,3))
    discard result.rest.addVertex(pos,varying=pos)
  var pos = 3+n
  var control:seq[int32]
  for i in 0..<parseInt(dims[2]):
    let row = fields(data,pos,3)
    let k = parseInt(row[0])
    if k notin 0..<n:raise newException(ValueError,"Invalid atlas vertex")
    control.add k.int32
    let uv = [parseFloat(row[1]).float32,parseFloat(row[2]).float32]
    for v in uv:
      if not (v>=0 and v<=1):raise newException(ValueError,"Invalid UV")
    discard result.atlas.addVertex(result.rest.vertices[k],uv)
    inc pos
  for j in 0..<parseInt(dims[1]):
    var f,g:seq[int32]
    for k in fields(data,pos,4):
      let v = parseInt(k)
      if v notin 0..<control.len:raise newException(ValueError,"Invalid face vertex")
      f.add control[v]
      g.add v.int32
    result.rest.addFace(f)
    result.atlas.addFace(g)
    inc pos
  for lid in result.margin.mitems:
    let row = fields(data,pos,lid.len)
    for i,v in row:
      lid[i] = parseInt(v)
      if lid[i] notin 0..<control.len:raise newException(ValueError,"Invalid eyelid vertex")
    inc pos
  # First-generation bindings have no lower eyelid anchors.
  if pos<data.len and data[pos]=="lower-lids":
    inc pos
    result.hasLower = true
    for lid in result.lower.mitems:
      let row = fields(data,pos,lid.len)
      for i,v in row:
        lid[i] = parseInt(v)
        if lid[i] notin 0..<control.len:raise newException(ValueError,"Invalid lower lid")
      inc pos
  for unit in Muscle:
    # Only the complete original fourteen-unit prefix is a valid legacy rig.
    if unit==wideL and pos>=data.len-1 and (pos>=data.len or data[pos]==""):break
    let header = fields(data,pos,2)
    if header[0] != $unit:raise newException(ValueError,"Expected action " & $unit)
    result.units[unit].name = header[0]
    inc pos
    let count = parseInt(header[1])
    if count notin 0..n:raise newException(ValueError,"Invalid expression size")
    for i in 0..<count:
      let row = fields(data,pos,4)
      let k = parseInt(row[0])
      if k notin 0..<n:raise newException(ValueError,"Invalid expression vertex")
      result.units[unit].addDelta(k.int32,xyz(row,1))
      inc pos

  if pos<data.len and data[pos].startsWith("face-fit"):
    let header=fields(data,pos,2)
    if header[0]!="face-fit-v1" or not result.hasLower:
      raise newException(ValueError,"Expected face-fit-v1 with both eyelid contours")
    result.anchors.maturity=parseFloat(header[1]).float32
    for i,row in result.anchors.landmarks.mpairs:
      inc pos
      let ids=fields(data,pos,row.len)
      for j,id in ids:row[j]=parseInt(id)
      for j in 0..8:
        # Eyelid attachment IDs index the UV atlas, not the welded cage.
        result.anchors.upper[i][j]=control[result.margin[i][j]]
        result.anchors.lower[i][j]=control[result.lower[i][j]]
    result.anatomy=fitAnatomy(result.rest.vertices,result.eyes,result.anchors)
    # The compression target includes corner lift. Keep the central seal
    # and depth, but leave lifting the commissures to the smile target.
    for d in result.units[seal].deltas.mitems:
      let x=result.rest.vertices[d.index][0]
      let side=result.anatomy.side[ord(x>result.anatomy.mouth[0])]
      if d.offset[1]>0:d.offset[1]*=1-ease(0.24,0.94,side.lipSection(x).extent)
    inc pos
    if pos<data.len and data[pos].startsWith("lip-rolls"):
      let rolls=fields(data,pos,3)
      for i in 0..1:
        result.rolls[i]=parseInt(rolls[i+1])
        if result.rolls[i] notin 0..<n:raise newException(ValueError,"Invalid lip roll")

func supports*(role:Performer,unit:Muscle):bool =
  role.units[unit].deltas.len>0

func pigmentMap*(raw:string):PigmentMap =
  const stride = 2+16*16*3
  if raw.len==0 or raw.len mod stride!=0:raise newException(ValueError,"Invalid skin tiles")
  result.data = raw
  for off in countup(0,raw.high,stride):
    let idx = ord(raw[off])+256*ord(raw[off+1])
    if idx>=result.offsets.len or result.offsets[idx]!=0:raise newException(ValueError,"Invalid tile ID")
    result.offsets[idx] = int32(off+2)

func texel(m:PigmentMap,x,y:int):Vec3 {.inline,raises:[].} =
  let offset = m.offsets[(y shr 4)*128+(x shr 4)]
  if offset==0:return vec3(0.33,0.151,0.098)
  let base = offset.int+3*((y and 15)*16+(x and 15))
  for k in 0..2:
    let f = ord(m.data[base+k]).float32/255
    result[k] = f*f

func sampleSkin*(m:PigmentMap,u,v:float32):Vec3 {.raises:[].} =
  let x = clamp(2048*u-0.5,0'f32,2046.999'f32)
  let y = clamp(2048*v-0.5,0'f32,2046.999'f32)
  let i = int(x)
  let j = int(y)
  let a = x-i.float32
  let b = y-j.float32
  (m.texel(i,j)*(1-a)+m.texel(i+1,j)*a)*(1-b)+(m.texel(i,j+1)*(1-a)+m.texel(i+1,j+1)*a)*b

func dermalResponse*(dye:Vec3,p:ShadingPoint,s:var SurfaceResponse,eyeY = -0.105'f32,ageLines=1'f32,legacySmile=true) {.raises:[].} =
  let q = p.varying
  let pores = noise3(q*1680)
  let stain = noise3(q*145)
  let cloud = noise3(q*47)
  let oil = ease(0.042,0.013,abs(q[0]))*ease(0.05,0.08,q[2])
  s.dye = dye*(0.806+0.114*pores+0.129*stain+0.162*cloud)
  # Rest-space furrows. Fade the folds into the underlying pore variation.
  let x = abs(q[0])
  let front = ease(0.022,0.058,q[2])
  let moved = p.local.rawVec3-q
  let lift = ease(0.00005,0.00165,moved[1])
  let pinch = ease(0.00008,0.00125,abs(moved[0])+0.54*abs(moved[1]))
  let sign = if q[0]>0:1'f32 else: -1'f32
  let fit=p.anatomy
  let scatter=(stain-0.5)*0.0012
  var y=q[1]-eyeY
  var eyeX=0.029'f32
  var tailX=0.039'f32
  var tailY= -0.003'f32
  var lidTop=0.001'f32-22*(x-0.027)^2
  var lidBase= -0.006'f32+15*(x-eyeX)^2
  var lipY=y+0.067-4*x*x+0.00056*cos(x*410)
  var lips=ease(0.022,0.010,x)*ease(0.011,0.003,abs(lipY))*ease(0.072,0.087,q[2])
  var creaseX=0.016-(y+0.044)*0.43
  var cheek=ease(-0.033,-0.047,y)*ease(-0.078,-0.057,y)*front
  var cheekX=0.032'f32
  var cheekY= -0.028'f32
  var noseY= -0.037'f32
  var strength=ageLines
  if fit!=nil:
    template side:untyped=fit.side[ord(q[0]>fit.mouth[0])]
    y=q[1]-side.eye[1]
    eyeX=abs(side.eye[0])
    let rim=side.lidSection(q[0])
    lidTop=rim.upper-side.eye[1]
    lidBase=rim.lower-side.eye[1]
    tailX=abs(side.upper[8][0])
    tailY=(side.upper[8][1]+side.lower[8][1])*0.5-side.eye[1]
    let lip=side.lipSection(q[0])
    lipY=q[1]-lip.centre
    let span=if lipY>=0:lip.top-lip.centre else:lip.centre-lip.bottom
    lips=ease(1.05,0.82,lip.extent)*ease(1.12,0.54,abs(lipY)/max(0.0012'f32,span))*
      ease(-0.008,-0.001,q[2]-lip.depth)
    # Follow the fold from the ala through the cheek to just outside
    # the commissure. Compression strengthens the fold in the posed skin.
    let arc=side.smileFold(q[1])
    creaseX=arc.x
    let v=arc.extent
    cheek=ease(-0.12,0.16,v)*ease(1.1,0.71,v)*front
    cheekX=abs(side.cheek[0])
    cheekY=side.cheek[1]-side.eye[1]+0.005
    noseY=fit.nose[1]-side.eye[1]
    # Authored age strength still controls intensity. Avoid printing a
    # second deep fold over an already aged sculpt at rest.
    strength=ageLines*(0.43+0.17*fit.maturity+0.32*pinch+0.14*lift)
  y+=scatter
  let temple = ease(tailX-0.003,tailX+0.004,x)*ease(tailX+0.023,tailX+0.009,x)
  let forehead = ease(0.052,0.028,x)*ease(0.022,0.041,y)*ease(0.066,0.051,y)
  let lower = ease(0.019,0.009,abs(x-eyeX))
  var shade,slope,sideSlope:float32
  template furrow(distance,mask:float32) =
    block:
      let t = distance*1360
      if abs(t)<2.5:
        let w = exp(-t*t)*mask*front
        shade+=w*strength
        slope+=w*t*strength
  for i in -1..1:
    let k = i.float32
    furrow(y-tailY+k*0.0011+(x-tailX)*(0.13+0.34*k),temple*(0.48+0.96*pinch))
    furrow(y-0.042+k*0.005+0.002*sin(x*137+k*0.4),forehead*(0.54+0.74*lift))
  furrow(y-lidBase+0.0085-9*(x-eyeX)^2,lower*(0.52+0.58*lift))
  furrow(y-lidBase+0.0036,lower*0.45)
  furrow(y-lidTop-0.004,lower*ease(-0.004,0,moved[1])*0.96)
  let fold = (x-creaseX+0.00045*sin(167*y)+scatter)*790
  let brow = (x-0.005-0.12*(y-0.012)+0.00042*sin(283*y))*940
  let bridge = ease(0.009,0.018,y)*ease(0.036,0.022,y)*front
  let f = if legacySmile:exp(-fold*fold)*cheek*(0.51+pinch*0.53) else:0'f32
  let b = exp(-brow*brow)*bridge*(0.48+pinch*0.45)
  sideSlope = sign*(fold*f+brow*b)*strength
  shade+=(f+b)*strength
  let red = front*(0.71*exp(-1900*(x-cheekX)^2-3200*(y-cheekY)^2)+
    0.74*exp(-8600*x*x-6700*(y-noseY)^2))+ease(0.062,0.073,x)
  let socket = front*exp(-4500*(x-eyeX)^2-8200*(y+0.003)^2)
  if fit!=nil:
    # Soft attachment shadow on the skin immediately next to the lashes.
    let contact=exp(-1*((y-lidTop)/0.0021)^2)+0.47*exp(-1*((y-lidBase)/0.0018)^2)
    s.dye=s.dye*(1-0.24*lower*front*contact)
  # Fine pigment islands over the cheeks and temples. Separate narrow
  # vertical lip folds from the radial pattern of pores in the T-zone.
  let pits = skinPits(q)
  let spots = (0.50*ease(0.81,0.96,noise3(q*535))+0.87*skinFreckles(q))*front*ease(0.012,0.031,x)*ease(0.067,0.023,abs(y))
  let striae = noise3(vec3(q[0]*1550+stain*0.74,lipY*221,q[2]*140))
  let wet = lips*ease(0.009,0.002,abs(lipY+0.002))
  let blood = red*(0.14+0.26*cloud)+lips*0.29
  s.dye = vec3(s.dye[0]*(1.04+0.24*blood),s.dye[1]*(0.973-0.38*blood),s.dye[2]*(0.99-0.23*blood))*
    (1-0.244*min(shade,2.0'f32))*(1-0.16*socket)*(1+0.074*pits-0.247*spots+0.18*lips*(striae-0.5))
  s.roughness = 0.472-0.094*pits-0.079*oil+0.10*(pores-0.5)+0.059*(cloud-0.5)-0.091*wet
  s.coat = max(s.coat,wet*(0.14+striae*0.18))
  s.coatRoughness = 0.26+0.11*(striae-0.5)
  # Use the slope of a common height field in all three directions.
  # Relief fades across eyelids and lips, where the tissue is smoother.
  if p.strain[0]>0 or p.strain[1]>0:
    let bio = livingSkinResponse(0.036,s.roughness,
      VertexStrain(compression:p.strain[0],stretch:p.strain[1]))
    let pale = 1-bio.hemoglobin/0.036
    let foldDepth = p.strain[0]*min(1'f32,shade+0.21)
    s.dye = vec3(s.dye[0]*(1+0.025*pale),s.dye[1]*(1+0.23*pale),
      s.dye[2]*(1+0.14*pale))*(1-0.18*foldDepth)
    s.roughness += 0.52*(bio.roughness-s.roughness)
    slope *= 1+0.8*p.strain[0]
    sideSlope *= 1+0.8*p.strain[0]
  let cell = q*1230
  let radius = 0.29'f32
  let amplitude = (0.168+oil*0.041)*(1-0.63*socket-0.71*lips)
  var relief = vec3(0.46*sideSlope+0.22*lips*(striae-0.5),0.38*slope,0)
  for axis in 0..2:
    var d:Vec3
    d[axis] = radius
    relief[axis] += (noise3(cell-d)-noise3(cell+d))*amplitude
  var normal = p.normal.rawVec3
  for i in 0..2:
    let c = p.worldToLocal.cols[i]
    normal[i]+=relief[0]*c[0]+relief[1]*c[1]+relief[2]*c[2]
  s.normal = Normal[World](normal)

func complexion*(map:PigmentMap,p:ShadingPoint,s:var SurfaceResponse,eyeY = -0.105'f32,ageLines=1'f32) {.raises:[].} =
  dermalResponse(map.sampleSkin(p.u,p.v),p,s,eyeY,ageLines)

func regionalSkin*(p:ShadingPoint,s:var SurfaceResponse,eyeY = -0.103625'f32,
                   lift=0.13'f32,regions=1'f32) {.raises:[].} =
  ## Apply after complexion and character details. Distances in the adult
  ## head's neutral frame keep the finish attached during facial motion.
  ## With regions=0 this reproduces the middle setting in the finish study.
  let q = p.varying
  let x = abs(q[0])
  let y = q[1]-eyeY
  let wet = ease(0,0.17,s.coat)
  let tzone = ease(0.035,0.009,x)*ease(0.048,0.081,q[2])
  let variation = 0.086*(noise3(q*126)-0.5)+0.052*(noise3(q*372)-0.5)
  let base = lift*(1-0.14*tzone)+variation
  let front = ease(0.021,0.065,q[2])
  template patchAt(cx,cy,rx,ry:float32):float32 =
    ease(1,0,((x-cx)/rx)^2+((y-cy)/ry)^2)
  template region(anchor:untyped,xx,yy:float32):Vec3 =
    (if p.anatomy==nil:vec3(xx,yy,0) else:vec3(abs(anchor[0]),anchor[1]-eyeY,0))
  template side:untyped=p.anatomy.side[ord(q[0]>p.anatomy.mouth[0])]
  let pad=region(side.cheek,0.039,-0.032)
  let orbit=region(side.eye,0.029,0)
  let nose=region(p.anatomy.nose,0,-0.035)
  let jaw=region(p.anatomy.chin,0,-0.088)
  let cheek = patchAt(pad[0],pad[1],0.029,0.026)
  let underEye = patchAt(orbit[0],orbit[1]-0.014,0.025,0.013)
  let lid = patchAt(orbit[0],orbit[1],0.017,0.008)
  let forehead = patchAt(0,0.041,0.052,0.036)
  let tip = patchAt(nose[0],nose[1],0.014,0.014)
  let bridge = patchAt(0,-0.011,0.011,0.028)
  let chin = patchAt(jaw[0],jaw[1],0.028,0.022)
  let temple = patchAt(0.058,0.012,0.020,0.039)
  # A drier plane on either side of the nose. Keep the lips' own wet
  # margin and a restrained highlight on the bridge and eyelid.
  let delta = front*(0.044*cheek+0.038*underEye+0.022*chin-
    0.025*lid-0.037*tip-0.023*bridge-0.011*forehead)+0.018*temple
  let adjustment = base+clamp(regions,0'f32,1'f32)*delta
  s.roughness = clamp(s.roughness+(1-0.91*wet)*adjustment,0.28'f32,0.93'f32)

func validate*(pose:Expression) =
  for unit,v in pose:
    if not (v>=0 and v<=1):raise newException(ValueError,"Facial weight outside [0,1] for " & $unit)

const lipContact* = 0.58'f32  ## Bilabial closure in the cast speech rig.

func resolveExpression*(pose:Expression):Expression =
  ## Resolve after layering direction, speech and reflexes. Limits depend
  ## only on already resolved channels, so sampling twice is harmless.
  pose.validate()
  result=pose
  template limit(unit:static[Muscle],ceiling:float32) =
    result[unit]=min(result[unit],ceiling)
  template eyelid(shut,slit,opened:static[Muscle]) =
    # The slit and blink targets both travel over the globe. The remaining
    # opening stroke is already attenuated by the blink in articulation.
    limit(slit,1-result[shut])
    limit(opened,1-result[slit])
  eyelid(closeL,narrowL,wideL)
  eyelid(closeR,narrowR,wideR)

  # Preserve the shallow contact of F/V. At M/B/P the jaw and lip
  # elevators must yield, even when a laugh is still in progress.
  let free=1-ease(0,lipContact,result[seal])
  # Let the corners settle over a longer stroke than jaw closure to
  # avoid a sudden change of expression as the lips first meet.
  let compression=ease(0,0.78,result[seal])
  for u in [partLips,upperLipUp,lowerLipDown,lipsApart,speak,upperStretch,lowerStretch]:
    result[u]=min(result[u],free*free)
  limit(roundLips,1-0.84*compression)
  limit(protrude,1-result[roundLips])
  let rounding=max(result[roundLips],result[protrude])
  limit(retract,1-rounding)
  # A rounded or wide-open vowel leaves less travel for a lateral pull.
  let aperture=result[partLips]+0.35*(result[upperLipUp]+result[lowerLipDown])
  limit(corners,1-0.86*compression)
  limit(corners,1-0.92*ease(0.12,0.76,rounding))
  limit(corners,1-0.71*ease(0.26,0.72,aperture))

func restCount*(role:Performer):int = role.rest.vertices.len

func restPoint*(role:Performer,index:int):Vec3 =
  if index notin 0..<role.restCount:raise newException(ValueError,"Unknown cast landmark")
  role.rest.vertices[index]

proc reshape*(role:Performer,offsets:openArray[Vec3]):Performer =
  ## Freeze identity before evaluating expression units. Preserve UV seams,
  ## lash anchors and eye pivots. Targets must leave the orbits in place.
  if offsets.len!=role.restCount:raise newException(ValueError,"Mismatched head topology")
  new result
  result[] = role[]
  for i,d in offsets:
    let q = role.rest.vertices[i]+d
    if not isFinite(q):raise newException(ValueError,"Invalid facial displacement")
    result.rest.vertices[i] = q
    result.rest.varying[i] = q
  if role.anatomy!=nil:
    result.anatomy=fitAnatomy(result.rest.vertices,result.eyes,result.anchors)

func validateOrbit*(fit:OrbitFit) =
  if fit.heightMm notin -4'f32..4'f32 or fit.depthMm notin -3'f32..3'f32 or
      fit.lidBias notin -0.22'f32..0.22'f32:
    raise newException(ValueError,"Expected eye height ±4 mm, depth ±3 mm and lid bias ±0.22")

proc withOrbits*(role:Performer,spacingMm,tiltDeg:float32,fit=OrbitFit()):Performer =
  ## Total change in eye separation. Positive tilt raises both outer corners.
  ## Rigid across each lid and globe, fading into the brow, nose and cheek.
  if not (spacingMm in -5'f32..8'f32 and tiltDeg in -6'f32..6'f32):
    raise newException(ValueError,"Expected orbital spacing change in -5..8 mm and tilt in -6..6 degrees")
  fit.validateOrbit()
  if spacingMm==0 and tiltDeg==0 and fit==OrbitFit():return role
  if role.anatomy==nil:raise newException(ValueError,"Orbit shaping requires fitted eyes")
  let mid=0.5*(role.eyes[0][0]+role.eyes[1][0])
  let reach=0.5*(role.eyes[1][0]-role.eyes[0][0])
  if reach<0.021:raise newException(ValueError,"Expected separated adult eye centres")
  let angle=tiltDeg*(PI.float32/180)
  let c=cos(angle)
  let s=sin(angle)
  let move=spacingMm*0.0005
  func remap(p:Vec3):Vec3 =
    let i=ord(p[0]>mid)
    let sign=2*i.float32-1
    let d=p-role.eyes[i]
    let w=ease(0,reach-0.016,abs(p[0]-mid))*ease(0.043,0.017,abs(d[0]))*
      ease(0.034,0.011,abs(d[1]))*ease(-0.020,-0.003,d[2])
    p+vec3(sign*move+(c-1)*d[0]-sign*s*d[1],sign*s*d[0]+(c-1)*d[1]+fit.heightMm*0.001,
      -fit.depthMm*0.001)*w
  var offsets=newSeq[Vec3](role.restCount)
  for k,p in role.rest.vertices:offsets[k]=remap(p)-p
  result=role.reshape(offsets)
  for i,p in role.eyes:result.eyes[i]=remap(p)
  # Transport each action's endpoint as well as its origin. Full closure
  # lands on the transformed seam, including after a resting lid adjustment.
  for unit in Muscle:
    for d in result.units[unit].deltas.mitems:
      let p=role.rest.vertices[d.index]
      d.offset=remap(p+d.offset)-result.rest.vertices[d.index]
  if fit.lidBias!=0:
    # Use the undeformed canthi so the aperture profile travels with the socket.
    # Accumulate both lids before moving the cage. Each full stroke ends at
    # exactly the same closed seam, even with a later resting lift.
    var lift=newSeq[Vec3](role.restCount)
    for lid in [closeL,closeR]:
      let side=role.anatomy.side[ord(lid==closeL)]
      let inner=side.upper[0][0]
      let outer=side.upper[^1][0]
      for d in result.units[lid].deltas.mitems:
        let u=(role.rest.vertices[d.index][0]-inner)/(outer-inner)
        let delta=d.offset*(fit.lidBias*(2*ease(0.10,0.90,u)-1))
        lift[d.index]=lift[d.index]-delta
        d.offset=d.offset+delta
    result=result.reshape(lift)
  else:
    result.anatomy=fitAnatomy(result.rest.vertices,result.eyes,result.anchors)

proc withMaturity*(role:Performer,amount:float32):Performer =
  ## Rest-surface age blend for landmark-driven material and tissue fields.
  if role.anatomy==nil or amount notin 0'f32..1'f32:
    raise newException(ValueError,"Expected a fitted face and maturity in 0..1")
  new result
  result[]=role[]
  result.anchors.maturity=amount
  result.anatomy=fitAnatomy(result.rest.vertices,result.eyes,result.anchors)

func lipClearance*(role:Performer):float32 =
  ## Vertical separation of the two outer lip rolls, in metres.
  role.rest.vertices[role.rolls[0]][1]-role.rest.vertices[role.rolls[1]][1]

proc fittedContact*(role:Performer):Performer =
  ## Ease overly separated neutral rolls together. Taper to zero at the
  ## vermilion border and behind the seam, leaving the bite pivot in place.
  if role.anatomy==nil or role.rolls[0]==role.rolls[1]:return role
  let excess=role.lipClearance-0.00205
  if excess<=0:return role
  let amount=min(0.00145'f32,excess*1.55)
  var offsets=newSeq[Vec3](role.restCount)
  for i,q in role.rest.vertices:
    let band=role.anatomy.side[ord(q[0]>role.anatomy.mouth[0])].lipSection(q[0])
    let y=q[1]-band.centre
    let w=ease(1.06,0.83,band.extent)*ease(0.010,0.002,abs(y))*ease(-0.003,-0.0004,q[2]-band.depth)
    offsets[i][1]= -clamp(y,-amount,amount)*w
  role.reshape(offsets)

proc withLidLift*(role:Performer,left,right:float32):Performer =
  ## Change the resting aperture by a fraction of each blink displacement.
  ## Extend the corresponding closing stroke to preserve the original seal.
  var offsets = newSeq[Vec3](role.restCount)
  for lid in [closeL,closeR]:
    let lift = if lid==closeL:left else:right
    if not (lift >= -0.25 and lift<=0.25):
      raise newException(ValueError,"Resting lid lift must be in -0.25..0.25")
    for d in role.units[lid].deltas:
      offsets[d.index] = offsets[d.index]-d.offset*lift
  result = role.reshape(offsets)
  for lid in [closeL,closeR]:
    let lift = if lid==closeL:left else:right
    for d in result.units[lid].deltas.mitems:
      d.offset = d.offset*(1+lift)

proc controlOffsets*(role:Performer,unit:Muscle):seq[Vec3] =
  ## Dense control-point displacement at full activation, before subdivision.
  result = newSeq[Vec3](role.restCount)
  for d in role.units[unit].deltas:
    result[d.index] = result[d.index]+d.offset

func lowerLidTravel*(role:Performer,side:range[0..1],offsets:openArray[Vec3]):Vec3 =
  ## Integrate a control field along the lower lid in the rest frame.
  ## Sample the actual margin even when the receiving skin avoids the eye.
  if role.anatomy==nil or offsets.len!=role.restCount:
    raise newException(ValueError,"Expected a fitted lid and matching controls")
  let row=role.anchors.lower[side]
  let rim=role.anatomy.side[side].lower
  var span:float32
  for i in 1..row.high:
    let width=length(rim[i]-rim[i-1])
    result=result+(offsets[row[i]]+offsets[row[i-1]])*(0.5*width)
    span+=width
  result=result*(1/span)

func neckShape*(width,depth,flare:float32):NeckShape =
  ## Retained transverse and sagittal fractions of the cast mesh at the
  ## root, plus the lateral spread of the upper trapezius per side in mm.
  if not (width in 0.65'f32..1.1'f32 and depth in 0.5'f32..1'f32 and
          flare in 0'f32..12'f32):
    raise newException(ValueError,"Expected neck width, depth and trapezius allowance")
  NeckShape(width:width,depth:depth,flare:flare*0.001)

proc withNeck*(role:Performer,shape:NeckShape):Performer =
  ## Bind before hair and clothing so the neutral and posed meshes agree.
  if shape.width==0:raise newException(ValueError,"Expected a fitted neck")
  new result
  result[]=role[]
  result.neck=shape

func seatNeck(shape:NeckShape,center,p:Vec3):Vec3 =
  result=p
  if shape.width==0:
    # Legacy cropped cages without a fitted body block.
    let join=ease(-0.168,-0.247,p[1])*ease(0.044,0.006,p[2])
    result[0]*=1-0.35*join
    result[2]=p[2]*(1-0.463*join)+0.014*join
    return
  let drop=center[1]-p[1]
  let rear=ease(0.045,0.008,p[2])
  let root=ease(0.068,0.143,drop)*rear
  if root==0:return
  # Keep the jawline. Widen the paired muscle bellies below it, then
  # feather into the cropped shoulder wings instead of scaling the head.
  let x=p[0]-center[0]
  let side=clamp(x/0.034,-1'f32,1'f32)
  let spread=ease(0.080,0.126,drop)*ease(0.093,0.048,abs(x))*rear
  result[0]=center[0]+x*(1-(1-shape.width)*root)+side*shape.flare*spread
  result[2]=p[2]*(1-(1-shape.depth)*root)+0.009*root
  # The scan includes the beginning of each shoulder. Turn these cut
  # wings under the torso shell, retaining the central neck silhouette.
  let wing=ease(0.049,0.086,abs(x))*ease(0.098,0.130,drop)
  result[0]*=1-0.25*wing
  result[1]-=0.024*wing
  result[2]*=1-0.26*wing

proc bindTissue*(role:Performer,profile=naturalTissue,levels=1):TissueMap =
  if role.anatomy!=nil and profile!=default(TissueProfile):
    result=bindTissue(role.rest.toMesh(levels),role.anatomy,profile)

proc bindLids*(role:Performer,profile=naturalLids,levels=1):LidMap =
  if role.anatomy!=nil and profile!=default(LidProfile):
    result=bindLids(role.rest.toMesh(levels),role.anatomy,profile)

func lidDrive*(pose:Expression):array[2,LidDrive] =
  for i in 0..1:
    result[i]=LidDrive(blink:pose[[closeR,closeL][i]],squeeze:pose[[narrowR,narrowL][i]],
      wide:pose.articulation([wideR,wideL][i]))

func tissueLoad*(pose:Expression):TissueLoad =
  for i in 0..1:
    let squeeze=pose[[narrowR,narrowL][i]]
    let blink=pose[[closeR,closeL][i]]
    result[i][lowerLid]=0.38*squeeze+0.16*blink
    result[i][cheekPad]=0.26*pose[corners]+0.12*squeeze
    result[i][nasalWing]=0.24*pose[[breatheR,breatheL][i]]
    result[i][lipCorner]=0.34*pose[corners]+0.23*pose[seal]

proc shapeAperture(role:Performer,cage:var ControlCage,drive:Expression) =
  ## The jaw target tells us which roll a vertex travels with, even where
  ## the lips touch or their vertical order reverses in a shaped identity.
  if role.anatomy==nil:return
  let free=1-ease(0.10,lipContact,drive[seal])
  let open=free*ease(0,0.125,drive[partLips]+0.38*drive[lipsApart]+0.2*drive[upperLipUp])
  if open==0:return
  let rounded=drive.lipRounding
  let spread=drive[corners]*(1-rounded)
  let centre=role.anatomy.mouth
  for d in role.units[partLips].deltas:
    let q=role.rest.vertices[d.index]
    if abs(q[0]-centre[0])>0.036 or abs(q[1]-centre[1])>0.019:continue
    let line=role.anatomy.side[ord(q[0]>centre[0])].lipSection(q[0])
    let x=line.extent
    let falloff=ease(1.2,0.75,x)*ease(0.015,0.004,abs(q[1]-line.centre))*
      ease(-0.007,-0.001,q[2]-line.depth)
    if falloff==0:continue
    let lower=ease(0.007,0.021,-d.offset[1])
    let flank=ease(0.15,0.82,x)
    # A smile raises the lip beneath the alae. A funnel draws both corners
    # inward and drapes the upper roll over the fixed incisal edges.
    let lift=spread*(0.0021+0.0003*flank)
    let cover=rounded*(0.0031+0.0014*flank)
    let drop=min(0.0025'f32,0.008*drive[lowerLipDown])
    let dy=(1-lower)*(lift-cover)+lower*(rounded*0.0019*flank-drop)
    let dx= -0.22*rounded*(q[0]-centre[0])
    cage.vertices[d.index]=cage.vertices[d.index]+vec3(dx,dy,0.0016*rounded)*(falloff*open)

proc sampleFace(role:Performer,pose:Expression,layout:FaceLayout,levels=1,motion:TissueMotion=nil,
              orbits=default(array[2,Pose]),reflex=default(Reflex),tissue:TissueMap=nil,lids:LidMap=nil,welded=false):Mesh =
  if levels notin 0..3:raise newException(ValueError,"Expected zero to three subdivisions")
  if layout!=nil and (layout.role!=role or layout.levels!=levels):
    raise newException(ValueError,"Face layout requires the bound performer and detail")
  let drive=pose.resolveExpression
  var cage = role.rest
  for unit in Muscle:
    let v = drive.articulation(unit)
    # Bind coordinates in varying must stay signed and identical between poses.
    if v==0:continue
    if not role.supports(unit):raise newException(ValueError,"Missing action " & $unit)
    for d in role.units[unit].deltas:
      cage.vertices[d.index] = cage.vertices[d.index]+d.offset*v
  role.shapeAperture(cage,drive)
  let centre=(role.eyes[0]+role.eyes[1])*0.5
  for point in cage.vertices.mitems:point=role.neck.seatNeck(centre,point)
  if reflex.press!=0 or reflex.pull!=[0'f32,0'f32]:
    let seam=(role.eyes[0]+role.eyes[1])*0.5+vec3(0,-0.066,0.020)
    for i,p in cage.vertices.mpairs:
      let q=cage.varying[i]
      let relative=if role.anatomy==nil:q-seam else:role.anatomy[].lipSpace(q)
      p=p+reflex.lipMotion(relative)
  if motion!=nil:motion(cage,drive,orbits)
  if layout!=nil and motion!=nil and
      (cage.faces!=role.rest.faces or cage.vertices.len!=role.rest.vertices.len):
    raise newException(ValueError,"Face layout requires the bound topology")
  # Subdivide geometry welded and UV islands separately. Both refinements
  # emit faces in the same order, even at seams along the underside of the jaw.
  let bound=layout!=nil and layout.source.len!=0 and not welded and
    (motion==nil or layout.refinement.matchesSubdivision(cage))
  var geo:ControlCage
  if bound:
    geo.vertices=layout.refinement.refinePositions(cage.vertices)
  else:
    geo=cage.subdivide(levels)
  tissue.applyTissue(role.anatomy,geo.vertices,drive.tissueLoad)
  lids.applyLids(role.anatomy,geo.vertices,drive.lidDrive)
  if welded:
    # Select diagonals in bind space so the closed neck stencil stays
    # identical through changes of expression and head rotation.
    let posed=move(geo.vertices)
    geo.vertices=geo.varying
    result=geo.toMesh(0)
    for i,v in posed:result.vertices[i]=Point[Local](v)
    result.recomputeNormals()
    return
  let smooth = if bound:layout.refinement.posedMesh(geo.vertices) else:geo.toMesh(0)
  if layout!=nil and layout.source.len!=0:
    # Triangle IDs and UV seams are those of the neutral binding. The welded
    # normals above still use the shortest diagonal of the current pose.
    let n=layout.source.len
    result=Mesh(vertices:newSeq[Point[Local]](n),normals:newSeq[Normal[Local]](n),
      uv:layout.uv,triangles:layout.triangles,varying:newSeq[Vec3](n))
    for i,k in layout.source:
      result.vertices[i]=smooth.vertices[k]
      result.normals[i]=smooth.normals[k]
      result.varying[i]=smooth.varying[k]
    return
  var atlas = role.atlas.subdivide(levels)
  var source = newSeq[int32](atlas.vertices.len)
  for i,f in atlas.faces:
    for j,k in f:
      source[k] = geo.faces[i][j]
  for i,k in source:
    atlas.vertices[i] = geo.vertices[k]
    atlas.varying[i] = geo.varying[k]
  result = atlas.toMesh(0)
  for i,k in source: result.normals[i] = smooth.normals[k]

  if layout!=nil:
    layout.source=move(source)
    layout.uv=result.uv
    layout.triangles=result.triangles

proc studyCage*(role:Performer,pose:Expression,motion:TissueMotion=nil):Mesh =
  ## Keep the geometric vertices shared across atlas seams when joining
  ## an opaque study head to a body. The textured face keeps its UV atlas.
  role.sampleFace(pose,nil,1,motion,welded=true)

proc bindFaceLayout*(role:Performer,levels=1):tuple[neutral:Mesh,layout:FaceLayout] =
  ## Bind welded vertex indices to UV seams once per character and detail level.
  result.layout=FaceLayout(role:role,levels:levels,refinement:role.rest.bindSubdivision(levels))
  result.neutral=role.sampleFace(expression(),result.layout,levels)

proc perform*(role:Performer,pose:Expression,levels=1,motion:TissueMotion=nil,
              orbits=default(array[2,Pose]),reflex=default(Reflex),tissue:TissueMap=nil,lids:LidMap=nil,
              layout:FaceLayout=nil):Mesh =
  role.sampleFace(pose,layout,levels,motion,orbits,reflex,tissue,lids)

const globeRadius* = 0.01345'f32

func cornealDepth*(r:float32):float32 =
  ## Elevation over the sclera, zero with a continuous slope at the limbus.
  let t = max(0'f32,1-r*r/(0.0063'f32*0.0063'f32))
  0.00086*t*t

let globeMesh = deform(ball(globeRadius,96,64),proc(p:Point[Local],u,v:float32):Point[Local] =
  if p.z<=0: return p
  localPoint(p.x,p.y,p.z+cornealDepth(sqrt(p.x*p.x+p.y*p.y))))

func marginY(head:Mesh,ids:array[9,int],side,x:float32):float32 =
  # Follow the moving rim in head space, independent of where the iris aims.
  var a = head.vertices[ids[0]]
  for j in 1..8:
    let b = head.vertices[ids[j]]
    if side*(b.x-x)>=0:
      let t = clamp(side*(x-a.x)/max(0.00001'f32,side*(b.x-a.x)),0'f32,1'f32)
      return a.y+(b.y-a.y)*t
    a = b
  a.y

proc seatedEye(role:Performer,head:Mesh,i:int,pose:Pose):Mesh =
  new result
  result[] = globeMesh[]
  if not role.hasLower:return
  # Interpolate signed clearances in metres. A zero third component denotes
  # a legacy binding with no lower lid, so its incoming shader remains usable.
  result.varying = newSeq[Vec3](result.vertices.len)
  let side = 2*i.float32-1
  for k,v in result.vertices:
    let q = apply(pose,v)
    let above = head.marginY(role.margin[i],side,q.x)-q.y
    let below = q.y-head.marginY(role.lower[i],side,q.x)
    result.varying[k] = vec3(above,below,1)

proc meterEyes(art:var Sculpture,site:Mount,centre:Vec3,seed:uint32,i:int) =
  # Both eyes meter from just ahead of the nose. Blinks and shifting the
  # gaze do not change the reading. U is constant over this globe.
  let at=site.worldPoint(Point[Local](centre+vec3(0,0,0.052)))
  let axis=site.worldPoint(Point[Local](centre+vec3(0,0,1)))-at
  art.pieces[^1].meter=LightMeter(position:at,forward:Direction[World](unit(axis.rawVec3)))
  let phase=variation(seed,i).draw(1)
  for uv in art.pieces[^1].mesh.uv.mitems:uv[0]=phase

func softEye(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  shadeEye(p,s,pupilResponse(p.light),softFilm)

func wetEye(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  shadeEye(p,s,pupilResponse(p.light))

func identityKey*(role:Performer):uint32 = faceKey(role.rest.vertices)

func lidPoint(head:Mesh,ids:array[9,int],t:float32):Vec3 =
  let j=min(7,int(8*t))
  let f=8*t-j.float32
  let a=head.vertices[ids[max(j-1,0)]].rawVec3
  let b=head.vertices[ids[j]].rawVec3
  let c=head.vertices[ids[j+1]].rawVec3
  let d=head.vertices[ids[min(j+2,8)]].rawVec3
  b+((c-a)+((a*2-b*5+c*4-d)+(b*3-a-c*3+d)*f)*f)*(0.5*f)

proc waterline(role:Performer,head:Mesh,i:int):Mesh =
  # A shallow meniscus rolls up at the nasal corner, fading into the
  # closing margins. All sections follow the same spline as the lashes.
  let ids=role.lower[i]
  let top=role.margin[i]
  patch(48,10,proc(t,v:float32):Point[Local] =
    let p=head.lidPoint(ids,t)
    let gap=max(0'f32,head.lidPoint(top,t)[1]-p[1])
    let inner=ease(0.19,0,t)
    # A closing tear wedge follows the local pitch of the posed margin.
    let tangent=head.lidPoint(ids,min(1'f32,t+0.018))-head.lidPoint(ids,max(0'f32,t-0.018))
    let inward=unit(vec3(-(2*i.float32-1)*tangent[1],max(1e-8'f32,abs(tangent[0])),0))
    let opening=ease(0.00005,0.0018,gap)
    let taper=0.34+0.66*ease(1,0.79,t)
    let width=(0.000038+0.000119*sin(0.12+2.85*t))*taper
    let bulge=0.00039*inner
    let rise=min(0.29*gap,width+bulge)
    let a=(2*i.float32-1)*v*Turn
    let depth=(0.000014+opening*(width*0.67+bulge*0.56))*(1-0.28*sin(a))
    Point[Local](p+inward*(rise*0.37+(0.000021+rise)*sin(a))+
      vec3(0,0,depth*cos(a)-0.000025)),wrapV=true)

let caruncle = deform(ball(1,24,16),proc(p:Point[Local],u,v:float32):Point[Local] =
  # Broader at the wet margin, with a shallow fold under the upper lip.
  let fold=ease(0.32,0,abs(p.y-0.33))
  localPoint(p.x*(1-0.36*p.y),p.y,p.z*(1-0.27*p.y-0.18*fold)))

func innerCorner(role:Performer,head:Mesh,i:int):Pose =
  # The first fitted pair straddles the lacrimal lake. Tuck a soft
  # mound behind their front edge and flatten it as the lids meet.
  let top=head.vertices[role.margin[i][0]].rawVec3
  let base=head.vertices[role.lower[i][0]].rawVec3
  let side=2*i.float32-1
  let gap=clamp(top[1]-base[1],0.00005'f32,0.006'f32)
  let p=base+(top-base)*0.23
  let span=abs(head.vertices[role.lower[i][1]].x-base[0])
  moveBy(p[0]-side*0.00096,p[1],p[2]-0.00125)*
    yaw(radians(-side*0.28))*stretch(clamp(span*0.61,0.00132,0.00218),
      0.26*gap,0.00017+0.115*gap)

proc fringe(role:Performer,head:Mesh,pose:Expression):Mesh =
  # Each tuft has one guide and a few neighbouring follicles. Seed in
  # identity space. Only the posed margins and lid angle change with time.
  var lashes:seq[Strand]
  let seed=role.identityKey
  for i in 0..1:
    let closure=pose[if i==0:closeR else:closeL]
    let side=2*i.float32-1
    template row(upper:static bool,groups:static int,ids:array[9,int]) =
      block:
        const perGroup=when upper:4 else:3
        let rowSeed=seed xor (if upper:517'u32 else:832'u32) xor (i.uint32*3907)
        for guide in scatter(groups,rowSeed):
          let u0=(guide.index.float32+guide.draw(0,0.22,0.78))/groups.float32
          let u=0.097+0.857*u0
          let full=sin(Turn*0.5*u0)
          let fan=side*(0.59*u0+guide.draw(2,-0.16,0.15))
          let curl=guide.draw(3,0.40,0.81)
          let base=guide.draw(1,0.72,1.16)*(0.47+0.51*full+0.13*u0)
          let origin=head.lidPoint(ids,u)
          for f in scatter(perGroup,rowSeed xor uint32(guide.index+1)*113'u32):
            let root=head.lidPoint(ids,u+f.draw(0,-0.012,0.012))
            let size=base*f.draw(1,0.73,1.08)*(when upper:0.0054'f32 else:0.00235'f32)
            let spread=fan+f.draw(2,-0.13,0.13)
            let radius=f.draw(4,0.72,1.09)*(when upper:0.000069'f32 else:0.000039'f32)
            let lift=f.draw(3,-0.12,0.12)
            var lash=Strand(rRoot:radius,rTip:radius*0.19,strandId:f.draw(5),exposure:1)
            for k in 0..5:
              let v=k.float32/5
              let rise=when upper:lift-0.17+curl*v-0.82*closure
                       else:lift-0.31-0.74*curl*v
              let reach=when upper:1-0.30*closure else:1'f32
              lash.points.add root+(origin-root)*(0.67*v)+vec3(spread,rise,reach)*(size*v)
            lashes.add lash
    row(true,28,role.margin[i])
    if role.hasLower:row(false,18,role.lower[i])
  buildCurveMesh(lashes,radiusFloor=0.000007)

type
  Follicle = object
    triangle: int
    weights,flow: Vec3
    size,shade,calibre,taper,lean,curl: float32
  Stubble* = ref object
    roots: seq[Follicle]
    when defined(sculptGpuDeform):binding:StrandPose
    vertexCount,triangleCount: int
    fibre: Finish

fibreType beardFibre, fibreGauge(43,112,0.53,0.30)

func beardMask(q,seam:Vec3):float32 =
  # Coordinates relative to the centre of the closed lips, in metres.
  let x = abs(q[0]-seam[0])
  let y = q[1]-seam[1]+0.7*x*x
  let cheek = ease(0.015,-0.003,y-0.032*ease(0.024,0.064,x)+0.009*(noise3(q*79)-0.5))
  let chin = ease(-0.009,-0.018,y)
  let lipArc=y+7.2*x*x+0.0022*ease(0.005,0,x)+0.0015*(noise3(q*187)-0.5)
  let upper=ease(0.021,0.015,lipArc)*ease(0.005,0.011,lipArc)*ease(0.028,0.015,x)
  let corners = ease(0.019,0.029,x)
  let jaw = max(chin,cheek*corners)
  let edge = ease(0.076,0.063,x)*ease(-0.057,-0.042,y)*ease(0.009,0.038,q[2])
  # Exclude the mouth interior and ease the moustache away from the philtrum.
  let lip = ease(0.87,1.24,(x/0.022)^2+(y/0.0105)^2)
  let patch = 0.64*noise3(q*109)+0.36*noise3(q*353)
  let underLip=ease(0.014,0.007,x)*ease(-0.008,-0.015,y)*ease(-0.032,-0.018,y)
  let hollow=ease(0.004,0.013,x)*ease(0.024,0.016,x)*ease(-0.033,-0.016,y)
  edge*lip*max(max(jaw*(1-0.62*hollow),underLip),upper*(0.46+0.54*ease(0,0.007,x)))*
    (0.28+0.72*ease(0.07,0.90,patch))

func whisker(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Mixed dark and silver shafts retain a darker root. Pigment follows the
  # individual shaft even when the jaw moves relative to the light.
  let tone=p.varying[0]
  let pale=ease(0.71,0.99,tone)
  let tip=p.varying[1]
  let ash=ease(0.04,0.18,s.dye[0])
  s.dye=s.dye*((0.63+0.98*tone)*(1-0.48*ash)+pale*ash*2.42)*(0.71+0.43*tip)
  s.roughness=0.53+0.16*tone

proc stubbleMesh*(beard:Stubble,head:Mesh):Mesh

proc bindStubble*(rest:Mesh,seam,color:Vec3,lengthMm:float32,fit:ref FaceAnatomy=nil):Stubble =
  ## Distribute follicles once by neutral triangle area. Keep the triangle
  ## and barycentric coordinates so expressions never resample the beard.
  if not (lengthMm>0 and lengthMm<=4) or rest.varying.len!=rest.vertices.len:
    raise newException(ValueError,"Expected a bound head and stubble length in (0,4] mm")
  result = Stubble(vertexCount:rest.vertices.len,triangleCount:rest.triangles.len,
    fibre:enamel(color,0,0.56,sheen=0.09).fibreFinish(whisker))
  for i,f in rest.triangles:
    let a = rest.varying[f[0]]
    let b = rest.varying[f[1]]
    let c = rest.varying[f[2]]
    if min(a[1],min(b[1],c[1]))>seam[1]+0.05:continue
    let areaMm2 = 500000*length(cross(b-a,c-a))
    let seed = uint32(i) xor 73413'u32
    let count = int(areaMm2*2.04+variation(seed,0).draw(8))
    for sample in scatter(count,seed):
      let u = sqrt(sample.draw(0))
      let v = sample.draw(1)
      let weights = vec3(1-u,u*(1-v),u*v)
      let q = a*weights[0]+b*weights[1]+c*weights[2]
      let region=beardMask(q,seam)
      if sample.draw(2)>=region:continue
      if fit!=nil:
        let section=fit.side[ord(q[0]>fit.mouth[0])].lipSection(q[0])
        if section.extent<1.07 and q[1]>section.bottom-0.001 and q[1]<section.top+0.0008:continue
      let x=q[0]-seam[0]
      let y=q[1]-seam[1]
      let side=if x<0: -1'f32 else:1'f32
      let jaw=ease(-0.018,-0.044,y)
      let cheek=ease(0.025,0.051,abs(x))
      let upper=ease(0,0.012,y)
      let sweep=noise3(q*76+vec3(9,4,1))-0.5
      let fan=side*((0.18+0.72*upper)*(1-cheek)+cheek*(0.34-0.89*jaw))
      let maturity=ease(0.04,0.68,region)*(0.60+0.4*sample.draw(8))
      let hair=beardFibre(maturity,sample.draw(7),sample.draw(6))
      result.roots.add Follicle(triangle:i,weights:weights,
        flow:vec3(fan+1.62*sweep+sample.draw(3,-0.71,0.71),-1,
          cheek*(0.83*jaw-0.35)+sample.draw(4,-0.58,0.47)),
        size:lengthMm*(0.00024+0.00109*sample.draw(5))*(0.54+0.61*maturity),
        shade:hair.strandId,calibre:hair.rRoot,taper:hair.rTip,
        lean:sample.draw(9,0.37,1.52),curl:sample.draw(10,-0.16,0.16))

  when defined(sculptGpuDeform):
    if result.roots.len>0 and rest.vertices.len<1 shl 24:
      let neutral=result.stubbleMesh(rest)
      let binding=StrandPose(neutral:neutral,triangles:rest.triangles,
        rows:newSeqOfCap[Vec4](4*result.roots.len))
      for i,r in result.roots:
        let f=rest.triangles[r.triangle]
        binding.rows.add [float32(f[0]),float32(f[1]),float32(f[2]),r.lean]
        binding.rows.add [r.weights[0],r.weights[1],r.weights[2],r.size]
        binding.rows.add [r.flow[0],r.flow[1],r.flow[2],r.curl]
        binding.rows.add [neutral.curveVertices[3*i][3],neutral.curveVertices[3*i+1][3],
                          neutral.curveVertices[3*i+2][3],r.calibre]
      result.binding=binding

proc stubbleMesh*(beard:Stubble,head:Mesh):Mesh =
  if head.vertices.len!=beard.vertexCount or head.triangles.len!=beard.triangleCount:
    raise newException(ValueError,"Stubble requires the original subdivision level")
  var fibres = newSeqOfCap[Strand](beard.roots.len)
  for root in beard.roots:
    let f = head.triangles[root.triangle]
    var point,normal:Vec3
    for k in 0..2:
      point = point+head.vertices[f[k]].rawVec3*root.weights[k]
      normal = normal+head.normals[f[k]].rawVec3*root.weights[k]
    var base,mid,tip:Vec3
    shapeStrand(point,normal,root.flow,root.lean,root.size,root.curl,root.calibre,base,mid,tip)
    fibres.add Strand(points: @[base,mid,tip],
      rRoot:root.calibre,rTip:root.taper,strandId:root.shade,exposure:1)
  result = buildCurveMesh(fibres,radiusFloor=0.000007)

func browHair(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let tip=p.varying[1]
  let shade=p.varying[0]
  s.dye=s.dye*(0.58+0.94*shade+0.42*tip+0.51*(1-p.varying[2]))
  s.roughness=0.51+0.19*shade

func directEye*(center,target:Vec3,i:int,e:var Expression):PortraitEye =
  let line = lineTo(center,target)
  let lid = if i==0:closeR else:closeL
  e[lid] += (1-e[lid])*clamp(0.025'f32-line.pitch*0.009'f32,0'f32,0.32'f32)
  (line.yaw,line.pitch,e[lid])

func eyePose*(center:Vec3,line:PortraitEye):Pose =
  moveBy(center[0],center[1],center[2])*yaw(radians(line.yaw*Turn/360))*
    pitch(radians(-line.pitch*Turn/360))

const portraitScale = DefaultHeadMetrics.globeR/globeRadius
let portraitGlobe = deform(globeMesh,proc(p:Point[Local],u,v:float32):Point[Local] =
  Point[Local](p.rawVec3*portraitScale))

func portraitWetEye(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  var sample = p
  sample.local = Point[Local](p.local.rawVec3*(1'f32/portraitScale))
  shadeEye(sample,s,pupilResponse(p.light),softFilm)

proc addPortraitGlobe*(art:var Sculpture,site:Mount,i:int,look:PortraitEye,iris:Vec3,seed=0'u32) =
  let center = if i==0:DefaultHeadMetrics.leftEye else:DefaultHeadMetrics.rightEye
  let pose = eyePose(center,look)
  var mesh = Mesh()
  mesh[] = portraitGlobe[]
  mesh.varying = newSeq[Vec3](mesh.vertices.len)
  # Approximate the almond-shaped aperture in the fixed lid frame.
  for k,p in mesh.vertices:
    let q = apply(pose,p).rawVec3-center
    let t = clamp((2*i.float32-1)*q[0]/0.015, -1'f32,1'f32)
    let aperture = (1-t*t)*(1-look.blink)
    let height = q[1]-t*0.00085
    mesh.varying[k] = vec3(0.0054*aperture-height,0.0046*aperture+height,1)
  art.put(site,"eye" & $i,mesh,enamel(iris,0,0.187,coat=0.5).coated(shader=portraitWetEye),pose)
  art.meterEyes(site,(DefaultHeadMetrics.leftEye+DefaultHeadMetrics.rightEye)*0.5,seed,i)

func responsive*(sample:Reflex,e:var Expression):Reflex =
  ## Authored closures and articulation take precedence. No jaw, tooth,
  ## phoneme, brow or breath weight is written by the automatic pass.
  result=sample
  let open=1-ease(0,0.65,max(e[closeL],e[closeR]))
  result.yawDeg*=open
  result.pitchDeg*=open
  for i,lid in [closeR,closeL]:
    let narrow=if i==0:narrowR else:narrowL
    let wide=if i==0:wideR else:wideL
    let available=open*(1-ease(0,0.45,e[wide]))*(1-ease(0.18,0.77,e[narrow]))
    result.lid[i]=sample.lid[i]*available*(1-e[lid])
    result.squeeze[i]=sample.squeeze[i]*available*(1-e[narrow])
    e[lid]+=result.lid[i]
    e[narrow]+=result.squeeze[i]
  var articulation=0'f32
  for unit in [partLips,roundLips,lowerStretch,lowerLipDown,upperLipUp,
               lipRollOut,speak,lipsApart,protrude,retract,upperStretch]:
    articulation=max(articulation,e[unit])
  let quiet=(1-ease(0,0.05,articulation))*(1-ease(0.065,0.31,e[seal]))*
    (1-ease(0.03,0.28,e[corners]))
  result.press*=quiet
  for p in result.pull.mitems:p*=quiet

func globeCentre*(role:Performer,i:range[0..1]):Vec3 =
  ## Seat the globe behind the two resting rims. Keep sightlines and
  ## rotations centred on the same point for every expression.
  result=role.eyes[i]+vec3((2*i.float32-1)*0.00068,-0.00044,0.00156)
  if role.anatomy!=nil:
    let side=role.anatomy.side[i]
    var depth=0'f32
    for rim in [side.upper[3],side.lower[3]]:
      let r2=(rim[0]-result[0])^2+(rim[1]-result[1])^2
      # Allow room for the lid thickness and the projecting corneal cap.
      depth+=0.5*(rim[2]-sqrt(max(0'f32,globeRadius^2-r2))-0.0017)
    result[2]+=clamp(depth-result[2],-0.00045'f32,0.00068'f32)

proc addPerformance*(art:var Sculpture,site:Mount,role:Performer,pose:Expression,
                     target:Vec3,skin:Finish,levels=1,iris=vec3(0.119,0.098,0.067),
                     eyeShader:typeof(default(Finish).shader)=nil,stubble:Stubble=nil,
                     optics=projectedIris,bindMesh:Mesh=nil,motion:TissueMotion=nil,
                     eyeFinish=clearFilm,brow=defaultBrow,rhythm=faceRhythm(),tissue:TissueMap=nil,lids:LidMap=nil,
                     layout:FaceLayout=nil) =
  pose.validate()
  var e = pose
  var reflex:Reflex
  if not art.stillFaces:reflex=rhythm.reflexAt(art.tick,role.identityKey).responsive(e)
  let fixation=reflex.aimOffset((role.eyes[0]+role.eyes[1])*0.5,target)
  var orbits:array[2,Pose]
  for i in 0..1:
    let center = role.globeCentre(i)
    let line = directEye(center,fixation,i,e)
    if optics==layeredCornea:
      art.addEyeUnit(site,"eye" & $i,center,globeRadius,line.yaw,line.pitch,line.blink,
        irisFinish=eyeIris(albedo=iris),socket=false)
    orbits[i] = eyePose(center,line)
  var head = role.perform(e,levels,motion,orbits,reflex,tissue,lids,layout)
  if bindMesh!=nil:
    if bindMesh.vertices.len!=head.vertices.len:
      raise newException(ValueError,"Expected a matching neutral mesh")
    # Keep the neutral triangle indices for follicles and edge strain.
    # Subdivision otherwise switches diagonals or omits tiny posed faces.
    head.triangles = bindMesh.triangles
    bindMesh.bindMetrics(head)
  if motion!=nil:
    if bindMesh==nil:raise newException(ValueError,"Tissue solve requires a neutral mesh")
    head.strain = attachStrain(bindMesh,head,2.8'f32).mesh.varying
  let finish:typeof(default(Finish).shader) = if eyeShader!=nil:eyeShader elif eyeFinish==softFilm:softEye else:wetEye
  var globe = enamel(iris,0,0.187,coat=0.5).coated(shader=finish)
  when defined(animWithGl):
    if eyeShader==nil:
      if eyeFinish==softFilm:
        globe=globe.withHitProgram(softEye,"const int h_finish=1;\n" & projectedEyeBody)
      else:
        globe=globe.withHitProgram(wetEye,"const int h_finish=0;\n" & projectedEyeBody)
  if optics==projectedIris:
    for i in 0..1:
      art.put(site,"eye" & $i,role.seatedEye(head,i,orbits[i]),globe,orbits[i])
      if eyeShader==nil:art.meterEyes(site,(role.eyes[0]+role.eyes[1])*0.5,role.identityKey,i)
  if bindMesh!=nil:
    let offset = (DefaultHeadMetrics.leftEye+DefaultHeadMetrics.rightEye-role.eyes[0]-role.eyes[1])*0.5
    let fuzz = groomVellusHair(head,role.eyes[0]+offset,role.eyes[1]+offset,bindMesh=bindMesh,bindOffset=offset)
    if fuzz.curveSegments.len>0:
      art.put(site,"vellus",fuzz,vellusHair(albedo=skin.base*0.55,sheen=0.46,sss=0.18))
  art.put(site,"face",head,skin)
  art.pieces[^1].anatomy=role.anatomy
  if stubble!=nil:
    when defined(sculptGpuDeform):
      if captureStrands and stubble.binding!=nil and bindMesh!=nil and
          head.vertices.len==stubble.vertexCount and head.triangles==stubble.binding.triangles:
        art.put(site,"stubble",stubble.binding.neutral,stubble.fibre)
        art.pieces[^1].support=head
        art.pieces[^1].strands=stubble.binding
      else:art.put(site,"stubble",stubble.stubbleMesh(head),stubble.fibre)
    else:art.put(site,"stubble",stubble.stubbleMesh(head),stubble.fibre)
  art.put(site,"lashes",role.fringe(head,e),enamel(vec3(0.024,0.014,0.012),0,0.54))
  if role.hasLower:
    let rim = vec3(0.268,0.102,0.077)
    let water = if eyeFinish==softFilm:enamel(rim,0,0.32,coat=0.23,coatRoughness=0.165)
                else:enamel(rim,0,0.22,coat=0.68,coatRoughness=0.092)
    for i in 0..1:
      art.put(site,"tear" & $i,role.waterline(head,i),water)
      art.put(site,"corner" & $i,caruncle,
        enamel(vec3(0.175,0.066,0.049),0,0.43,coat=0.095,coatRoughness=0.24),
        role.innerCorner(head,i))
  let brows = groomEyebrows(proc(p:Vec3):float32 = p[2]-0.08,
    role.eyes[0],role.eyes[1],0,530,seed=role.identityKey,targetMesh=addr head,
    innerBySide=[e[innerR]-e[downR],e[innerL]-e[downL]],
    heightMm=brow.heightMm,archMm=brow.archMm,spreadMm=brow.spreadMm,
    liftBySide=[e[browR],e[browL]],tailBySide=[e[outerR],e[outerL]])
  for p in brows.curveVertices.mitems:p[3]*=brow.thickness
  art.put(site,"brows",brows,enamel(brow.tint,0,0.58,sheen=0.08).fibreFinish(browHair))

proc cheekColour*(role:Performer,map:PigmentMap):Vec3 =
  ## Mean painted colour of both cheeks, to divide a map's own complexion out.
  ## Read on the subdivided face. The control cage has other map coordinates.
  if role.anatomy==nil:raise newException(ValueError,"Expected a fitted face")
  let mesh=role.perform(expression(),1)
  var count=0'f32
  for i,v in mesh.vertices:
    for side in role.anatomy.side:
      if length(v.rawVec3-side.cheek)<0.008'f32:
        result=result+map.sampleSkin(mesh.uv[i][0],mesh.uv[i][1])
        count+=1
  if count==0:raise newException(ValueError,"No skin near the cheeks")
  result=result*(1/count)
