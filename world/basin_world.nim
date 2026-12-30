## Set 1 (Photorealistic Shoot-Ready): Unified Basin Master World, Outskirts Ridge,
## Branching Olive-Bronze-Crimson Canopy, Stone-Arch Viaduct, Commuter Train, & Courtyard.
## Every landmark occupies its canonical world coordinate from world/coords.nim so
## Outskirts views (-Z East) and Downtown / Gantry views (+Z West) share ONE world.

import std/math
import ./coords, ./materials, ./props

# ---------------------------------------------------------------------------
# Downtown Skyline & Distant Facade Shaders
# ---------------------------------------------------------------------------

func downtownFacadeShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Vertical pale-slate glass towers catching warm bronze amber glare from the K-dwarf sun.
  let q = p.position.rawVec3
  let side = abs(p.normal.rawVec3[0]) > 0.5'f32
  let x = (if side: q[2] else: q[0]) * 0.52'f32
  let y = q[1] / 3.7'f32
  let fx = floor(x)
  let fy = floor(y)
  let u = x - fx
  let v = y - fy
  let pane = tile(1223, int32(fx), int32(fy))
  let row = tile(773, int32(fy), int32(floor(q[2] * 0.01'f32)))
  let mullion = u < 0.085'f32 or v < 0.12'f32 or v > 0.94'f32
  let shade = if side: 0.42'f32 else: 1.0'f32
  if mullion:
    s.dye = vec3(0.06'f32, 0.07'f32, 0.085'f32)
    s.roughness = 0.58'f32
  else:
    let warmRefl = max(0.0'f32, 1.0'f32 - abs(q[0] + 45.0'f32 + q[1] * 0.38'f32) / 68.0'f32)
    let glass = (0.24'f32 + 0.52'f32 * pane.draw(1) + 0.24'f32 * row.draw(0)) * shade
    s.dye = vec3(0.08'f32, 0.12'f32, 0.16'f32) * glass
    s.emission = clampColor(vec3(0.11'f32, 0.16'f32, 0.22'f32) * glass * 0.65'f32 +
                            BronzeGlare * (warmRefl * warmRefl * 0.52'f32))
    s.roughness = 0.18'f32

func downtownNightFacadeShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q = p.position.rawVec3
  let side = abs(p.normal.rawVec3[0]) > 0.5'f32
  let x = (if side: q[2] else: q[0]) * 0.52'f32
  let y = q[1] / 3.7'f32
  let cell = tile(928, int32(floor(x)), int32(floor(y)))
  let u = x - floor(x)
  let v = y - floor(y)
  let inPane = u > 0.14'f32 and v > 0.20'f32 and v < 0.84'f32
  s.dye = vec3(0.015'f32, 0.022'f32, 0.036'f32)
  s.roughness = 0.72'f32
  if inPane and cell.draw(1) < 0.085'f32:
    let col = if cell.draw(2) > 0.42'f32: vec3(0.76'f32, 0.88'f32, 1.00'f32)
              else: vec3(1.00'f32, 0.58'f32, 0.22'f32)
    s.emission = col * (0.28'f32 + 0.95'f32 * cell.draw(3))

func basinTerrainShader*(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  ## Organic rolling valley & hillside shader: olive-bronze scrub, damp basin meadows,
  ## exposed warm limestone hillside ledges, and dark winding arterial roads across the basin.
  let q = p.position.rawVec3
  let macroVar = fbm3(q * 0.0045'f32, 4, 17'u32) * 0.5'f32 + 0.5'f32
  let midVar   = fbm3(q * 0.028'f32, 3, 61'u32) * 0.5'f32 + 0.5'f32
  let rockRidge = ridged3(q * 0.018'f32, 3, 109'u32)
  let slope = 1.0'f32 - clamp(p.normal.rawVec3[1], 0.0'f32, 1.0'f32)
  let scrub  = vec3(0.088'f32, 0.094'f32, 0.052'f32) * (0.72'f32 + 0.52'f32 * macroVar)
  let meadow = vec3(0.068'f32, 0.096'f32, 0.064'f32) * (0.76'f32 + 0.44'f32 * midVar)
  let rock   = vec3(0.24'f32, 0.20'f32, 0.145'f32) * (0.78'f32 + 0.40'f32 * rockRidge)
  var col = lerp(meadow, scrub, smoothstep(8.0'f32, 42.0'f32, q[1]))
  col = lerp(col, rock, smoothstep(0.18'f32, 0.46'f32, slope + 0.18'f32 * rockRidge) * 0.72'f32)
  # Subtle dark winding valley arterial road curving from viaduct toward downtown
  if q[2] < -110.0'f32 and q[2] > -1120.0'f32:
    let roadCenter = -45.0'f32 + 95.0'f32 * sin(q[2] * 0.0042'f32)
    let dRoad = abs(q[0] - roadCenter)
    let roadMask = smoothstep(10.5'f32, 5.5'f32, dRoad)
    col = lerp(col, vec3(0.055'f32, 0.060'f32, 0.066'f32), roadMask * 0.78'f32)
  s.dye = clampColor(col * (0.85'f32 + 0.30'f32 * midVar))
  s.roughness = clamp01(0.84'f32 + 0.12'f32 * midVar)
  s.normal = Normal[World](p.normal.rawVec3 + vec3((midVar - 0.5'f32) * 0.18'f32, 0.0'f32, (rockRidge - 0.5'f32) * 0.16'f32))

let
  matSculptedBasin = enamel(vec3(0.092'f32, 0.114'f32, 0.118'f32), 0.00'f32, 0.86'f32).coated(shader = basinTerrainShader)
  # Continuous organic heightfield descending from Outskirts Ridge (-20m) across Valley Basin (-2250m)
  valleyTerrainMesh = patch(96, 68, proc(u, v: float32): Point[Local] =
    let x = (u - 0.5'f32) * 3400.0'f32
    let z = -18.0'f32 - v * v * 2240.0'f32   # denser sampling near ridge & viaduct!
    # Smooth S-curve ridge descent from Y=66.2 at Z=-22 down to valley floor Y=0 by Z=-215
    let ridgeT = smoothstep(-215.0'f32, -22.0'f32, z)
    var y = ridgeT * 66.2'f32
    # Keep viaduct arch zone (Z=-85) cleanly below soffits (Y ~ 28m) and ridge edge organic outside courtyard
    let undul = (fbm3(vec3(x * 0.0045'f32, 0.3'f32, z * 0.0045'f32), 3, 29'u32) * 0.5'f32 + 0.5'f32)
    let ridgeSpur = sin(x * 0.011'f32 + z * 0.018'f32) * 5.2'f32 * ridgeT * (1.0'f32 - ridgeT) * 4.0'f32
    let flankHills = smoothstep(520.0'f32, 1380.0'f32, abs(x)) * (26.0'f32 + 88.0'f32 * undul) * (1.0'f32 - ridgeT * 0.55'f32)
    let valleyRoll = (undul - 0.52'f32) * 5.5'f32 * (1.0'f32 - ridgeT)
    let flatCourtyard = smoothstep(22.0'f32, 46.0'f32, abs(x))
    y += ridgeSpur * flatCourtyard + flankHills + valleyRoll
    # Clamp directly under courtyard & viaduct so piers root cleanly without occluding arches
    if z > -32.0'f32 and abs(x) < 38.0'f32:
      y = min(y, 66.4'f32)
    localPoint(x, y, z))
  slopedCrownMesh = extrude(@[[-0.5'f32, 0.0'f32], [0.5'f32, 0.0'f32], [0.5'f32, 0.25'f32], [-0.5'f32, 1.0'f32]], metres(1.0'f32))
  catenaryWireMesh = sweep(proc(u: float32): Point[Local] =
    let x = u * 21.7'f32
    let sag = sin(u * PI.float32) * 0.42'f32
    localPoint(x, 4.78'f32 - sag, 0.0'f32),
    proc(u: float32): float32 = 0.022'f32, 14, 6)
  catenaryContactWire = sweep(proc(u: float32): Point[Local] =
    localPoint(u * 21.7'f32, 4.30'f32 - sin(u * PI.float32) * 0.08'f32, 0.0'f32),
    proc(u: float32): float32 = 0.016'f32, 10, 6)
  lampScrollBracket = sweep(proc(u: float32): Point[Local] =
    let a = u * PI.float32 * 1.15'f32
    localPoint(0.0'f32, 2.52'f32 + u * 0.46'f32, 0.04'f32 + sin(a) * 0.16'f32),
    proc(u: float32): float32 = 0.014'f32, 12, 6)

# ---------------------------------------------------------------------------
# Photorealistic Procedural Branching Trees & Individual Veined Leaf Blades
# ---------------------------------------------------------------------------

let
  leafBladeMesh = patch(2, 5, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.56'f32 * (0.018'f32 + sin(v * Turn * 0.5'f32)),
               v, 0.26'f32 * v * v + 0.16'f32 * abs(u - 0.5'f32) * sin(v * Turn * 0.5'f32)))
  fallenLeafMesh = patch(3, 4, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * (0.14'f32 + 0.65'f32 * sin(Turn * 0.5'f32 * v)),
               0.14'f32 * v * v + 0.15'f32 * abs(u - 0.5'f32), v - 0.5'f32))
  coachShell = blockMesh(vec3(15.2'f32, 3.05'f32, 3.15'f32), metres(0.38'f32), 3)
  viaductArchFace = patch(36, 1, proc(u, v: float32): Point[Local] =
    let a = u * Turn * 0.5'f32
    localPoint(9.1'f32 * cos(a), -11.5'f32 + 8.8'f32 * sin(a) * (1.0'f32 - v) + 10.2'f32 * v, 2.38'f32))
  viaductArchBack = patch(36, 1, proc(u, v: float32): Point[Local] =
    let a = u * Turn * 0.5'f32
    localPoint(9.1'f32 * cos(a), -11.5'f32 + 8.8'f32 * sin(a) * (1.0'f32 - v) + 10.2'f32 * v, -2.38'f32))
  viaductSoffit = patch(36, 1, proc(u, v: float32): Point[Local] =
    let a = u * Turn * 0.5'f32
    localPoint(9.1'f32 * cos(a), -11.5'f32 + 8.8'f32 * sin(a), 2.38'f32 - 4.76'f32 * v))
  lampPostShaft = revolve(@[
    (0.14'f32, 0.0'f32), (0.14'f32, 0.10'f32), (0.105'f32, 0.14'f32),
    (0.095'f32, 0.45'f32), (0.068'f32, 0.55'f32), (0.048'f32, 0.68'f32),
    (0.032'f32, 2.86'f32), (0.088'f32, 2.92'f32), (0.092'f32, 2.98'f32)
  ], 16)
  lanternGlassMesh = revolve(@[
    (0.125'f32, 0.0'f32), (0.188'f32, 0.34'f32), (0.192'f32, 0.39'f32)
  ], 8)
  lanternHoodMesh = revolve(@[
    (0.268'f32, 0.0'f32), (0.270'f32, 0.028'f32), (0.056'f32, 0.18'f32), (0.028'f32, 0.23'f32)
  ], 8)
  railPostMesh = revolve(@[
    (0.052'f32, 0.0'f32), (0.052'f32, 0.065'f32), (0.034'f32, 0.08'f32),
    (0.025'f32, 0.24'f32), (0.020'f32, 0.88'f32), (0.038'f32, 0.91'f32),
    (0.028'f32, 0.96'f32), (0.028'f32, 1.03'f32)
  ], 12)
  copingStoneMesh = blockMesh(vec3(0.92'f32, 0.16'f32, 0.58'f32), metres(0.018'f32), 2)
  pitchedRoofMesh = extrude(@[[-0.5'f32, 0.0'f32], [0.5'f32, 0.0'f32], [0.0'f32, 0.35'f32]], metres(1.0'f32))
  chimneyMesh = revolve(@[
    (1.45'f32, 0.0'f32), (0.78'f32, 22.0'f32), (0.94'f32, 22.4'f32),
    (0.94'f32, 23.1'f32), (0.68'f32, 23.1'f32)
  ], 16)

proc buildLeafClusterMesh(seed: uint32, bladeCount = 26): Mesh =
  ## Bake a dense natural spray of individually angled curved leaf blades into one shared Mesh
  ## so thousands of crisp olive-bronze-crimson leaves render fast in Embree with zero clay blobs!
  result = Mesh()
  for k in scatter(bladeCount, seed):
    let ang = k.draw(0) * Turn
    let elev = k.draw(1, -0.55'f32, 0.85'f32)
    let rad = k.draw(2, 0.06'f32, 0.52'f32)
    let origin = vec3(cos(ang) * cos(elev) * rad, sin(elev) * rad * 0.85'f32, sin(ang) * cos(elev) * rad)
    let sz = k.draw(3, 0.14'f32, 0.28'f32)
    let p = moveBy(origin[0], origin[1], origin[2]) *
            yaw(radians(k.draw(4) * Turn)) *
            pitch(radians(k.draw(5, -0.9'f32, 0.9'f32))) *
            roll(radians(k.draw(6, -1.2'f32, 1.2'f32))) *
            stretch(sz, sz, sz)
    let baseIdx = int32(result.vertices.len)
    for i, v in leafBladeMesh.vertices:
      result.vertices.add apply(p, v)
      let normal = transformNormal(p, leafBladeMesh.normals[i])
      if normal.hasErrors:
        raise newException(ValueError, "Invalid transformed leaf normal")
      result.normals.add normal.value
      result.uv.add leafBladeMesh.uv[i]
    for tri in leafBladeMesh.triangles:
      result.triangles.add [baseIdx + tri[0], baseIdx + tri[1], baseIdx + tri[2]]

let
  leafSprays = [
    buildLeafClusterMesh(531'u32, 32),
    buildLeafClusterMesh(783'u32, 32),
    buildLeafClusterMesh(223'u32, 32)
  ]

func barkGrain(p: ShadingPoint, s: var SurfaceResponse) {.gcsafe, raises: [].} =
  let q=p.position.rawVec3
  let grain=fbm3(vec3(q[0]*37,q[1]*4,q[2]*37),4,315)
  let lichen=fbm3(q*6,4,412)
  s.dye=vec3(0.12,0.075,0.046)*max(0.18'f32,1+grain*1.45)+
    vec3(0.16,0.176,0.078)*max(0'f32,lichen-0.2)

# Resolve metre-scale colour and centimetre-scale bark plates in the same
# material on CPU and GPU. Fluting alone reads as polished wood in a low sun.
dualSurface oakRind:
  let warp=fbm(5.0*worldX,2.7*worldY,5.0*worldZ)
  let barkX=worldX+0.021*warp
  let barkZ=worldZ-0.018*warp
  let fissure=ridged(38.0*barkX,4.5*worldY,38.0*barkZ)
  let chip=fbm(110.0*barkX,29.0*worldY,110.0*barkZ)
  let plate=ease(0.32,0.76,fissure+0.18*chip)
  let moss=ease(0.24,0.58,fbm(7.0*barkX,6.0*worldY,7.0*barkZ)+0.19*chip)
  let value=clamp(0.46+0.9*plate+0.58*chip+0.4*warp,0.16,1.8)
  relief=0.0027*plate+0.00075*chip+0.0006*moss
  red=0.092*value+0.062*moss
  green=0.061*value+0.081*moss
  blue=0.039*value+0.034*moss
  roughness=0.91

proc oakSpray(seed:uint32):Mesh =
  # A spray pivots about the origin of its parent twig. Alternate leaves
  # down six shoots and sample each petiole at an actual stem ring.
  let cluster=Mesh()
  proc append(piece:Mesh) =
    let base=int32(cluster.vertices.len)
    cluster.vertices.add piece.vertices
    cluster.normals.add piece.normals
    cluster.uv.add piece.uv
    for tri in piece.triangles:
      cluster.triangles.add [base+tri[0],base+tri[1],base+tri[2]]
  let up=vec3(0,1,0)
  for arm in scatter(6,seed):
    let a=arm.index.float32*2.4+arm.draw(0,-0.26,0.26)
    let outwards=vec3(cos(a),0,sin(a))
    let across=vec3(-sin(a),0,cos(a))
    let reach=arm.draw(1,0.34,0.58)
    let lift=arm.draw(2,-0.28,0.48)
    proc stem(v:float32):Point[Local] =
      Point[Local](outwards*(v*reach)+up*(v*lift+0.067*sin(3.1*v))+across*(0.046*sin(4.6*v)))
    append(sweep(stem,proc(v:float32):float32=0.005-0.0036*v,7,3))
    for leaf in scatter(6,seed+uint32(arm.index*47+91)):
      let root=stem(float32(leaf.index+2)/7).rawVec3
      let direction=if leaf.index mod 2==0:1'f32 else: -1'f32
      let axis=unit(outwards*leaf.draw(0,0.45,1.1)+across*(direction*leaf.draw(1,0.32,1.08))+
                    up*leaf.draw(2,-0.70,0.85))
      let width=unit(cross(axis,up)+up*leaf.draw(3,-0.8,0.8))
      let len=leaf.draw(4,0.133,0.236)
      append(patch(2,5,proc(u,v:float32):Point[Local] =
        let edge=2*u-1
        let half=0.018+0.30*sin(v*Turn*0.5)*(0.78+0.4*v)
        let arc=0.35*v*(0.61-v)+0.053*abs(edge)*sin(v*Turn*0.5)
        Point[Local](root+(axis*v+width*(edge*half)+up*arc)*len)))
  cluster

let oakSprays=[oakSpray(531),oakSpray(783),oakSpray(223)]

proc spreadingCrown(art:var Sculpture,tree:Mount,spine:Curve,seed:uint32,limbs:int,time:float32) =
  # Stagger branch collars up the leader. A lower limb grows farther
  # sideways, with its own elbow, forks and fine pendulous branch tips.
  let wood=matBark.withSurface(oakRind)
  let up=vec3(0,1,0)
  for b in scatter(limbs,seed):
    let tier=(b.index.float32+b.draw(0,0.1,0.9))/limbs.float32
    let angle=b.index.float32*2.39996+b.draw(1,-0.38,0.38)+float32(seed mod 13)
    let outwards=vec3(sin(angle),0,cos(angle))
    let side=vec3(cos(angle),0,-sin(angle))
    let start=spine(0.46+0.53*tier).rawVec3
    let span=b.draw(2,2.25,3.39)*(1-0.57*tier*tier)
    let rise=b.draw(3,0.98,1.64)+0.66*tier
    let twist=b.draw(4,-0.46,0.46)
    let breeze=0.052*sin(1.75*time+angle)
    let thick=b.draw(5,0.092,0.126)*(1-0.51*tier)
    let limb=tree.child("limb" & $b.index,identity[Local,Local]())
    proc branch(u:float32):Point[Local] =
      let lateral=twist*sin(3.1*u)+0.085*sin(u*8.6)+breeze*u*u
      let climb=rise*(u+0.16*sin(u*Turn))+0.084*sin(u*11.2)
      Point[Local](start+outwards*(span*u*(0.67+0.33*u))+side*lateral+up*climb)
    proc gauge(u:float32):float32 = thick*(1-0.89*u+0.32*exp(-18*u))
    art.put(limb,"arm",sweep(branch,gauge,22,12),wood)
    for f in scatter(6,seed+uint32(b.index*641+18)):
      let at=0.24+0.139*f.index.float32+f.draw(0,-0.045,0.045)
      let fork=limb.child("fork" & $f.index,identity[Local,Local]())
      let joint=branch(at).rawVec3
      let hand=if f.index mod 2==0:1'f32 else: -1'f32
      let spread=f.draw(1,0.51,1.09)*hand
      let along=f.draw(2,0.26,0.87)
      let loft=f.draw(3,0.06,0.96)+0.28*tier
      let flutter=0.06*sin(time*2.6+angle+at*5)
      proc twig(u:float32):Point[Local] =
        Point[Local](joint+outwards*(along*u+0.09*sin(5*u))+
          side*(u*spread+flutter*u*u)+up*(loft*u+0.18*sin(3.9*u)))
      let r=gauge(at)*0.53
      art.put(fork,"twig",sweep(twig,proc(u:float32):float32=r*(1-0.90*u),9,6),wood)
      for s in scatter(6,seed+uint32((b.index*6+f.index)*341+9)):
        let u=0.29+0.131*s.index.float32+s.draw(0,-0.05,0.05)
        let p=twig(u).rawVec3
        let a=s.draw(3,0.69,1.01)
        let tone=clamp(0.21*tier+0.33*u+0.57*s.draw(4),0'f32,1'f32)
        let hue=vec3(0.021,0.073,0.013)+vec3(0.143,0.197,0.021)*tone
        let pose=moveBy(p[0],p[1],p[2])*yaw(radians(s.draw(5)*Turn))*
          pitch(radians(s.draw(6,-0.88,0.72)+flutter*2))*stretch(a,a*0.83,a)
        art.put(fork,"spray" & $s.index,oakSprays[(b.index+f.index+s.index) mod 3],
          enamel(hue,0,0.84).backlit(0.40),pose)

proc addOliveBronzeTree*(art: var Sculpture, site: Mount, seed: uint32, scale = 1.0'f32, t = Tick(0), limbs = 14, closeBark = false, spreading = false) =
  ## Photorealistic branching tree with curved swept trunk, spreading boughs, forks,
  ## and hundreds of individual veined olive-bronze-crimson leaf blades (zero spheres!).
  let time = secs(t)
  let tree = site.child("tree", stretch(scale, scale, scale))
  proc spine(u:float32):Point[Local] =
    localPoint(0.14'f32 * sin(u * 3.4'f32 + float32(seed mod 7'u32)),
               u * 5.2'f32,
               0.11'f32 * cos(u * 2.9'f32 + float32(seed mod 5'u32)))
  proc radius(u:float32):float32 = 0.24'f32 * (1.0'f32 - 0.68'f32 * u)
  if closeBark or spreading:
    # Fluted root flare and lengthwise fissures share the branch spine.
    proc profile(u,v:float32):array[2,float32] =
      let a=u*Turn
      let q=vec3(cos(a),v,sin(a))
      let furrow=fbm3(vec3(9*q[0],7*v,9*q[2]),4,seed)
      let roots=(0.11+0.071*cos(7*a+v*5)+0.027*cos(4*a))*exp(-v*15)
      let r=radius(v)*(1+0.084*furrow+0.046*sin(11*a+v*7))+roots
      [(r*cos(a)).float32,(r*sin(a)).float32]
    let bark=if spreading:matBark.withSurface(oakRind) else:matBark.coated(shader=barkGrain)
    art.put(tree,"bole",skin(spine,profile,144,144),bark)
    if spreading:
      art.spreadingCrown(tree,spine,seed,limbs,time)
      return
  else:
    art.put(tree,"bole",sweep(spine,radius,10,8),matBark)

  let baseIdx = int(seed mod 6'u32)
  for b in scatter(limbs, seed):
    let h = b.draw(1, 2.35'f32, 4.95'f32)
    let angle = b.draw(2) * Turn
    let reach = b.draw(3, 1.45'f32, 3.25'f32)
    let rise  = b.draw(4, 1.15'f32, 2.65'f32)
    let gust  = 0.08'f32 * sin(time * 1.75'f32 + angle + float32(seed mod 11'u32))
    let uH = clamp(h / 5.2'f32, 0.0'f32, 1.0'f32)
    let a = vec3(0.14'f32 * sin(uH * 3.4'f32 + float32(seed mod 7'u32)),
                 h,
                 0.11'f32 * cos(uH * 2.9'f32 + float32(seed mod 5'u32)))
    let endp = vec3(sin(angle) * reach + gust, h + rise, cos(angle) * reach)
    let path = proc(u: float32): Point[Local] =
      Point[Local](a + (endp - a) * u + vec3(0.08'f32 * sin(u * 5.1'f32), 0.18'f32 * sin(u * 3.14'f32), 0.08'f32 * cos(u * 4.7'f32)))
    let limb = sweep(path, proc(u: float32): float32 = 0.068'f32 * (1.0'f32 - 0.78'f32 * u), 7, 5)
    let shoot = tree.child("bough" & $b.index, identity[Local, Local]())
    art.put(shoot, "wood", limb, matBark)

    # 7 dense leafy spray clusters along outer two-thirds of each bough (mature fuller canopy!)
    for s in scatter(7, seed + uint32(b.index * 161 + 17)):
      let pt = path(s.draw(0, 0.34'f32, 1.0'f32)).rawVec3
      let r = s.draw(1, 0.98'f32, 1.56'f32)
      let hue = baseIdx + (if s.draw(2) > 0.62'f32: 1 else: 0) + (if b.index mod 3 == 0: 2 else: 0)
      let fin = foliageFinish(hue, s.draw(3, 0.58'f32, 1.14'f32))
      let pose = moveBy(pt[0], pt[1], pt[2]) *
                 yaw(radians(s.draw(4) * Turn)) *
                 pitch(radians(s.draw(5, -0.45'f32, 0.45'f32))) *
                 stretch(r, r * 0.90'f32, r)
      art.put(shoot, "spray" & $s.index, leafSprays[(b.index + s.index) mod leafSprays.len], fin, pose)

# ---------------------------------------------------------------------------
# Macro Basin Terrain, Detailed Industrial Yards, Downtown Skyline, & Gantry
# ---------------------------------------------------------------------------

proc addBasinMacro*(art: var Sculpture, night = false, includeGantry = true) =
  ## Canonical valley basin floor, surrounding hills, detailed pitched-roof industrial yards,
  ## downtown skyline (-Z), and outer-rim gantry (-1960 m).
  let towerMat = enamel(vec3(0.28'f32, 0.32'f32, 0.36'f32), 0.25'f32, 0.34'f32).coated(
    shader = (if night: downtownNightFacadeShader else: downtownFacadeShader))
  let basinMount = root().child("basinMacro", moveBy(0.0'f32, 0.0'f32, 0.0'f32))

  # Sculpted rolling valley terrain & hillside embankment (replaces flat blocky slabs!)
  assembly art, basinMount:
    part "bedrock", unitBox, matSculptedBasin, fit(0.0'f32, -8.0'f32, -1050.0'f32, 4800.0'f32, 8.0'f32, 3200.0'f32)
    part "rollingTerrain", valleyTerrainMesh, matSculptedBasin
    part "ridgeRetaining", unitBox, matAshlar, fit(0.0'f32, RidgeCrestY * 0.5'f32 - 0.6'f32, 48.0'f32, 920.0'f32, RidgeCrestY, 134.0'f32)

  # Distant rim mountains behind the outer launch rim
  for layer in 0..2:
    let zDist = -2350.0'f32 - layer.float32 * 580.0'f32
    let hills = patch(140, 1, proc(u, v: float32): Point[Local] =
      let x = (u - 0.5'f32) * 5800.0'f32
      let a = vec3(u * 8.5'f32, layer.float32 * 3.7'f32, 1.4'f32)
      let f = noise3(a) + 0.45'f32 * noise3(a * 3.2'f32) + 0.18'f32 * noise3(a * 9.0'f32)
      localPoint(x, -20.0'f32 + v * (135.0'f32 + layer.float32 * 75.0'f32 + 125.0'f32 * f), zDist))
    art.put(basinMount, "rimHills" & $layer, hills, matSculptedBasin)

  # Varied Downtown skyline across the basin (Z ~ -1120 .. -1580 m): cylindrical glass spires,
  # sloped-crown towers, stepped setbacks, and monolithic blades (breaks uniform box silhouettes!)
  for i in scatter(130, 875'u32):
    let row = i.index div 26
    let col = (i.index mod 26) - 13
    let x = col.float32 * 68.0'f32 + i.draw(1, -12.0'f32, 12.0'f32)
    let z = DowntownFrontZ - row.float32 * 94.0'f32 + i.draw(2, -14.0'f32, 14.0'f32)
    let cluster = exp(-abs(x - 60.0'f32) * 0.0045'f32) + 0.58'f32 * exp(-abs(x + 310.0'f32) * 0.0085'f32)
    let h = i.draw(3, 34.0'f32, 98.0'f32) + cluster * i.draw(4, 78.0'f32, 198.0'f32)
    let w = i.draw(5, 22.0'f32, 48.0'f32)
    let d = i.draw(6, 26.0'f32, 54.0'f32)
    let spire = basinMount.child("tower" & $i.index, moveBy(x, 0.0'f32, z))
    case i.index mod 5
    of 0:
      # Cylindrical/oval glass-and-slate spire
      assembly art, spire:
        part "cylCore", unitCyl, towerMat, fit(0.0'f32, h * 0.5'f32, 0.0'f32, w * 0.92'f32, h, d * 0.92'f32)
        part "cylCrown", unitCyl, matPaleSlate, fit(0.0'f32, h + 6.5'f32, 0.0'f32, w * 0.68'f32, 13.0'f32, d * 0.68'f32)
        part "ringCap", torus(w * 0.44'f32, 1.1'f32, 24, 6), matLimestone, moveBy(0.0'f32, h, 0.0'f32)
    of 1:
      # Sculptural sloped-crown wedge tower
      assembly art, spire:
        part "core", chamferBox, towerMat, fit(0.0'f32, h * 0.5'f32, 0.0'f32, w, h, d)
        part "slopeRoof", slopedCrownMesh, matPaleSlate, moveBy(0.0'f32, h, -d * 0.48'f32) * stretch(w * 0.96'f32, 22.0'f32, d * 0.96'f32)
        part "finR", chamferBox, matLimestone, fit(w * 0.48'f32, h * 0.52'f32, d * 0.50'f32, 1.4'f32, h + 10.0'f32, 1.2'f32)
    of 2:
      # Multi-tier tapered setback tower
      assembly art, spire:
        part "tier1", chamferBox, towerMat, fit(0.0'f32, h * 0.34'f32, 0.0'f32, w * 1.06'f32, h * 0.68'f32, d * 1.06'f32)
        part "tier2", chamferBox, towerMat, fit(0.0'f32, h * 0.84'f32, 0.0'f32, w * 0.78'f32, h * 0.36'f32, d * 0.78'f32)
        part "tier3", chamferBox, matPaleSlate, fit(0.0'f32, h + 11.0'f32, 0.0'f32, w * 0.50'f32, 22.0'f32, d * 0.50'f32)
    else:
      # Chamfered slate monolith with crown & vertical limestone blades
      assembly art, spire:
        part "core", chamferBox, towerMat, fit(0.0'f32, h * 0.5'f32, 0.0'f32, w, h, d)
        part "crown", chamferBox, matPaleSlate, fit(0.0'f32, h + 4.0'f32, 0.0'f32, w * 0.72'f32, 8.0'f32, d * 0.72'f32)
        part "blade", chamferBox, matLimestone, fit(-w * 0.46'f32, h * 0.5'f32, d * 0.51'f32, 1.1'f32, h + 1.0'f32, 0.9'f32)
    if i.draw(7) > 0.55'f32:
      assembly art, spire:
        part "mast", unitCyl, matAnodizedSteel, fit(0.0'f32, h + 30.0'f32, 0.0'f32, 0.9'f32, 28.0'f32, 0.9'f32)
        part "beacon", unitOrb, matAmberStatus, fit(0.0'f32, h + 44.5'f32, 0.0'f32, 1.8'f32, 1.8'f32, 1.8'f32)

  # Detailed valley-floor industrial yards & rail-spur warehouses (pitched roofs, parapets, stacks, ducts)
  for i in scatter(76, 211'u32):
    let x = i.draw(0, -480.0'f32, 480.0'f32)
    let z = i.draw(1, -240.0'f32, -920.0'f32)
    let w = i.draw(2, 18.0'f32, 44.0'f32)
    let h = i.draw(3, 8.0'f32, 24.0'f32)
    let d = i.draw(4, 18.0'f32, 34.0'f32)
    let yard = basinMount.child("yard" & $i.index, moveBy(x, 0.0'f32, z) * yaw(radians(i.draw(5, -0.18'f32, 0.18'f32))))
    let wallMat = if i.index mod 3 == 0: matBrickDark elif i.index mod 3 == 1: matConcrete else: towerMat
    assembly art, yard:
      part "hall", unitBox, wallMat, fit(0.0'f32, h * 0.5'f32, 0.0'f32, w, h, d)
      part "parapet", unitBox, matRoofSlate, fit(0.0'f32, h + 0.35'f32, 0.0'f32, w + 0.6'f32, 0.7'f32, d + 0.6'f32)
      part "hvac", unitBox, matAnodizedSteel, fit(w * 0.18'f32, h + 1.4'f32, 0.0'f32, w * 0.28'f32, 2.0'f32, d * 0.32'f32)
    if i.index mod 2 == 0:
      art.put(yard, "gable", pitchedRoofMesh, matRoofSlate, moveBy(0.0'f32, h + 0.5'f32, -d * 0.48'f32) * stretch(w * 0.96'f32, w * 0.24'f32, d * 0.96'f32))
    if i.index mod 5 == 0:
      art.put(yard, "chimney", chimneyMesh, matBrickDark, moveBy(-w * 0.32'f32, h * 0.4'f32, -d * 0.2'f32))
    if night and i.index mod 3 == 0:
      art.put(yard, "lamp", unitOrb, matWhiteStatus, fit(0.0'f32, h + 5.5'f32, d * 0.55'f32, 1.4'f32, 1.4'f32, 1.4'f32))

  # Outer-Rim Launch Gantry silhouette beyond downtown (Z = -1960 m)
  if includeGantry:
    let g = basinMount.child("distantGantry", moveBy(LaunchGantryPos[0], LaunchGantryPos[1], LaunchGantryPos[2]))
    let needleMat = if night: matWhiteStatus else: matMidSlate
    assembly art, g:
      part "towerL", unitBox, matAnodizedSteel, fit(-16.0'f32, 58.0'f32, 0.0'f32, 8.5'f32, 116.0'f32, 11.0'f32)
      part "towerR", unitBox, matAnodizedSteel, fit( 16.0'f32, 58.0'f32, 0.0'f32, 8.5'f32, 116.0'f32, 11.0'f32)
      part "vehicle", unitCyl, matHullPaleSlate, fit(0.0'f32, 48.0'f32, 0.0'f32, 11.5'f32, 92.0'f32, 11.5'f32)
      part "lightNeedle", unitBox, needleMat, fit(0.0'f32, 62.0'f32, 7.5'f32, 2.8'f32, 108.0'f32, 1.8'f32)
      part "topMarker", unitOrb, matRedAlert, fit(-16.0'f32, 119.0'f32, 0.0'f32, 2.2'f32, 2.2'f32, 2.2'f32)

# ---------------------------------------------------------------------------
# Stone-Arch Elevated Viaduct, Outskirts Platform, & 5-Car Commuter Train
# ---------------------------------------------------------------------------

proc addViaductAndTrain*(art: var Sculpture, site: Mount, trainX = 0.0'f32, night = false) =
  ## Stained concrete & real stone-arch viaduct with vaulted soffits, catenary masts,
  ## platform with yellow safety line & pass gate, and 5-car brushed-aluminum train.
  let cabinGlow = if night: matWarmLantern else: enamel(vec3(0.14'f32, 0.19'f32, 0.22'f32), 0.35'f32, 0.28'f32, glow = vec3(0.24'f32, 0.18'f32, 0.10'f32))
  let yellowLine = enamel(vec3(0.76'f32, 0.54'f32, 0.08'f32), 0.0'f32, 0.72'f32)
  assembly art, site:
    part "deck", unitBox, matConcrete, fit(0.0'f32, -0.75'f32, 0.0'f32, 260.0'f32, 1.45'f32, 5.4'f32)
    part "parapetN", unitBox, matLimestone, fit(0.0'f32, 0.22'f32, -2.55'f32, 260.0'f32, 0.52'f32, 0.30'f32)
    part "parapetS", unitBox, matLimestone, fit(0.0'f32, 0.22'f32,  2.55'f32, 260.0'f32, 0.52'f32, 0.30'f32)
    part "trackBed", unitBox, matAnodizedSteel, fit(0.0'f32, 0.06'f32, 0.0'f32, 260.0'f32, 0.18'f32, 2.8'f32)
    repeatAlong "pier", 11, i, moveBy((i.float32 - 5.0'f32) * 21.7'f32, 0.0'f32, 0.0'f32):
      part "shaft", unitBox, matAshlar, fit(0.0'f32, -18.5'f32, 0.0'f32, 3.6'f32, 34.0'f32, 4.8'f32)
      part "spring", unitBox, matLimestone, fit(0.0'f32, -11.7'f32, 0.0'f32, 4.1'f32, 0.65'f32, 5.2'f32)
      part "archFront", viaductArchFace, matAshlar, moveBy(10.85'f32, 0.0'f32, 0.0'f32)
      part "archBack",  viaductArchBack, matAshlar, moveBy(10.85'f32, 0.0'f32, 0.0'f32)
      part "vault",     viaductSoffit,   matAshlar, moveBy(10.85'f32, 0.0'f32, 0.0'f32)
      part "catenaryMast", unitBox, matAnodizedSteel, fit(0.0'f32, 2.4'f32, -2.2'f32, 0.18'f32, 5.2'f32, 0.20'f32)
      part "catenaryArm",  unitBox, matAnodizedSteel, fit(0.0'f32, 4.8'f32, -0.7'f32, 0.14'f32, 0.14'f32, 3.2'f32)
      part "messengerWire", catenaryWireMesh, matAnodizedSteel
      part "contactWire",   catenaryContactWire, matAnodizedSteel
    # Outskirts commuter platform (west side of viaduct)
    group "platform", moveBy(0.0'f32, 0.45'f32, 4.4'f32):
      part "slab", unitBox, matConcrete, fit(0.0'f32, -0.45'f32, 0.0'f32, 54.0'f32, 0.90'f32, 3.6'f32)
      part "safetyLine", unitBox, yellowLine, fit(0.0'f32, 0.01'f32, -1.45'f32, 52.0'f32, 0.015'f32, 0.16'f32)
      part "canopy", unitBox, matConcrete, fit(0.0'f32, 3.35'f32, 0.35'f32, 34.0'f32, 0.26'f32, 3.4'f32)
      repeatAlong "post", 5, i, moveBy((i.float32 - 2.0'f32) * 7.8'f32, 1.65'f32, 1.35'f32):
        part "column", unitBox, matWroughtIron, stretch(0.18'f32, 3.3'f32, 0.18'f32)
      part "gateL", unitBox, matMidSlate, fit(-2.0'f32, 0.55'f32, 1.65'f32, 0.24'f32, 1.10'f32, 0.65'f32)
      part "gateR", unitBox, matMidSlate, fit( 0.0'f32, 0.55'f32, 1.65'f32, 0.24'f32, 1.10'f32, 0.65'f32)
      part "reader", unitBox, matWhiteStatus, fit(-2.0'f32, 1.12'f32, 1.65'f32, 0.12'f32, 0.02'f32, 0.16'f32)

  # 5-car brushed aluminum commuter train
  for j in 0..4:
    let car = site.child("coach" & $j, moveBy(trainX + j.float32 * 15.65'f32, 1.85'f32, 0.0'f32))
    assembly art, car:
      part "body", coachShell, matBrushedAlum
      part "bogie", unitBox, matAnodizedSteel, fit(0.0'f32, -1.52'f32, 0.0'f32, 13.8'f32, 0.44'f32, 2.7'f32)
      part "vent", unitBox, matConcrete, fit(0.0'f32, 1.64'f32, 0.0'f32, 6.2'f32, 0.24'f32, 1.85'f32)
      part "stripe", unitBox, matBrickDark, fit(0.0'f32, -0.58'f32, 1.59'f32, 14.5'f32, 0.28'f32, 0.04'f32)
      part "stripeBack", unitBox, matBrickDark, fit(0.0'f32, -0.58'f32, -1.59'f32, 14.5'f32, 0.28'f32, 0.04'f32)
      repeatAlong "pane", 8, k, moveBy((k.float32 - 3.5'f32) * 1.65'f32, 0.30'f32, 1.60'f32):
        part "win", unitBox, cabinGlow, stretch(1.32'f32, 1.05'f32, 0.04'f32)
      repeatAlong "paneBack", 8, k, moveBy((k.float32 - 3.5'f32) * 1.65'f32, 0.30'f32, -1.60'f32):
        part "win", unitBox, cabinGlow, stretch(1.32'f32, 1.05'f32, 0.04'f32)
    if j == 0:
      assembly art, car:
        part "cabGlass", unitBox, matDarkGlass, fit(-7.62'f32, 0.30'f32, 0.0'f32, 0.08'f32, 1.25'f32, 2.55'f32)
        part "headlamp", unitBox, matWarmLantern, fit(-7.64'f32, -0.68'f32, 0.95'f32, 0.08'f32, 0.22'f32, 0.36'f32)

proc addCommuterTrainInterior*(art: var Sculpture, site: Mount) =
  ## Sc. 15 / 24 train interior: brushed pale-slate paneling, forward seats, wide glass windows.
  assembly art, site:
    part "floor", unitBox, matMidSlate, fit(0.0'f32, 0.0'f32, 0.0'f32, 2.85'f32, 0.12'f32, 14.0'f32)
    part "ceiling", unitBox, matPaleSlate, fit(0.0'f32, 2.45'f32, 0.0'f32, 2.85'f32, 0.14'f32, 14.0'f32)
    part "lightStrip", unitBox, matCoolStripSoft, fit(0.0'f32, 2.36'f32, 0.0'f32, 0.42'f32, 0.04'f32, 13.0'f32)
    repeatAlong "side", 2, s, moveBy((s.float32 * 2.0'f32 - 1.0'f32) * 1.40'f32, 0.0'f32, 0.0'f32):
      part "dado", unitBox, matPaleSlate, fit(0.0'f32, 0.48'f32, 0.0'f32, 0.10'f32, 0.92'f32, 14.0'f32)
      part "header", unitBox, matPaleSlate, fit(0.0'f32, 2.18'f32, 0.0'f32, 0.10'f32, 0.48'f32, 14.0'f32)
      repeatAlong "pillar", 8, k, moveBy(0.0'f32, 1.45'f32, (k.float32 - 3.5'f32) * 1.75'f32):
        part "post", unitBox, matBrushedAlum, stretch(0.11'f32, 1.08'f32, 0.18'f32)
      part "glass", unitBox, matClearGlass, fit(0.0'f32, 1.45'f32, 0.0'f32, 0.02'f32, 1.04'f32, 13.4'f32)
      repeatAlong "row", 6, r, moveBy((if s == 0: 0.42'f32 else: -0.42'f32), 0.0'f32, (r.float32 - 2.5'f32) * 1.55'f32):
        part "cushion", blockMesh(vec3(0.76'f32, 0.10'f32, 0.48'f32), metres(0.02'f32), 2), matBerthFabric, moveBy(0.0'f32, 0.46'f32, 0.0'f32)
        part "back", blockMesh(vec3(0.76'f32, 0.62'f32, 0.10'f32), metres(0.02'f32), 2), matBerthFabric, moveBy(0.0'f32, 0.78'f32, 0.22'f32)
        part "leg", unitBox, matAnodizedSteel, fit(0.0'f32, 0.23'f32, 0.0'f32, 0.62'f32, 0.42'f32, 0.06'f32)
    repeatAlong "rail", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.48'f32, 2.06'f32, 0.0'f32):
      part "bar", unitCyl, matBrushedAlum, pitch(radians(Turn * 0.25'f32)) * stretch(0.032'f32, 13.2'f32, 0.032'f32)

# ---------------------------------------------------------------------------
# Dressed Outskirts Campus Courtyard, Noticeboard, Turned Lamps, & Ridge Rail
# ---------------------------------------------------------------------------

proc addOutskirtsCourtyard*(art: var Sculpture, site: Mount, withTransitPod = false, t = Tick(0)) =
  ## Set 1 campus courtyard: dressed ashlar flagstones, beveled balustrade coping stones,
  ## turned iron ridge railing & traditional lantern posts, scattered fallen bronze/crimson leaves,
  ## brick lecture hall with 3 worn limestone steps, noticeboard, and branching olive-bronze trees.
  assembly art, site:
    # Flagstone courtyard & gravel ridge promenade
    part "courtyard", unitBox, matAshlar, fit(0.0'f32, -0.25'f32, 0.0'f32, 48.0'f32, 0.50'f32, 34.0'f32)
    part "gravelPath", unitBox, matGravel, fit(0.0'f32, -0.18'f32, -21.0'f32, 64.0'f32, 0.36'f32, 6.0'f32)
    # Dressed stone balustrade wall (-Z) — individual weathered coping blocks placed with micro-settle below
    part "balustradeWall", unitBox, matAshlar, fit(0.0'f32, 0.42'f32, -17.2'f32, 46.0'f32, 0.84'f32, 0.50'f32)
    # Turned wrought-iron ridge railing overlooking the valley basin (-Z)
    group "ridgeFence", moveBy(0.0'f32, 0.0'f32, -24.0'f32):
      part "topRail", unitCyl, matWroughtIron, roll(radians(Turn * 0.25'f32)) * fit(0.0'f32, 1.03'f32, 0.0'f32, 0.062'f32, 62.0'f32, 0.062'f32)
      part "midRail", unitBox, matWroughtIron, fit(0.0'f32, 0.62'f32, 0.0'f32, 62.0'f32, 0.032'f32, 0.032'f32)
      part "lowRail", unitBox, matWroughtIron, fit(0.0'f32, 0.30'f32, 0.0'f32, 62.0'f32, 0.028'f32, 0.028'f32)
      repeatAlong "post", 29, i, moveBy((i.float32 - 14.0'f32) * 2.15'f32, 0.0'f32, 0.0'f32):
        part "stanchion", railPostMesh, matWroughtIron
    # Turned iron ridge lantern posts with curved scroll brackets, glazed cages & pitched hoods
    repeatAlong "lamp", 5, i, moveBy((i.float32 - 2.0'f32) * 9.5'f32, 0.0'f32, -16.4'f32):
      part "shaft", lampPostShaft, matWroughtIron
      part "skirt", unitBox, matWroughtIron, fit(0.0'f32, 2.98'f32, 0.0'f32, 0.28'f32, 0.065'f32, 0.28'f32)
      part "glass", lanternGlassMesh, matWarmLantern, moveBy(0.0'f32, 3.00'f32, 0.0'f32)
      part "hood",  lanternHoodMesh,  matWroughtIron, moveBy(0.0'f32, 3.39'f32, 0.0'f32)
      radial "scroll", 4, k:
        part "bracket", lampScrollBracket, matWroughtIron
      radial "rib", 4, k:
        part "bar", unitBox, matWroughtIron, moveBy(0.0'f32, 3.20'f32, 0.16'f32) * pitch(radians(0.15'f32)) * stretch(0.022'f32, 0.42'f32, 0.022'f32)

    # Weathered brick university lecture hall on West side of courtyard (+Z)
    group "lectureHall", moveBy(-10.0'f32, 0.0'f32, 14.0'f32):
      part "facade", unitBox, matBrick, fit(0.0'f32, 8.5'f32, 0.0'f32, 32.0'f32, 17.0'f32, 14.0'f32)
      part "cornice", unitBox, matLimestone, fit(0.0'f32, 17.15'f32, 0.0'f32, 32.8'f32, 0.55'f32, 14.8'f32)
      part "roof", unitBox, matRoofSlate, fit(0.0'f32, 18.8'f32, 0.0'f32, 31.2'f32, 3.0'f32, 13.4'f32)
      group "clockTower", moveBy(12.5'f32, 16.0'f32, -4.2'f32):
        part "shaft", unitBox, matBrick, fit(0.0'f32, 6.0'f32, 0.0'f32, 5.6'f32, 12.0'f32, 5.6'f32)
        part "cap", unitBox, matCopperPatina, fit(0.0'f32, 13.4'f32, 0.0'f32, 4.8'f32, 2.8'f32, 4.8'f32)
        part "dial", unitCyl, matLimestone, pitch(radians(Turn * 0.25'f32)) * fit(0.0'f32, -2.92'f32, -7.2'f32, 2.6'f32, 0.22'f32, 2.6'f32)
      repeatAlong "floor", 3, fl, moveBy(0.0'f32, 3.2'f32 + fl.float32 * 4.6'f32, -7.06'f32):
        repeatAlong "bay", 9, b, moveBy((b.float32 - 4.0'f32) * 3.1'f32, 0.0'f32, 0.0'f32):
          part "pane", unitBox, matDarkGlass, stretch(1.45'f32, 2.95'f32, 0.16'f32)
          part "sill", unitBox, matLimestone, fit(0.0'f32, -1.52'f32, -0.08'f32, 1.85'f32, 0.20'f32, 0.30'f32)
          part "lintel", unitBox, matLimestone, fit(0.0'f32, 1.54'f32, -0.06'f32, 1.80'f32, 0.26'f32, 0.26'f32)
      group "archway", moveBy(0.0'f32, 0.0'f32, -7.35'f32):
        part "surround", unitBox, matLimestone, fit(0.0'f32, 2.2'f32, 0.0'f32, 4.4'f32, 4.4'f32, 0.90'f32)
        part "door", unitBox, matWalnut, fit(0.0'f32, 1.8'f32, 0.18'f32, 2.6'f32, 3.4'f32, 0.18'f32)
        repeatAlong "step", 3, st, moveBy(0.0'f32, 0.09'f32 + st.float32 * 0.17'f32, -1.55'f32 + st.float32 * 0.42'f32):
          part "tread", chamferBox, matLimestone, stretch(4.6'f32 - st.float32 * 0.25'f32, 0.17'f32, 0.44'f32)

    # Timber noticeboard with cork surface & paper slips pinned by brass tacks (Sc. 1)
    group "noticeboard", moveBy(6.4'f32, 0.0'f32, -6.5'f32) * yaw(radians(-0.35'f32)):
      repeatAlong "leg", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.88'f32, 1.05'f32, 0.0'f32):
        part "post", chamferBox, matOak, stretch(0.11'f32, 2.10'f32, 0.11'f32)
      part "frame", chamferBox, matOak, fit(0.0'f32, 1.48'f32, 0.0'f32, 1.86'f32, 1.18'f32, 0.09'f32)
      part "cork", unitBox, matCork, fit(0.0'f32, 1.48'f32, -0.05'f32, 1.66'f32, 0.98'f32, 0.02'f32)
      part "hood", chamferBox, matRoofSlate, fit(0.0'f32, 2.12'f32, 0.0'f32, 2.08'f32, 0.12'f32, 0.42'f32)
      repeatAlong "slip", 7, k, moveBy(-0.56'f32 + (k mod 4).float32 * 0.37'f32, 1.68'f32 - (k div 4).float32 * 0.38'f32, -0.066'f32):
        part "paper", unitBox, matPaperWarm, stretch(0.21'f32, 0.27'f32, 0.004'f32)
        part "tack", unitOrb, matAgedBrass, fit(0.0'f32, 0.11'f32, -0.006'f32, 0.009'f32, 0.009'f32, 0.009'f32)

    # Dressed stone courtyard bench (Sc. 5)
    group "stoneBench", moveBy(-5.2'f32, 0.0'f32, -8.5'f32):
      part "seat", chamferBox, matLimestone, fit(0.0'f32, 0.46'f32, 0.0'f32, 1.95'f32, 0.12'f32, 0.56'f32)
      repeatAlong "support", 2, i, moveBy((i.float32 * 2.0'f32 - 1.0'f32) * 0.68'f32, 0.22'f32, 0.0'f32):
        part "block", chamferBox, matAshlar, stretch(0.24'f32, 0.44'f32, 0.48'f32)

  # Individually settled weathered balustrade coping stones (breaks machine-perfect straight edge)
  for c in scatter(48, 307'u32):
    let cx = (c.index.float32 - 23.5'f32) * 0.96'f32
    let dy = c.draw(0, -0.008'f32, 0.008'f32)
    let dp = c.draw(1, -0.014'f32, 0.014'f32)
    let dr = c.draw(2, -0.012'f32, 0.012'f32)
    art.put(site, "coping" & $c.index, copingStoneMesh, matLimestone,
      moveBy(cx, 0.90'f32 + dy, -17.2'f32) * pitch(radians(dp)) * roll(radians(dr)))

  # Scattered dry crimson, bronze, and olive fallen leaves along courtyard gutters & gravel promenade
  for i in scatter(260, 723'u32):
    let x = i.draw(0, -18.0'f32, 18.0'f32)
    let z = i.draw(1, -23.5'f32, -16.6'f32)
    let r = i.draw(2, 0.055'f32, 0.125'f32)
    let fin = foliageFinish(i.index, i.draw(3, 0.45'f32, 1.15'f32))
    art.put(site, "litter" & $i.index, fallenLeafMesh, fin,
      moveBy(x, 0.005'f32, z) * yaw(radians(i.draw(4) * Turn)) * stretch(r, r, r))

  # Photorealistic branching olive-bronze-crimson canopy framing the courtyard & ridge embankment
  let treeCoords = [
    vec3(-16.5'f32,  0.0'f32, -12.0'f32), vec3(14.5'f32,  0.0'f32, -11.5'f32),
    vec3(-21.0'f32,  0.0'f32,   2.5'f32), vec3(18.0'f32,  0.0'f32,   4.0'f32),
    vec3( -9.2'f32, -2.4'f32, -25.8'f32), vec3( 9.6'f32, -2.4'f32, -26.2'f32)
  ]
  for idx, tc in treeCoords:
    art.addOliveBronzeTree(site.child("tree" & $idx, moveBy(tc[0], tc[1], tc[2])),
                           uint32(401 + idx * 37), 0.98'f32 + 0.12'f32 * float32(idx mod 3), t, limbs = 20)

  if withTransitPod:
    art.addDowntownTransitPod(site.child("soltPod", moveBy(11.5'f32, 0.0'f32, -2.5'f32) * yaw(radians(0.42'f32))))
