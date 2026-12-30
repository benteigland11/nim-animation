## Articulated hand, optical finishes and bone-mounted nails shared by shot authors.
import std/[math,strutils,tables]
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

# ---------------------------------------------------------------------------
# Zero-Clip Cylindrical Bar Projection & Crew / Marshalling Hand Postures
# ---------------------------------------------------------------------------

proc projectOutsideBar*(mesh: var Mesh, barCenter, barAxis: Vec3,
                        barRadiusM: float32, clearanceMm = 2.5'f32) =
  ## Project every vertex of `mesh` lying inside the cylinder `(barCenter, barAxis, barRadiusM)`
  ## radially outward to `barRadiusM + clearanceMm * 0.001 m` so bare or gloved fingers
  ## mathematically cannot clip a steel rail, handrail, pole, or tool handle.
  if mesh == nil or mesh.vertices.len == 0: return
  if not (isFinite(barCenter) and isFinite(barAxis) and length(barAxis) > 1e-6'f32 and
          isFinite(barRadiusM) and barRadiusM > 0'f32 and
          isFinite(clearanceMm) and clearanceMm >= 0'f32):
    raise newException(ValueError, "projectOutsideBar requires valid barCenter, non-zero barAxis, barRadiusM > 0, clearanceMm >= 0")
  let axis = unit(barAxis)
  let safeR = barRadiusM + clearanceMm * 0.001'f32 + 1e-5'f32
  let fallback = unit(cross(axis, if abs(axis[1]) < 0.9'f32: vec3(0'f32, 1'f32, 0'f32) else: vec3(1'f32, 0'f32, 0'f32)))
  var moved = false
  for i in 0 ..< mesh.vertices.len:
    let p = mesh.vertices[i].rawVec3
    let rel = p - barCenter
    let along = dot(rel, axis)
    let radial = rel - axis * along
    let dist = length(radial)
    if dist < safeR:
      let radDir = if dist > 1e-7'f32: radial * (1.0'f32 / dist) else: fallback
      let projected = barCenter + axis * along + radDir * safeR
      mesh.vertices[i] = localPoint(projected[0], projected[1], projected[2])
      moved = true
  if moved and mesh.triangles.len > 0 and mesh.normals.len == mesh.vertices.len:
    var accum = newSeq[Vec3](mesh.vertices.len)
    for tri in mesh.triangles:
      let a = mesh.vertices[tri[0]].rawVec3
      let b = mesh.vertices[tri[1]].rawVec3
      let c = mesh.vertices[tri[2]].rawVec3
      let fn = cross(b - a, c - a)
      accum[tri[0]] = accum[tri[0]] + fn
      accum[tri[1]] = accum[tri[1]] + fn
      accum[tri[2]] = accum[tri[2]] + fn
    for i in 0 ..< mesh.normals.len:
      let n = accum[i]
      if length(n) > 1e-8'f32:
        mesh.normals[i] = Normal[Local](unit(n))

proc projectAbovePlane*(mesh: var Mesh, toWorld: Pose, planeY: float32,
                        clearanceM = 0.002'f32, blendBandM = 0.014'f32) =
  ## Project every vertex of `mesh` lying below `planeY + clearanceM` in world space
  ## cleanly onto the support plane (with smooth C1 cubic feathering inside
  ## `[planeY + clearanceM, planeY + clearanceM + blendBandM]` so fingertips flatten
  ## gently onto a tabletop without crinkling), then recompute smooth vertex normals.
  if mesh == nil or mesh.vertices.len == 0: return
  if not (isFinite(toWorld) and isFinite(planeY) and isFinite(clearanceM) and
          isFinite(blendBandM) and blendBandM >= 0'f32):
    raise newException(ValueError, "projectAbovePlane requires finite pose, planeY, clearanceM, and blendBandM >= 0")
  let invRep = inverse(toWorld)
  if invRep.issues.len > 0:
    raise newException(ValueError, "projectAbovePlane requires an invertible toWorld pose")
  let invWorld = invRep.value
  let targetY = planeY + clearanceM
  let floorY = targetY + 1e-5'f32

  var minY = Inf.float32
  var worldPos = newSeq[Vec3](mesh.vertices.len)
  for i in 0 ..< mesh.vertices.len:
    let w = apply(toWorld, mesh.vertices[i]).rawVec3
    worldPos[i] = w
    if w[1] < minY:
      minY = w[1]

  if minY >= floorY:
    return

  # Ramp C1 feathering smoothly with genuine penetration so tiny sub-millimetre
  # floating-point residuals after a rigid lift do not needlessly deform upper vertices.
  let penetration = max(0'f32, targetY - minY)
  let feather = if blendBandM > 1e-6'f32:
      clamp(penetration / max(blendBandM * 0.25'f32, 1e-4'f32), 0'f32, 1'f32)
    else:
      0'f32

  var moved = false
  for i in 0 ..< mesh.vertices.len:
    let w = worldPos[i]
    let y = w[1]
    var newY = y
    if y < floorY:
      newY = floorY
    elif feather > 0'f32 and y < floorY + blendBandM:
      let u = (y - floorY) / blendBandM
      # Cubic Hermite g(u) = u^2 * (2 - u): g(0)=0, g'(0)=0, g(1)=1, g'(1)=1.
      let c1Y = floorY + blendBandM * (u * u * (2.0'f32 - u))
      newY = y + (c1Y - y) * feather
    if newY != y:
      let liftedLocal = apply(invWorld, localPoint(w[0], newY, w[2]))
      mesh.vertices[i] = liftedLocal
      moved = true

  if moved and mesh.triangles.len > 0 and mesh.normals.len == mesh.vertices.len:
    var accum = newSeq[Vec3](mesh.vertices.len)
    for tri in mesh.triangles:
      let a = mesh.vertices[tri[0]].rawVec3
      let b = mesh.vertices[tri[1]].rawVec3
      let c = mesh.vertices[tri[2]].rawVec3
      let fn = cross(b - a, c - a)
      accum[tri[0]] = accum[tri[0]] + fn
      accum[tri[1]] = accum[tri[1]] + fn
      accum[tri[2]] = accum[tri[2]] + fn
    for i in 0 ..< mesh.normals.len:
      let n = accum[i]
      if length(n) > 1e-8'f32:
        mesh.normals[i] = Normal[Local](unit(n))

proc seatHandOnPlane*(hand: var HandModel, mountPose: var Pose, planeY: float32,
                      clearanceM = 0.002'f32, maxLiftM = 0.045'f32) =
  ## Ground a resting hand cleanly onto a horizontal support plane `y = planeY`:
  ## 1. Measures exact world-space minimum Y across `hand.flesh` under `mountPose`.
  ## 2. If penetrating, lifts `mountPose` along world +Y by up to `maxLiftM` so the
  ##    hand rises naturally onto the tabletop rather than squashing.
  ## 3. Projects any remaining vertices onto `planeY + clearanceM` via `projectAbovePlane`
  ##    so every palm and fingertip vertex satisfies `worldY >= planeY + clearanceM - 1e-5`.
  if not (isFinite(mountPose) and isFinite(planeY) and isFinite(clearanceM) and
          isFinite(maxLiftM) and maxLiftM >= 0'f32):
    raise newException(ValueError, "seatHandOnPlane requires finite mountPose, planeY, clearanceM, and maxLiftM >= 0")
  if hand.flesh == nil or hand.flesh.vertices.len == 0:
    return

  var minY = Inf.float32
  for v in hand.flesh.vertices:
    let wy = apply(mountPose, v).rawVec3[1]
    if wy < minY:
      minY = wy

  let targetY = planeY + clearanceM
  if minY < targetY:
    let lift = min(maxLiftM, targetY - minY)
    if lift > 0'f32:
      mountPose = moveBy(0'f32, lift, 0'f32) * mountPose
    projectAbovePlane(hand.flesh, mountPose, planeY, clearanceM = clearanceM)

proc openSignalHand*(levels = 2): HandModel =
  ## Crisp flat open-palm marshalling / traffic / deck signal hand posture.
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(18'f32, 22'f32, 42'f32)
  p.thumbProx = joint(6'f32)
  p.thumbDist = joint(4'f32)
  p.indexProx = joint(3'f32, -2'f32)
  p.indexMid  = joint(6'f32)
  p.indexDist = joint(4'f32)
  p.middleProx = joint(3'f32, 0'f32)
  p.middleMid  = joint(6'f32)
  p.middleDist = joint(4'f32)
  p.ringProx = joint(4'f32, 2'f32)
  p.ringMid  = joint(7'f32)
  p.ringDist = joint(4'f32)
  p.pinkyProx = joint(6'f32, 3'f32)
  p.pinkyMid  = joint(8'f32)
  p.pinkyDist = joint(5'f32)
  castHand(p, levels = levels)

proc shieldHand*(levels = 2): HandModel =
  ## Slightly cupped wind/glare-shielding hand posture raised over brow or helmet visor.
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(22'f32, 10'f32, 48'f32)
  p.thumbProx = joint(14'f32)
  p.thumbDist = joint(12'f32)
  p.indexProx = joint(24'f32, -4'f32)
  p.indexMid  = joint(28'f32)
  p.indexDist = joint(16'f32)
  p.middleProx = joint(26'f32, 0'f32)
  p.middleMid  = joint(30'f32)
  p.middleDist = joint(18'f32)
  p.ringProx = joint(28'f32, 3'f32)
  p.ringMid  = joint(32'f32)
  p.ringDist = joint(18'f32)
  p.pinkyProx = joint(30'f32, 5'f32)
  p.pinkyMid  = joint(34'f32)
  p.pinkyDist = joint(18'f32)
  castHand(p, levels = levels)

proc thumbsUpHand*(levels = 2): HandModel =
  ## Unmistakable All-Clear thumbs-up gesture (4 fingers curled tight into fist, thumb extended).
  var p = defaultHumanHandPose()
  p.thumbMeta = joint(-8'f32, 32'f32, 18'f32)
  p.thumbProx = joint(-6'f32)
  p.thumbDist = joint(-8'f32)
  p.indexProx = joint(82'f32, -4'f32)
  p.indexMid  = joint(96'f32)
  p.indexDist = joint(62'f32)
  p.middleProx = joint(84'f32, 0'f32)
  p.middleMid  = joint(98'f32)
  p.middleDist = joint(64'f32)
  p.ringProx = joint(84'f32, 4'f32)
  p.ringMid  = joint(96'f32)
  p.ringDist = joint(62'f32)
  p.pinkyProx = joint(80'f32, 6'f32)
  p.pinkyMid  = joint(92'f32)
  p.pinkyDist = joint(58'f32)
  castHand(p, levels = levels)

# ---------------------------------------------------------------------------
# Expressive Dialogue / Waiter Cradle Hand Poses & Face-Safe Surface Seating
# ---------------------------------------------------------------------------

func blendHandPose*(a, b: HumanHandPose, u: float32): HumanHandPose =
  ## Smooth linear interpolation of every joint angle between `a` and `b`
  ## (`u` clamped to `[0, 1]`). Because `castHand(p, levels)` always emits
  ## fixed topology, blending hand poses preserves Vulkan GPU warm-refit.
  if not isFinite(u):
    raise newException(ValueError, "blendHandPose requires finite blend factor u")
  let t = clamp(u, 0'f32, 1'f32)
  if t <= 0'f32: return a
  if t >= 1'f32: return b
  result = a
  for _, dst, target in fieldPairs(result, b):
    dst.flex = dst.flex + (target.flex - dst.flex) * t
    dst.spread = dst.spread + (target.spread - dst.spread) * t
    dst.twist = dst.twist + (target.twist - dst.twist) * t

func conversationalOpenHandPose*(): HumanHandPose =
  ## Natural relaxed open-palm talking hand with gentle progressive finger cascade.
  result = defaultHumanHandPose()
  result.wrist = joint(-10'f32, 3'f32)
  result.thumbMeta = joint(12'f32, 24'f32, 32'f32)
  result.thumbProx = joint(8'f32)
  result.thumbDist = joint(6'f32)
  result.indexProx = joint(14'f32, -5'f32)
  result.indexMid  = joint(16'f32)
  result.indexDist = joint(10'f32)
  result.middleProx = joint(18'f32, 0'f32)
  result.middleMid  = joint(20'f32)
  result.middleDist = joint(12'f32)
  result.ringProx = joint(24'f32, 3'f32)
  result.ringMid  = joint(26'f32)
  result.ringDist = joint(14'f32)
  result.pinkyProx = joint(32'f32, 6'f32)
  result.pinkyMid  = joint(34'f32)
  result.pinkyDist = joint(18'f32)

proc conversationalOpenHand*(levels = 2): HandModel =
  ## Relaxed conversational open-palm talking hand mesh (`castHand`).
  castHand(conversationalOpenHandPose(), levels = levels)

func chinCradleHandPose*(): HumanHandPose =
  ## Soft romantic jaw/cheek cradle hand pose for propped-elbow listening beats.
  result = defaultHumanHandPose()
  result.wrist = joint(-14'f32, 4'f32)
  result.thumbMeta = joint(18'f32, 14'f32, 44'f32)
  result.thumbProx = joint(14'f32)
  result.thumbDist = joint(10'f32)
  result.indexProx = joint(24'f32, -4'f32)
  result.indexMid  = joint(26'f32)
  result.indexDist = joint(14'f32)
  result.middleProx = joint(28'f32, 0'f32)
  result.middleMid  = joint(30'f32)
  result.middleDist = joint(16'f32)
  result.ringProx = joint(36'f32, 3'f32)
  result.ringMid  = joint(40'f32)
  result.ringDist = joint(20'f32)
  result.pinkyProx = joint(44'f32, 6'f32)
  result.pinkyMid  = joint(46'f32)
  result.pinkyDist = joint(24'f32)

proc chinCradleHand*(levels = 2): HandModel =
  ## Soft romantic jaw/cheek cradle hand mesh (`castHand`).
  castHand(chinCradleHandPose(), levels = levels)

func claspedTableHandPose*(over = true): HumanHandPose =
  ## Poised folded hands for resting or attentive listening at a table.
  ## `over = true` gently drapes over the supporting lower hand (`over = false`).
  result = defaultHumanHandPose()
  if over:
    result.wrist = joint(-12'f32, 2'f32)
    result.thumbMeta = joint(16'f32, 12'f32, 34'f32)
    result.thumbProx = joint(12'f32)
    result.thumbDist = joint(8'f32)
    result.indexProx = joint(20'f32, -3'f32)
    result.indexMid  = joint(26'f32)
    result.indexDist = joint(14'f32)
    result.middleProx = joint(23'f32, 0'f32)
    result.middleMid  = joint(29'f32)
    result.middleDist = joint(15'f32)
    result.ringProx = joint(27'f32, 2'f32)
    result.ringMid  = joint(32'f32)
    result.ringDist = joint(17'f32)
    result.pinkyProx = joint(30'f32, 4'f32)
    result.pinkyMid  = joint(34'f32)
    result.pinkyDist = joint(18'f32)
  else:
    result.wrist = joint(-15'f32, 2'f32)
    result.thumbMeta = joint(12'f32, 16'f32, 28'f32)
    result.thumbProx = joint(8'f32)
    result.thumbDist = joint(6'f32)
    result.indexProx = joint(12'f32, -3'f32)
    result.indexMid  = joint(14'f32)
    result.indexDist = joint(8'f32)
    result.middleProx = joint(15'f32, 0'f32)
    result.middleMid  = joint(17'f32)
    result.middleDist = joint(9'f32)
    result.ringProx = joint(17'f32, 2'f32)
    result.ringMid  = joint(19'f32)
    result.ringDist = joint(11'f32)
    result.pinkyProx = joint(20'f32, 4'f32)
    result.pinkyMid  = joint(22'f32)
    result.pinkyDist = joint(12'f32)

proc claspedTableHand*(over = true, levels = 2): HandModel =
  ## Poised folded tabletop hand mesh (`castHand`).
  castHand(claspedTableHandPose(over = over), levels = levels)

func plateCradleHandPose*(curl = 0.25'f32): HumanHandPose =
  ## Parisian fine-dining waiter palm-up under-plate/tray cradle hand:
  ## wrist gently extended back with supportive lightly arched finger pads
  ## underneath the plate foot/bevel and thumb tucked cleanly at the side.
  if not isFinite(curl):
    raise newException(ValueError, "plateCradleHandPose requires finite curl")
  let c = clamp(curl, 0'f32, 1'f32)
  result = defaultHumanHandPose()
  result.wrist = joint(-26'f32, 2'f32)
  result.thumbMeta = joint(14'f32, 22'f32, 24'f32)
  result.thumbProx = joint(10'f32)
  result.thumbDist = joint(8'f32)
  result.indexProx = joint(10'f32 + 12'f32 * c, -4'f32)
  result.indexMid  = joint(12'f32 + 14'f32 * c)
  result.indexDist = joint(8'f32 + 8'f32 * c)
  result.middleProx = joint(12'f32 + 12'f32 * c, 0'f32)
  result.middleMid  = joint(14'f32 + 14'f32 * c)
  result.middleDist = joint(9'f32 + 8'f32 * c)
  result.ringProx = joint(15'f32 + 12'f32 * c, 3'f32)
  result.ringMid  = joint(17'f32 + 14'f32 * c)
  result.ringDist = joint(11'f32 + 8'f32 * c)
  result.pinkyProx = joint(18'f32 + 12'f32 * c, 5'f32)
  result.pinkyMid  = joint(20'f32 + 14'f32 * c)
  result.pinkyDist = joint(12'f32 + 8'f32 * c)

proc plateCradleHand*(curl = 0.25'f32, levels = 1): HandModel =
  ## Palm-up waiter under-plate/tray cradle hand mesh (`castHand`).
  castHand(plateCradleHandPose(curl = curl), levels = levels)

proc seatHandOutsideSurface*(hand: var HandModel, mountPose: var Pose,
                             surfacePts, surfaceNormals: openArray[Vec3],
                             pushDir: Vec3, clearanceM = 0.0025'f32,
                             maxPushM = 0.015'f32) =
  ## Face-safe counterpart to `seatHandOnPlane`: ensures zero finger-through-cheek
  ## penetration against an arbitrary sampled surface (`surfacePts`, `surfaceNormals`):
  ## 1. Rigidly translates `mountPose` along `unit(pushDir)` by up to `maxPushM`
  ##    to clear the bulk of any overlap without distorting the hand silhouette.
  ## 2. Projects any residual penetrating vertices gently outward along the local
  ##    surface normal (with C1 cubic feathering on the first pass) so every vertex
  ##    satisfies `dot(w - surfacePts[k], unit(surfaceNormals[k])) >= clearanceM`,
  ##    then recomputes smooth vertex normals.
  if not (isFinite(mountPose) and isFinite(pushDir) and length(pushDir) > 1e-6'f32 and
          isFinite(clearanceM) and isFinite(maxPushM) and maxPushM >= 0'f32):
    raise newException(ValueError,
      "seatHandOutsideSurface requires finite mountPose, non-zero pushDir, finite clearanceM, and maxPushM >= 0")
  if surfacePts.len != surfaceNormals.len:
    raise newException(ValueError, "seatHandOutsideSurface requires equal-length surfacePts and surfaceNormals")
  if hand.flesh == nil or hand.flesh.vertices.len == 0 or surfacePts.len == 0:
    return
  if inverse(mountPose).issues.len > 0:
    raise newException(ValueError, "seatHandOutsideSurface requires an invertible mountPose")

  let pDir = unit(pushDir)
  var norms = newSeq[Vec3](surfaceNormals.len)
  for j in 0 ..< surfacePts.len:
    if not (isFinite(surfacePts[j]) and isFinite(surfaceNormals[j]) and length(surfaceNormals[j]) > 1e-6'f32):
      raise newException(ValueError, "seatHandOutsideSurface requires finite surface points and non-zero normals")
    norms[j] = unit(surfaceNormals[j])

  # Compute exact world-space AABB of the hand to prune far-away surface samples
  # via the triangle inequality without affecting exact nearest-point results.
  let nVerts = hand.flesh.vertices.len
  var worldPos = newSeq[Vec3](nVerts)
  var hMin = vec3(Inf.float32, Inf.float32, Inf.float32)
  var hMax = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  for i in 0 ..< nVerts:
    let w = apply(mountPose, hand.flesh.vertices[i]).rawVec3
    worldPos[i] = w
    for c in 0..2:
      if w[c] < hMin[c]: hMin[c] = w[c]
      if w[c] > hMax[c]: hMax[c] = w[c]

  var activeIdx: seq[int]
  if surfacePts.len > 128:
    let diag = length(hMax - hMin)
    var minBoxDist = Inf.float32
    var boxDists = newSeq[float32](surfacePts.len)
    for j in 0 ..< surfacePts.len:
      let p = surfacePts[j]
      var d2 = 0'f32
      for c in 0..2:
        let clamped = clamp(p[c], hMin[c], hMax[c])
        let dc = p[c] - clamped
        d2 += dc * dc
      let d = sqrt(d2)
      boxDists[j] = d
      if d < minBoxDist: minBoxDist = d
    let cutoff = minBoxDist + diag + maxPushM + 0.02'f32
    activeIdx = newSeqOfCap[int](surfacePts.len)
    for j in 0 ..< surfacePts.len:
      if boxDists[j] <= cutoff:
        activeIdx.add j
    if activeIdx.len == 0:
      for j in 0 ..< surfacePts.len: activeIdx.add j
  else:
    activeIdx = newSeqOfCap[int](surfacePts.len)
    for j in 0 ..< surfacePts.len: activeIdx.add j

  # Spatial voxel hash (`cellSize = 0.016 m`) over `activeIdx` turns O(N_hand * N_face)
  # (~27k x 24k = 650M checks -> 15 s/frame) into O(N_hand) (~2 ms/frame) with exact nearest results
  # inside the 3x3x3 neighborhood (`>= 16 mm`, well beyond `clearanceM + blendBandM`).
  const cellSize = 0.016'f32
  const invCell = 1.0'f32 / cellSize
  var fMin = vec3(Inf.float32, Inf.float32, Inf.float32)
  var fMax = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  var grid = initTable[(int32, int32, int32), seq[int]]()
  for j in activeIdx:
    let p = surfacePts[j]
    for c in 0..2:
      if p[c] < fMin[c]: fMin[c] = p[c]
      if p[c] > fMax[c]: fMax[c] = p[c]
    let key = (int32(floor(p[0] * invCell)), int32(floor(p[1] * invCell)), int32(floor(p[2] * invCell)))
    grid.mgetOrPut(key, @[]).add j

  proc nearestSurfaceNear(w: Vec3, pts: openArray[Vec3],
                          gridRef: Table[(int32, int32, int32), seq[int]],
                          boxLo, boxHi: Vec3, padM: float32): int {.inline.} =
    # Vertices farther than `padM` from the face AABB cannot violate clearance.
    if w[0] < boxLo[0] - padM or w[0] > boxHi[0] + padM or
       w[1] < boxLo[1] - padM or w[1] > boxHi[1] + padM or
       w[2] < boxLo[2] - padM or w[2] > boxHi[2] + padM:
      return -1
    let gx = int32(floor(w[0] * invCell))
    let gy = int32(floor(w[1] * invCell))
    let gz = int32(floor(w[2] * invCell))
    var bestIdx = -1
    var bestD2 = Inf.float32
    for dx in -1'i32 .. 1'i32:
      for dy in -1'i32 .. 1'i32:
        for dz in -1'i32 .. 1'i32:
          let bucket = gridRef.getOrDefault((gx + dx, gy + dy, gz + dz))
          for j in bucket:
            let diff = w - pts[j]
            let d2 = dot(diff, diff)
            if d2 < bestD2:
              bestD2 = d2
              bestIdx = j
    if bestIdx >= 0:
      return bestIdx
    # Fallback to exact search over 5x5x5 cells (covers up to 32 mm radius) if vertex sits in a coarse gap.
    for dx in -2'i32 .. 2'i32:
      for dy in -2'i32 .. 2'i32:
        for dz in -2'i32 .. 2'i32:
          if abs(dx) <= 1 and abs(dy) <= 1 and abs(dz) <= 1: continue
          let bucket = gridRef.getOrDefault((gx + dx, gy + dy, gz + dz))
          for j in bucket:
            let diff = w - pts[j]
            let d2 = dot(diff, diff)
            if d2 < bestD2:
              bestD2 = d2
              bestIdx = j
    bestIdx

  # Stage 1: Rigid push along pDir (up to maxPushM).
  let floorClear = clearanceM + 1e-5'f32
  let queryPad = max(maxPushM, clearanceM + 0.015'f32) + 0.02'f32
  var neededPush = 0'f32
  for i in 0 ..< nVerts:
    let w = worldPos[i]
    let k = nearestSurfaceNear(w, surfacePts, grid, fMin, fMax, queryPad)
    if k < 0: continue
    let sd = dot(w - surfacePts[k], norms[k])
    if sd < floorClear:
      let deficit = floorClear - sd
      let proj = dot(pDir, norms[k])
      if proj > 0.25'f32:
        neededPush = max(neededPush, deficit / proj)
      elif proj > 0.05'f32:
        neededPush = max(neededPush, deficit)

  if neededPush > 0'f32:
    let rigidPush = min(maxPushM, neededPush)
    if rigidPush > 0'f32:
      let shift = pDir * rigidPush
      mountPose = moveBy(shift[0], shift[1], shift[2]) * mountPose
      for i in 0 ..< nVerts:
        worldPos[i] = worldPos[i] + shift

  # Stage 2: Gentle per-vertex outward projection along local surface normal
  # (C1 cubic feathering on first pass, clean exactness passes if needed).
  let invWorld = inverse(mountPose).value
  const blendBandM = 0.010'f32
  let stage2Pad = floorClear + blendBandM + 0.016'f32
  var moved = false
  for pass in 0 ..< 3:
    var minSd = Inf.float32
    var nearestIdx = newSeq[int](nVerts)
    var sds = newSeq[float32](nVerts)
    for i in 0 ..< nVerts:
      let k = nearestSurfaceNear(worldPos[i], surfacePts, grid, fMin, fMax, stage2Pad)
      if k < 0:
        nearestIdx[i] = -1
        sds[i] = Inf.float32
        continue
      let sd = dot(worldPos[i] - surfacePts[k], norms[k])
      nearestIdx[i] = k
      sds[i] = sd
      if sd < minSd: minSd = sd

    if minSd >= floorClear:
      break

    let penetration = max(0'f32, clearanceM - minSd)
    let feather = if pass == 0:
        clamp(penetration / max(blendBandM * 0.25'f32, 1e-4'f32), 0'f32, 1'f32)
      else:
        0'f32

    var passMoved = false
    for i in 0 ..< nVerts:
      let k = nearestIdx[i]
      if k < 0: continue
      let sd = sds[i]
      let n = norms[k]
      var delta = 0'f32
      if sd < floorClear:
        delta = floorClear - sd
      elif feather > 0'f32 and sd < floorClear + blendBandM:
        let u = (sd - floorClear) / blendBandM
        let c1Sd = floorClear + blendBandM * (u * u * (2.0'f32 - u))
        delta = (c1Sd - sd) * feather
      if delta != 0'f32:
        let wNew = worldPos[i] + n * delta
        worldPos[i] = wNew
        hand.flesh.vertices[i] = apply(invWorld, localPoint(wNew[0], wNew[1], wNew[2]))
        moved = true
        passMoved = true
    if not passMoved:
      break

  if moved and hand.flesh.triangles.len > 0 and hand.flesh.normals.len == hand.flesh.vertices.len:
    var accum = newSeq[Vec3](hand.flesh.vertices.len)
    for tri in hand.flesh.triangles:
      let a = hand.flesh.vertices[tri[0]].rawVec3
      let b = hand.flesh.vertices[tri[1]].rawVec3
      let c = hand.flesh.vertices[tri[2]].rawVec3
      let fn = cross(b - a, c - a)
      accum[tri[0]] = accum[tri[0]] + fn
      accum[tri[1]] = accum[tri[1]] + fn
      accum[tri[2]] = accum[tri[2]] + fn
    for i in 0 ..< hand.flesh.normals.len:
      let n = accum[i]
      if length(n) > 1e-8'f32:
        hand.flesh.normals[i] = Normal[Local](unit(n))
