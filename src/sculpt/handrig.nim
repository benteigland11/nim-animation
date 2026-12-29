## Articulated hand, optical finishes and bone-mounted nails shared by shot authors.
import std/[math,strutils]
import ./anatomy, ./surface, ./handcage
from ./effects import noise3
export anatomy

rig pub HumanHand:
  bone forearm:
    offset = vec3(0'f32, -0.095'f32, 0'f32)
    length = 0.078'f32
    radius = (0.029'f32, 0.025'f32)
    flex = -30.0..30.0
    spread = -20.0..20.0
    blend = 0.015'f32
    zone = 0.15'f32
  bone wrist, parent = forearm:
    length = 0.025'f32
    radius = (0.025'f32, 0.026'f32)
    flex = -65.0..65.0
    spread = -25.0..30.0
    blend = 0.016'f32
    zone = 0.25'f32

  # Thumb (radial -X, pronated +68 deg around Y so palmar flexion opposes across +X/+Z palm!)
  bone thumbMeta, parent = wrist:
    offset = vec3(-0.024'f32, 0.010'f32, 0.010'f32)
    rest = (16'f32, 34'f32, 68'f32)
    length = 0.042'f32
    radius = (0.0155'f32, 0.0118'f32)
    flex = -15.0..55.0
    spread = -30.0..35.0
    twist = -25.0..35.0
    blend = 0.015'f32
    zone = 0.45'f32
  bone thumbProx, parent = thumbMeta:
    rest = (8'f32, -6'f32, 0'f32)
    length = 0.032'f32
    radius = (0.0108'f32, 0.0090'f32)
    flex = -10.0..65.0
    blend = 0.007'f32
    zone = 0.68'f32
  bone thumbDist, parent = thumbProx:
    rest = (4'f32, 0'f32, 0'f32)
    length = 0.026'f32
    radius = (0.0088'f32, 0.0068'f32)
    flex = -15.0..80.0
    blend = 0.005'f32
    zone = 0.96'f32

  # Index finger
  bone indexMeta, parent = wrist:
    offset = vec3(-0.025'f32, 0.014'f32, 0.001'f32)
    rest = (2'f32, 7'f32, 0'f32)
    length = 0.060'f32
    radius = (0.0138'f32, 0.0115'f32)
    flex = -5.0..12.0
    spread = -8.0..14.0
    blend = 0.015'f32
    zone = 0.35'f32
  bone indexProx, parent = indexMeta:
    rest = (4'f32, 3'f32, 0'f32)
    length = 0.043'f32
    radius = (0.0096'f32, 0.0079'f32)
    flex = -12.0..88.0
    spread = -12.0..16.0
    blend = 0.008'f32
    zone = 0.55'f32
  bone indexMid, parent = indexProx:
    rest = (5'f32, 0'f32, 0'f32)
    length = 0.027'f32
    radius = (0.0077'f32, 0.0066'f32)
    flex = 0.0..105.0
    blend = 0.0048'f32
    zone = 0.74'f32
  bone indexDist, parent = indexMid:
    rest = (4'f32, 0'f32, 0'f32)
    length = 0.021'f32
    radius = (0.0065'f32, 0.0052'f32)
    flex = -5.0..75.0
    blend = 0.004'f32
    zone = 0.96'f32

  # Middle finger
  bone middleMeta, parent = wrist:
    offset = vec3(-0.007'f32, 0.016'f32, 0.000'f32)
    rest = (1'f32, 1'f32, 0'f32)
    length = 0.064'f32
    radius = (0.0142'f32, 0.0118'f32)
    flex = -4.0..10.0
    blend = 0.016'f32
    zone = 0.35'f32
  bone middleProx, parent = middleMeta:
    rest = (4'f32, 0'f32, 0'f32)
    length = 0.047'f32
    radius = (0.0100'f32, 0.0082'f32)
    flex = -12.0..90.0
    spread = -10.0..10.0
    blend = 0.008'f32
    zone = 0.55'f32
  bone middleMid, parent = middleProx:
    rest = (6'f32, 0'f32, 0'f32)
    length = 0.030'f32
    radius = (0.0079'f32, 0.0067'f32)
    flex = 0.0..105.0
    blend = 0.0048'f32
    zone = 0.74'f32
  bone middleDist, parent = middleMid:
    rest = (4'f32, 0'f32, 0'f32)
    length = 0.022'f32
    radius = (0.0066'f32, 0.0053'f32)
    flex = -5.0..75.0
    blend = 0.004'f32
    zone = 0.96'f32

  # Ring finger
  bone ringMeta, parent = wrist:
    offset = vec3(0.012'f32, 0.014'f32, 0.001'f32)
    rest = (2'f32, -5'f32, 0'f32)
    length = 0.060'f32
    radius = (0.0135'f32, 0.0112'f32)
    flex = -5.0..14.0
    blend = 0.015'f32
    zone = 0.35'f32
  bone ringProx, parent = ringMeta:
    rest = (6'f32, -3'f32, 0'f32)
    length = 0.043'f32
    radius = (0.0092'f32, 0.0075'f32)
    flex = -12.0..90.0
    spread = -12.0..12.0
    blend = 0.008'f32
    zone = 0.55'f32
  bone ringMid, parent = ringProx:
    rest = (7'f32, 0'f32, 0'f32)
    length = 0.027'f32
    radius = (0.0074'f32, 0.0062'f32)
    flex = 0.0..105.0
    blend = 0.0048'f32
    zone = 0.74'f32
  bone ringDist, parent = ringMid:
    rest = (5'f32, 0'f32, 0'f32)
    length = 0.020'f32
    radius = (0.0061'f32, 0.0049'f32)
    flex = -5.0..75.0
    blend = 0.004'f32
    zone = 0.96'f32

  # Pinky finger
  bone pinkyMeta, parent = wrist:
    offset = vec3(0.028'f32, 0.010'f32, 0.003'f32)
    rest = (4'f32, -10'f32, 0'f32)
    length = 0.052'f32
    radius = (0.0122'f32, 0.0100'f32)
    flex = -5.0..18.0
    blend = 0.014'f32
    zone = 0.38'f32
  bone pinkyProx, parent = pinkyMeta:
    rest = (8'f32, -6'f32, 0'f32)
    length = 0.034'f32
    radius = (0.0081'f32, 0.0066'f32)
    flex = -12.0..90.0
    spread = -16.0..12.0
    blend = 0.0075'f32
    zone = 0.58'f32
  bone pinkyMid, parent = pinkyProx:
    rest = (9'f32, 0'f32, 0'f32)
    length = 0.021'f32
    radius = (0.0065'f32, 0.0055'f32)
    flex = 0.0..105.0
    blend = 0.0045'f32
    zone = 0.76'f32
  bone pinkyDist, parent = pinkyMid:
    rest = (6'f32, 0'f32, 0'f32)
    length = 0.017'f32
    radius = (0.0054'f32, 0.0044'f32)
    flex = -5.0..75.0
    blend = 0.0038'f32
    zone = 0.96'f32

# Multi-layer human skin: realistic dermal RGB mean free path (4.8mm R, 1.35mm G,
# 0.60mm B), epidermal pores & joint creases, knuckle tension blanching (`varying[0]`),
# fingertip hemoglobin flush (`varying[1]`), sebum clearcoat, and soft grazing sheen.
material pub humanSkin:
  base:
    albedo = vec3(0.62, 0.39, 0.29)
    roughness = 0.40
    metal = 0.0
    coat = 0.16
    coatRoughness = 0.22
    sheen = 0.42
    sss = 0.90
    sssRadius = vec3(0.0052'f32, 0.0014'f32, 0.00062'f32)
  field:
    let mottle = fbm3(local * 42'f32, 4, seed = 19'u32)
    let pores = valueNoise3(local * 290'f32, seed = 53'u32)
    let microLines = ridged3(local * 125'f32 + vec3(0, local[0] * 18'f32, 0), 3, seed = 79'u32)
    let creaseWave = sin(local[1] * 240'f32 + 2.5'f32 * fbm3(local * 48'f32, 2, seed = 91'u32))
    let jointCrease = smoothstep(0.35'f32, 0.95'f32, creaseWave) * (0.28'f32 + 0.72'f32 * varying[0])
  surface:
    let tone = vec3(1.0'f32 + 0.06'f32 * mottle,
                    1.0'f32 + 0.04'f32 * mottle - 0.03'f32 * microLines,
                    1.0'f32 + 0.02'f32 * mottle - 0.04'f32 * microLines)
    albedo = [albedo[0] * tone[0], albedo[1] * tone[1], albedo[2] * tone[2]]
    roughness = clamp(roughness + 0.08'f32 * pores - 0.06'f32 * varying[2], 0.22'f32, 0.68'f32)
  relief(eps = 0.00045'f32):
    0.00018'f32 * pores + 0.00024'f32 * microLines - 0.00050'f32 * jointCrease
  layer "fingertipFlush", mode = flush, mask = smoothstep(0.45'f32, 0.98'f32, varying[1]):
    albedo = vec3(0.76, 0.34, 0.26)
    strength = 0.52
  layer "knuckleBlanch", mode = blanch, mask = varying[0]:
    strength = 0.42

# Glossy warm keratin fingernail plate.
material pub fingernail:
  base:
    albedo = vec3(0.52, 0.31, 0.228)
    roughness = 0.24
    metal = 0.0
    coat = 0.48
    coatRoughness = 0.09
    sss = 0.35
    sssRadius = vec3(0.0028'f32, 0.0012'f32, 0.0007'f32)
  field:
    let lunula = 1'f32 - smoothstep(0.10'f32, 0.26'f32, uv[1])
    let freeEdge = smoothstep(0.78'f32, 0.94'f32, uv[1])
  surface:
    albedo = lerp(albedo, vec3(0.605, 0.492, 0.37), max(lunula * 0.45'f32, freeEdge * 0.65'f32))

proc nailMesh(width, length: float32): Mesh =
  ## Solid sculpted fingernail capsule flattened onto the dorsal phalanx.
  ball(0.5'f32, 20, 14).deform(proc(p: Point[Local], u, v: float32): Point[Local] =
    let x = p.x * width
    let y = (p.y + 0.5'f32) * length
    let arch = 0.32'f32 * (p.x * p.x) * width
    let z = p.z * (width * 0.32'f32) + arch
    localPoint(x, y, z))

proc handPads*(skel: SkeletonPose): seq[FleshPad] =
  let wPose = skel.bonePose("wrist")
  @[
    pad(vec3(0.001'f32, 0.044'f32, 0.002'f32), vec3(0.040'f32, 0.035'f32, 0.0145'f32),
        blend = 0.015'f32, zone = 0.55'f32, pose = wPose),
    pad(vec3(-0.025'f32, 0.026'f32, 0.013'f32), vec3(0.021'f32, 0.024'f32, 0.016'f32),
        blend = 0.014'f32, zone = 0.68'f32, pose = wPose),
    pad(vec3(0.027'f32, 0.030'f32, 0.010'f32), vec3(0.016'f32, 0.027'f32, 0.014'f32),
        blend = 0.013'f32, zone = 0.62'f32, pose = wPose),
    pad(vec3(0.002'f32, 0.070'f32, 0.007'f32), vec3(0.038'f32, 0.013'f32, 0.0115'f32),
        blend = 0.011'f32, zone = 0.70'f32, pose = wPose),
  ]

proc addNails*(art: var Sculpture, handRoot: Mount, skel: SkeletonPose) =
  let nail = fingernail()
  # Mount solid curved keratin fingernails directly onto each distal phalanx.
  for spec in [("thumbDist", 0.0110'f32, 0.0140'f32, -0.0058'f32),
               ("indexDist", 0.0085'f32, 0.0122'f32, -0.00485'f32),
               ("middleDist", 0.0089'f32, 0.0128'f32, -0.0050'f32),
               ("ringDist", 0.0081'f32, 0.0118'f32, -0.0046'f32),
               ("pinkyDist", 0.0070'f32, 0.0098'f32, -0.0042'f32)]:
    let m = boneMount(handRoot, skel, spec[0])
    art.put(m, "nail", nailMesh(spec[1], spec[2]), nail,
                   moveBy(0, 0.0045'f32, spec[3]-0.00088'f32) * pitch(degrees(1).toRadians))

type
  HandModel* = object
    skeleton*: SkeletonPose
    flesh*: Mesh
    integratedNails*: bool

proc handModel*(pose:HumanHandPose,cells=88):HandModel =
  ## Cache by pose and reuse through rigid movements. Local palm faces +Z.
  result.skeleton = solve(pose)
  result.flesh = buildAnatomyMesh(result.skeleton,handPads(result.skeleton),cells,0.006)

proc castHand*(pose:HumanHandPose,levels=2):HandModel =
  ## +Y follows the fingers, +Z faces the palm. Reflect X for the right
  ## hand. Use a low subdivision level for previews or distant characters.
  if levels notin 0..3:raise newException(ValueError,"Use zero to three hand subdivisions")
  result.skeleton = solve(pose)
  result.flesh = posedHand(result.skeleton,levels)
  result.integratedNails = true

func castResponse(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = vec3(p.u,p.v,p.varying[1])
  let freckle = noise3(q*263)
  let a = noise3(q*54)
  let b = noise3(q*538)
  let back = ease(0.012,-0.007,q[2])
  let knuckle = p.varying[0]
  let fold = 2760*q[1]+18*a+2.5*cos(q[0]*397)+1.62*b
  let folds = pow(0.5+0.5*sin(fold),6)*knuckle*knuckle
  let pigment = ease(0.52,0.89,freckle)
  let ink = ease(0.47,0.84,noise3(q*67)+0.18*b)*ease(0.028,-0.038,q[1])
  let line = 0.5+0.5*cos(240*q[0]-21*q[1]+2.4*a+0.75*sin(85*q[1]))
  let veins = line^5*back*ease(0.09,0.04,q[1])
  let dye = s.dye+vec3(0.029,-0.023,-0.016)*knuckle+
            vec3(-0.126*s.dye[0],0.028*s.dye[1],0.066*s.dye[2])*veins
  let nail = ease(0.34,0.71,p.varying[2])
  let skin = dye*(0.819+0.174*a+0.139*b-0.124*pigment-0.306*folds)*(1-0.212*ink)
  s.dye = skin*(1-nail)+vec3(0.39,0.204,0.171)*nail
  s.roughness = 0.57-0.29*nail
  s.normal = Normal[World](p.normal.rawVec3+vec3(freckle-0.5,b-0.5+folds,a-0.5)*(0.242-0.224*nail))

func castSkin*(albedo=vec3(0.309,0.149,0.108)):Finish =
  ## Rest-space colour and creases, with an integrated keratin mask.
  enamel(albedo,0,0.54,sss=0.32,sssRadius=vec3(0.0027,0.00095,0.0005)).coated(shader=castResponse)

proc addHand*(art:var Sculpture,where:Mount,model:HandModel,finish:Finish) =
  assembly art,where:
    part "flesh",model.flesh,finish
  if not model.integratedNails:art.addNails(where,model.skeleton)

proc addHand*(art:var Sculpture,where:Mount,model:HandModel) =
  art.addHand(where,model,if model.integratedNails:castSkin() else:humanSkin())

func gripSocket*():Pose =
  ## Origin at the handle centre. In socket coordinates the handle runs along X.
  roll(degrees(12).toRadians)*moveBy(0,-0.060,-0.027)

proc powerGrip*(radius=0.016'f32,cells=100,squeeze=0'f32,
                closure=1'f32,gap=0'f32):HandModel =
  ## Gap is the remaining palm travel normal to a parallel handle, in metres.
  ## Pressure rolls the fingertips onto the handle. The contact projection
  ## only flattens soft tissue. The bones must remain clear on their own.
  if not (squeeze>=0 and squeeze<=1):
    raise newException(ValueError, "Grip pressure must be in [0,1]")
  if not (radius>=0.014'f32 and radius<=0.018'f32):
    raise newException(ValueError,"Power grip expects a 14..18 mm handle radius")
  if closure notin 0'f32..1'f32 or not (gap>=0 and isFinite(gap)):
    raise newException(ValueError,"Invalid grip closure or approach gap")
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(34,-7,35)
  p.thumbProx = joint(4)
  p.thumbDist = joint(32+7*squeeze)
  p.indexProx = joint(44,-11,-9)
  p.indexMid = joint(61+squeeze)
  p.indexDist = joint(33+4*squeeze)
  p.middleProx = joint(60,2,-11)
  p.middleMid = joint(53)
  p.middleDist = joint(51+3*squeeze)
  p.ringProx = joint(57,9,-6)
  p.ringMid = joint(40)
  p.ringDist = joint(52+4*squeeze)
  p.pinkyProx = joint(32+2*squeeze,11+squeeze,-10)
  p.pinkyMid = joint(40+2*squeeze)
  p.pinkyDist = joint(22+10*squeeze)
  # Larger handles need a wider joint arc before projecting soft pads.
  # The short fifth digit runs out of reach first at maximum pressure.
  let wide = max(0'f32,(radius-0.016'f32)/0.002'f32)
  p.pinkyProx.flex -= 3*wide
  p.pinkyMid.flex -= 3*wide
  p.pinkyDist.flex -= 2*wide
  p.indexMid.flex -= 2*wide
  p.ringMid.flex -= 2*wide
  if closure<1:
    var open=defaultHumanHandPose()
    open.thumbMeta=joint(52,6,18)
    open.indexProx=joint(2,-6)
    open.pinkyProx=joint(5,9)
    open.ringProx=joint(4,4)
    for name,closed,free in fieldPairs(p,open):
      let u=if name.startsWith("thumb"):ease(0,0.90,closure) else:closure
      closed=joint(free.flex+(closed.flex-free.flex)*u,
                   free.spread+(closed.spread-free.spread)*u,
                   free.twist+(closed.twist-free.twist)*u)
  result = castHand(p,if cells>=80:2 else:1)
  if gap>=0.17:return
  let original = result.flesh
  let mount = moveBy(0,0,-gap)*gripSocket()
  let back = inverse(mount).value
  result.flesh = original.deform(proc(pt:Point[Local],u,v:float32):Point[Local] =
    let q = apply(mount,pt)
    let dist = sqrt(q.y*q.y+q.z*q.z)
    let r = max(radius,dist)
    if dist < 1e-7 or dist >= r: return pt
    apply(back,localPoint(q.x,q.y*r/dist,q.z*r/dist)))

func handOnHandle*(tool:Pose,centre:float32,twist:Radians,rightHand=true):Pose =
  ## Mount the right hand on a +Z shaft at centre metres from its tip.
  ## HumanHand uses -X radial and +Z palmar. Reflect across the socket
  ## depth axis to change chirality without reversing thumb and tool tip.
  ## Twist rotates the wrist around the tool without disturbing contact.
  let side = if rightHand: -1'f32 else: 1'f32
  tool*moveBy(0,0,centre)*roll(twist)*yaw(radians(-Turn/4))*stretch(1,1,side)*gripSocket()

func wornResponse(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  ## The keratin mask and coordinates are baked into the HM08 bind pose.
  ## Free edges follow each digit's resting axis, even as the tip turns.
  castResponse(p,s)
  let q=vec3(p.u,p.v,p.varying[1])
  let grain=noise3(q*1184)
  let spot=noise3(q*326)
  let cloud=noise3(q*81)
  let crease=p.varying[0]
  let red=ease(0.084,0.123,q[1])+ease(-0.038,-0.061,q[0])
  let fleck=ease(0.81,0.94,spot+0.17*grain)*ease(0.42,0.72,cloud)
  let fold=pow(0.5+0.5*cos(3380*q[1]+3.54*cos(391*q[0])+3*cloud+spot),8)*crease
  let exposed=ease(0.018,-0.004,q[2])
  let skin=s.dye*(1-0.44*fleck-0.27*fold+0.23*(grain-0.5))+
           vec3(0.049,-0.017,-0.008)*(0.56*red+0.23*crease+0.21*cloud)
  let mask=p.varying[2]
  let nail=ease(0.22,0.67,mask)
  let cuticle=ease(0.05,0.25,mask)*(1-ease(0.26,0.63,mask))
  let tip=if q[0] < -0.047:q[1]+0.43*q[2]-0.091
          elif q[0] < -0.011:q[1]-0.136
          elif q[0]<0.021:q[1]-0.146
          elif q[0]<0.045:q[1]-0.135
          else:q[1]-0.103
  let rim=ease(-0.0006,0.0008,tip+0.0003*grain)
  let bed=lerp(vec3(0.371,0.148,0.111),vec3(0.51,0.347,0.236),rim)
  s.dye=lerp(skin,bed*(0.91+0.14*cloud+0.05*grain),nail)*(1-0.26*cuticle)
  s.roughness=0.51+0.05*exposed-0.26*nail+0.066*(grain-0.5)
  s.coat=0.065+0.24*nail
  s.coatRoughness=0.29-0.093*nail
  s.normal=Normal[World](normalize(s.normal.rawVec3+
    vec3(grain-0.5,fold-0.19+cuticle,spot-0.5)*(0.145-0.121*nail)).value)

func wornSkin*(albedo=vec3(0.283,0.13,0.074)):Finish =
  ## Sun-weathered variant for close work with castHand and its grips.
  enamel(albedo,0,0.5,sss=0.24,sssRadius=vec3(0.0025,0.00081,0.00043)).coated(shader=wornResponse)
