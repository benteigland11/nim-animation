## Morning service. Measurements are relative to the booth in metres.
import std/math
import sculpt/[cinema, effects, atmosphere, surface, interior, cafecraft, storefront]

let
  box = blockMesh(bevel = metres(0.025))
  walnut = oiledWalnutWood()
  trim = darkWalnutTrim()
  marbleBar = honedMarbleBar()
  brass = agedCafeBrass()
  forgedSteel = forgedSteelBracket()
  silver = brushedSilver()
  leather = rubbedHide()
  pipingLeather = leatherPiping()
  greenTile = zelligeTileWall()
  glazes = [creamStoneware(), tealStoneware(), terracottaStoneware()]
  espresso = espressoCrema()
  latte = latteArt()
  pastryMat = croissantPastry()
  crumbMat = pastryCrumb()
  linenMat = wovenLinen()
  glassMat = cafeGlass()
  amberGlass = amberBottleGlass()
  waterMat = cafeWater()
  opalBulb = opalLampGlass()
  shade = revolve(@[(0.12'f32,0'f32),(0.118,0.006),(0.045,0.053),(0.023,0.059),(0.02,0.073)],40)
  blade = patch(3,5,proc(u,v:float32):Point[Local] =
    localPoint((u-0.5)*0.088*sin(PI.float32*v),-v*0.158,0.03*sin(PI.float32*v)+abs(u-0.5)*0.022))
  leafMat = botanicalLeaf().backlit(0.55'f32)
  potClay = terracottaPlanter()
  darkCord = enamel(vec3(0.018, 0.016, 0.015), 0.0, 0.88, sheen = 0.35)
  paperLabel = apothecaryLabel()
  coffeeBeanMat = roastedCoffeeBeans()
  corkMat = enamel(vec3(0.32, 0.21, 0.12), 0.0, 0.86)
  bubbleMat = cafeWater()
  globe = ball(1, 28, 16)
  tinySphere = ball(1, 10, 8)

  # High-resolution turned & sculpted tabletop / barware geometry
  mug = revolve(@[
    (0.0'f32, 0.0'f32), (0.030, 0.0), (0.032, 0.004), (0.035, 0.006),
    (0.043, 0.026), (0.0465, 0.068), (0.0455, 0.074), (0.0435, 0.075),
    (0.0415, 0.074), (0.0405, 0.070), (0.035, 0.018), (0.0, 0.009)
  ], 64)
  handle = pulledMugHandle()
  saucer = revolve(@[
    (0.0'f32, 0.0'f32), (0.046, 0.0), (0.048, 0.002), (0.074, 0.009),
    (0.083, 0.016), (0.082, 0.019), (0.076, 0.018), (0.055, 0.009), (0.0, 0.0065)
  ], 72)
  pastryPlate = revolve(@[
    (0.0'f32, 0.0'f32), (0.058, 0.0), (0.060, 0.002), (0.092, 0.008),
    (0.102, 0.014), (0.101, 0.017), (0.094, 0.016), (0.066, 0.007), (0.0, 0.0055)
  ], 72)
  drink = revolve(@[
    (0.0'f32, 0.062'f32), (0.0425, 0.062), (0.0425, 0.0685),
    (0.0410, 0.0674), (0.038, 0.0672), (0.0, 0.0672)
  ], 64)
  tumbler = picardieTumbler()
  tumblerWater = revolve(@[
    (0.0'f32, 0.014'f32), (0.0258, 0.014), (0.0294, 0.062),
    (0.0282, 0.0605), (0.0, 0.0602)
  ], 48)
  syrupBottle = revolve(@[
    (0.0'f32, 0.0'f32), (0.036, 0.0), (0.038, 0.006), (0.038, 0.135),
    (0.034, 0.158), (0.014, 0.178), (0.014, 0.212), (0.016, 0.216),
    (0.013, 0.220), (0.0, 0.220)
  ], 36)
  pourerSpout = syrupPourerSpout()
  sugarBowl = revolve(@[
    (0.0'f32, 0.0'f32), (0.024, 0.0), (0.034, 0.018), (0.036, 0.040),
    (0.032, 0.052), (0.029, 0.054), (0.028, 0.048), (0.0, 0.048)
  ], 48)
  sugarLid = revolve(@[
    (0.0'f32, 0.050'f32), (0.031, 0.050), (0.029, 0.056), (0.012, 0.061),
    (0.005, 0.063), (0.0085, 0.069), (0.0075, 0.073), (0.004, 0.075), (0.0, 0.076)
  ], 36)
  pendantGallery = flutedPendantGallery()
  tin = revolve(@[(0.0'f32, 0.0'f32), (0.048, 0.0), (0.050, 0.155), (0.046, 0.162), (0.0, 0.162)], 32)
  tinLid = revolve(@[(0.0'f32, 0.158'f32), (0.051, 0.158), (0.051, 0.170), (0.046, 0.174), (0.012, 0.175), (0.008, 0.184), (0.0, 0.185)], 28)
  kettleBody = revolve(@[
    (0.0'f32, 0.0'f32), (0.062, 0.0), (0.060, 0.012), (0.048, 0.118),
    (0.044, 0.126), (0.018, 0.132), (0.007, 0.144), (0.0, 0.146)
  ], 36)
  kettleSpout = sweep(proc(u: float32): Point[Local] =
    let x = 0.056'f32 + 0.052'f32 * u + 0.014'f32 * sin(u * float32(PI))
    let y = 0.022'f32 + 0.112'f32 * pow(max(0.0'f32, u), 0.72'f32) - 0.012'f32 * sin(u * float32(PI) * 2.0'f32)
    localPoint(x, y, 0.0'f32), 0.0052'f32, 16)
  kettleHandle = sweep(proc(u: float32): Point[Local] =
    let ang = (u - 0.5'f32) * 2.2'f32
    let x = -0.052'f32 - 0.034'f32 * cos(ang)
    let y = 0.068'f32 + 0.042'f32 * sin(ang)
    localPoint(x, y, 0.0'f32), 0.0062'f32, 14)
  groupHead = espressoGrouphead()
  pfHandle = portafilterHandle()
  shelfBracket = forgedShelfBracket()
  top = revolve(@[
    (0.0'f32, -0.052'f32), (0.354, -0.052), (0.370, -0.046), (0.372, -0.008),
    (0.370, -0.003), (0.365, 0.0), (0.0, 0.0)
  ], 144)
  piping = torus(0.3725, 0.0038, 128, 12)
  bolsterMeshes = [
    slumpedBoothBolster(0.113'f32, 0.69'f32, 0.078'f32, 0),
    slumpedBoothBolster(0.113'f32, 0.69'f32, 0.078'f32, 1),
    slumpedBoothBolster(0.113'f32, 0.69'f32, 0.078'f32, 2),
    slumpedBoothBolster(0.113'f32, 0.69'f32, 0.078'f32, 3),
  ]
  weltCord = weltPipingCord(0.68'f32)
  boothCrown = bullnoseCrownRail(1.45'f32)
  spoonMesh = bistroDemitasseSpoon()
  croissantMesh = feuilletageCroissant()
  shardMesh = flakyPastryShard()
  napkinMesh = foldedLinenNapkin()
  leafMeshes = [pothosLeafBlade(-0.3'f32), pothosLeafBlade(0.0'f32), pothosLeafBlade(0.35'f32)]
  planterPot = hangingTerracottaPot()

  # Exact original 3 cup positions preserved so `you_quit.nim` & `thursday.nim` stay 100% compatible!
  spots = [(-0.216'f32, 0.065'f32, 0.27'f32), (-0.032'f32, -0.183'f32, -0.48'f32), (0.218'f32, 0.042'f32, 2.66'f32)]

proc bar(a: var Sculpture, m: Mount, id: string, mat: Finish, x, y, z, w, h, d: float32) =
  a.put(m, id, box, mat, moveBy(x, y, z) * stretch(w, h, d))

proc china*(a: var Sculpture, m: Mount, col: int) =
  a.put(m, "cup", mug, glazes[col])
  a.put(m, "handle", handle, glazes[col])

type Stock = enum syrups, cups, kettle, caddies, plates, jars

func row(item:Stock, x:float32, n=1):ShelfRun[Stock] =
  const space:array[Stock,float32] = [0.096'f32,0.124,0.21,0.12,0.17,0.108]
  rowOf(item,metres(x),metres(space[item]),n)

const
  supplies = shelfPlan(metres(1.60),[row(caddies,-0.684,3),row(plates,-0.19,2),row(syrups,0.31,3)])
  service = shelfPlan(metres(1.60),[row(kettle,-0.65),row(cups,-0.33,3),row(jars,0.25,2),row(cups,0.55,2)])
  reserve = shelfPlan(metres(1.32),[row(caddies,-0.54,3),row(syrups,0.12,5)])

proc dress[N:static int](a:var Sculpture, rack:Mount, plan:ShelfLayout[Stock,N]) =
  for (kind,k,site) in shelfPlaces(rack,plan):
    let phase = site.worldPoint(localPoint(0,0,0)).x*34 + k.float32*4.33
    let bay = site.child("stock",moveBy(0,0,0.015*sin(phase)) * yaw(radians(0.23*cos(phase))))
    case kind
    of syrups:
      let sc = 0.91+0.087*cos(phase)
      let b = bay.child("syrup",stretch(sc,sc,sc))
      a.put(b,"bottle",syrupBottle,amberGlass)
      a.put(b,"collar",tin,brass,moveBy(0,0.204,0)*stretch(0.33,0.11,0.33))
      if k mod 2 == 0: a.put(b,"pourer",pourerSpout,brass)
      else: a.put(b,"cork",tin,corkMat,moveBy(0,0.21,0)*stretch(0.28,0.14,0.28))
      a.put(b,"label",tin,paperLabel,moveBy(0,0.047,0)*stretch(0.80,0.38,0.80))
      a.put(b,"seal",tinySphere,potClay,moveBy(0,0.085,0.039)*stretch(0.014,0.014,0.003))
      for j in 0..1:
        a.put(b,"rule" & $j,tin,trim,moveBy(0,0.055+0.006*j.float32,0)*stretch(0.81,0.017,0.81))
    of cups:
      for j in 0..(k+1) mod 3:
        a.china(bay.child("cup" & $j,moveBy(0,0.064*j.float32,0)*
          yaw(radians(0.43*j.float32+0.31))),if k==1:1 else:0)
    of kettle:
      a.put(bay,"body",kettleBody,silver)
      a.put(bay,"spout",kettleSpout,silver)
      a.put(bay,"grip",kettleHandle,trim)
    of caddies:
      let c = bay.child("caddy",stretch(1,0.92+0.18*sin(phase),1))
      a.put(c,"body",tin,if k==1: brass else:trim)
      a.put(c,"lid",tinLid,brass)
      a.bar(c,"plaque",brass,0,0.094,0.049,0.052,0.031,0.005)
      a.bar(c,"inset",trim,0,0.095,0.052,0.044,0.023,0.002)
    of plates:
      for j in 0..4+k:
        a.put(bay,"dish" & $j,saucer,glazes[0],moveBy(0.002*sin(j.float32),0.009*j.float32,0))
    of jars:
      a.put(bay,"jar",tumbler,glassMat,stretch(1.38,1.60,1.38))
      a.put(bay,"beans",tin,coffeeBeanMat,moveBy(0,0.016,0)*stretch(0.88,0.66,0.88))
      a.put(bay,"lid",tinLid,walnut,moveBy(0,-0.025,0)*stretch(0.95,0.95,0.95))

proc dresser(a: var Sculpture, m: Mount, side: bool) =
  a.bar(m,"tiles",greenTile,0,0,-0.048,1.68,2.6,0.09)
  for s in [-1'f32,1'f32]:
    a.bar(m,"post" & $s,trim,s*0.84,0,0.105,0.095,2.6,0.25)
    a.bar(m,"fillet" & $s,brass,s*0.818,0,0.231,0.006,2.6,0.004)
  for i in 0..1:
    let rack = m.child("rack" & $i,moveBy(0,-0.245+(if side:0.584 else:0.522)*i.float32,0.127))
    a.bar(rack,"board",walnut,0,0,0,1.60,0.042,0.25)
    a.bar(rack,"edge",trim,0,-0.01,0.122,1.61,0.05,0.02)
    for s in [-1'f32,1'f32]:
      a.put(rack,"bracket" & $s,shelfBracket,forgedSteel,moveBy(s*0.66,-0.021,-0.008))
    let surface = rack.child("surface",moveBy(0,0.021,0))
    if (i==1) xor side: a.dress(surface,supplies)
    else: a.dress(surface,service)

proc barRoom*(a: var Sculpture, m: Mount) =
  # Set the back of the service opening well behind the timber jambs.
  a.bar(m,"plaster",limewash(),-1.05,0,-1.42,2.2,2.8,0.14)
  a.bar(m,"return",trim,-1.765,0,-0.68,0.12,2.6,1.55)
  a.bar(m,"cheek",trim,-0.35,0,-0.68,0.12,2.6,1.55)
  a.bar(m,"pier",greenTile,-0.025,0,-0.064,0.67,2.6,0.12)
  a.bar(m,"jamb",trim,-0.35,0,0.05,0.12,2.6,0.14)
  a.bar(m,"bead",brass,-0.387,0,0.122,0.009,2.6,0.007)
  a.dresser(m.child("dresser",moveBy(1.14,0,0)),false)
  let pass = m.child("pass",moveBy(-1.06,-0.32,-0.98))
  a.bar(pass,"shelf",trim,0,0,0,1.32,0.048,0.42)
  a.dress(pass.child("surface",moveBy(0,0.024,0)),reserve)
  for j in 0..1:
    let x = -1.54+0.28*j.float32
    let fixture = m.child("pendant" & $j, moveBy(x,0.244+0.045*cos(4.5*j.float32),-0.59))
    a.bar(fixture,"cord",darkCord,0,0.6,0,0.005,1.12,0.005)
    a.put(fixture,"gallery",pendantGallery,brass)
    a.put(fixture,"opal",globe,opalBulb,stretch(0.042,0.051,0.042))
    a.put(fixture,"shade",shade,brass,moveBy(0,0.018,0))
  a.bar(m,"counter",marbleBar,-1.04,-0.386,0.2,1.36,0.048,0.52)
  let mach = m.child("espressoMachine", moveBy(-0.82,-0.362,0.215))
  a.bar(mach, "chassis", silver, 0.0, 0.16, -0.04, 0.54, 0.32, 0.30)
  a.bar(mach, "sideL", walnut, -0.275, 0.16, -0.04, 0.022, 0.33, 0.31)
  a.bar(mach, "sideR", walnut, 0.275, 0.16, -0.04, 0.022, 0.33, 0.31)
  a.bar(mach, "dripTray", forgedSteel, 0.0, 0.018, 0.14, 0.52, 0.036, 0.14)
  a.bar(mach,"fascia",forgedSteel,0,0.268,0.117,0.535,0.086,0.032)
  a.bar(mach,"fillet",brass,0,0.311,0.128,0.538,0.008,0.012)
  a.bar(mach,"warming",silver,0,0.328,-0.04,0.54,0.016,0.28)
  a.put(mach,"bezel",globe,brass,moveBy(0,0.267,0.131)*stretch(0.036,0.036,0.012))
  a.put(mach,"dial",globe,glazes[0],moveBy(0,0.267,0.139)*stretch(0.03,0.03,0.007))
  a.put(mach,"needle",box,trim,moveBy(0.005,0.275,0.147)*roll(radians(-0.5))*stretch(0.002,0.024,0.002))
  for side in [-1'f32,1'f32]:
    a.put(mach,"valve" & $side,globe,trim,moveBy(side*0.218,0.255,0.15)*stretch(0.03,0.03,0.034))
    for i in 0..3:
      a.put(mach,"key" & $side & $i,tinySphere,silver,
        moveBy(side*(0.077+i.float32*0.025),0.267,0.134)*stretch(0.009,0.012,0.007))
  a.bar(mach, "cupRail", brass, 0.0, 0.34, -0.04, 0.52, 0.008, 0.26)
  for gi in 0..1:
    let gx = -0.12'f32 + 0.24'f32 * float32(gi)
    a.put(mach, "group" & $gi, groupHead, silver, moveBy(gx, 0.15, 0.155))
    a.put(mach, "portafilter" & $gi, pfHandle, walnut,
      moveBy(gx, 0.145, 0.175) * pitch(radians(Turn * 0.24)) * yaw(radians(0.18'f32 * (float32(gi) - 0.5'f32))))
  # Warm espresso demitasse cups pre-heating on top of the machine warming tray!
  for ci in 0..2:
    a.china(mach.child("warmCup" & $ci, moveBy(-0.18 + 0.097 * float32(ci), 0.344, -0.04) *
      yaw(radians(float32(ci) * 0.85'f32)) * stretch(0.84, 0.84, 0.84)), 0)

func morningDaylight*(p: Point[World], d: Direction[World], t: Tick): Vec3 {.raises: [].} =
  ## Warm golden-morning city street & sky bokeh visible outside the café window!
  discard p
  discard t
  let elev = d.y
  let horiz = vec3(0.92, 0.76, 0.54)
  let zenith = vec3(0.28, 0.46, 0.74)
  var col = lerp(horiz, zenith, smoothstep(-0.08'f32, 0.55'f32, elev))
  if elev < 0.06'f32:
    let streetWarm = vec3(0.46, 0.34, 0.22) * (0.75'f32 + 0.35'f32 * sin(d.rawVec3[2] * 7.0'f32 + 0.8'f32))
    col = lerp(streetWarm, col, smoothstep(-0.18'f32, 0.06'f32, elev))
  col

type CafeLight = object
  street, window, fill, rim, alcove, returnLight, sun: Vec3
  elevation, spread, exposure, vignette: float32

const
  daylight = CafeLight(street:vec3(19,22,27),window:vec3(14.5,15.1,16.2),
    fill:vec3(1.78,1.92,2.14),rim:vec3(6.8,3.6,1.45),alcove:vec3(12,5.4,1.7),
    returnLight:vec3(3.8,2.15,1.3),sun:vec3(5.3,4.0,2.65),
    elevation:0.315,spread:1.50,exposure:0.99,vignette:0.30)
  # Cool window and soft sky fill against a warmer line on the shoulders.
  # Hold the service pass below the cast, leaving the practical bulbs visible.
  openingTime = CafeLight(street:vec3(17,22,27),window:vec3(9.8,13.6,18.6),
    fill:vec3(0.92,1.18,1.65),rim:vec3(7.1,3.55,1.55),alcove:vec3(5.6,2.12,0.62),
    returnLight:vec3(1.98,1.23,0.93),sun:vec3(4.0,3.13,2.03),
    elevation:0.31,spread:2.65,exposure:0.95,vignette:0.45)
  rig = when defined(quitService):openingTime else:daylight
  # Street, service aisle and raised booth have separate floor levels.
  streetLevel* = when defined(quitService): -1.73'f32 else: -1.34'f32
  aisleLevel* = when defined(quitService): -1.51'f32 else: -1.15'f32

proc street(a: var Sculpture) =
  let masonry = limewash()
  let pine = enamel(vec3(0.019,0.064,0.052),0,0.4)
  let reflection = enamel(vec3(0.16,0.24,0.27),0.36,0.13,coat=0.68)
  let shops = root().child("street",moveBy(-6.4,0,1.25)*yaw(radians(Turn/4)))
  for i in -2..2:
    let finish = ShopFinishes(masonry:masonry,casing:pine,pane:reflection,
      canvas:if i==0:potClay else:pine,stripe:linenMat)
    a.shopfront(shops.child("shop" & $i,moveBy(3.2*i.float32,-1.32,0)),
      metres(3.2),metres(1.93),metres(if i==1:0'f32 else:0.86'f32),finish,4,13)
  a.bar(shops,"pavement",marbleBar,0,streetLevel-0.06,2.30,16,0.12,4.6)
  # A separate high bounce illuminates the shadow side of the opposite shops.
  a.lightPanel(shops,"bounce",metres(7),metres(1.75),rig.street,
    moveBy(0,3.65,2.0)*pitch(radians(-0.38)))

# Build one branch once. A frame changes four mounts, never the topology.
type SprigPart = tuple[name:string, mesh:Mesh, finish:Finish, pose:Pose]
let branch = block:
  var parts:seq[SprigPart]
  for i in 0..8:
    let phase = i.float32*2.4
    proc stem(u:float32):Point[Local] =
      localPoint(0.52*u*cos(phase)+0.04*sin(7*u),-u*(0.73+0.37*sin(phase*4.3)),0.32*u*sin(phase))
    let twig = sweep(stem,proc(u:float32):float32 = 0.017-0.015*u,12,5)
    parts.add ("twig" & $i,twig,trim,identity[Local,Local]())
    for k in 1..17:
      let p = stem(k.float32/17)
      let ang = phase+k.float32*2.4
      parts.add ("leaf" & $i & "-" & $k,blade,leafMat,
        moveBy(p.x,p.y,p.z)*yaw(radians(ang))*pitch(radians(0.97+0.64*cos(4*ang)))*roll(radians(ang)))

  parts

proc breakfast*(a:var Sculpture,pastrySpot:Mount) =
  # Double-folded hemmed oatmeal linen napkin + speckled stoneware plate + feuilletage croissant + curled shards!
  a.put(pastrySpot, "napkin", napkinMesh, linenMat, moveBy(-0.072, 0.0004, 0.018) * yaw(radians(-0.18)))
  a.put(pastrySpot, "plate", pastryPlate, glazes[0], moveBy(0.0, 0.004, 0.0))
  a.put(pastrySpot, "croissant", croissantMesh, pastryMat, moveBy(0.004, 0.0085, 0.004) * yaw(radians(0.42)))
  # 22 shattered flaky croissant shards seated cleanly along the stoneware plate's exact dish curve!
  for ci in 0..21:
    let cf = float32(ci)
    let cr = 0.038'f32 + 0.044'f32 * abs(sin(cf * 3.7'f32))
    let ca = cf * 2.39996'f32
    let cs = 0.65'f32 + 0.75'f32 * abs(cos(cf * 5.3'f32))
    # Plate sits at y=0.004 with inner floor 0.0055 rising smoothly to 0.0155 at rim r=0.094!
    let dishY = 0.004'f32 + 0.0062'f32 + 0.0096'f32 * smoothstep(0.056'f32, 0.092'f32, cr)
    a.put(pastrySpot, "shard" & $ci, shardMesh, crumbMat,
      moveBy(cos(ca) * cr, dishY, sin(ca) * cr) * yaw(radians(cf * 2.1'f32)) * stretch(cs, cs, cs))
  # 4 stray tiny croissant flakes resting casually on the oiled walnut table right beside the plate!
  for si in 0..3:
    let sf = float32(si)
    let sa = -0.6'f32 + sf * 0.55'f32
    let sr = 0.114'f32 + 0.018'f32 * abs(sin(sf * 4.3'f32))
    a.put(pastrySpot, "strayFlake" & $si, shardMesh, crumbMat,
      moveBy(cos(sa) * sr, 0.0005, sin(sa) * sr) * yaw(radians(sf * 1.7'f32)) * stretch(0.85, 0.85, 0.85))

let cafeSet = staticSet(a):
  a.street()
  # Keep the upper window source clear of both the sightline and the sun.
  a.lightPanel(root(),"windowKey",metres(1.92),metres(1.04),rig.window,
    moveBy(-2.15,1.015,-1.33)*yaw(radians(Turn/4)))
  a.lightPanel(root(),"softFill",metres(1.45),metres(0.92),rig.fill,
    moveBy(0.28,0.88,1.35)*pitch(radians(-0.62)))
  a.lightPanel(root(),"warmBack",metres(1.12),metres(0.62),rig.rim,
    moveBy(0.42,0.93,-0.98)*pitch(radians(0.95)))
  a.lightPanel(root(),"passLight",metres(1.08),metres(0.32),rig.alcove,
    moveBy(-1.1,0.91,-3.03)*pitch(radians(-1.2)))
  a.lightPanel(root(),"warmReturn",metres(0.9),metres(0.84),rig.returnLight,
    moveBy(1.44,0.87,0.32)*yaw(radians(-1.55)))
  when defined(quitService):
    # Cut the window beam off the aisle without blocking the view of the shops.
    a.lightPanel(root(),"aisleFlag",metres(1.60),metres(0.84),vec3(0,0,0),
      moveBy(-1.91,0.90,-0.13)*yaw(radians(Turn/4)))
    # A black skirt over the aisle keeps the shoulder light off passing faces.
    a.lightPanel(root(),"skirt",metres(3.24),metres(0.84),vec3(0,0,0),
      moveBy(0,0.57,-1.35)*pitch(radians(Turn/4)))
  a.barRoom(root().child("bar",moveBy(0,0,-2.46)))
  let side = root().child("pantry",moveBy(2.0,0,0)*yaw(radians(-Turn/4)))
  a.dresser(side.child("niche",moveBy(0.87,0,0)),true)
  a.bar(side,"wall",limewash(),-1.22,0,-0.075,2.48,2.8,0.14)
  a.bar(root(),"floor",trim,0,aisleLevel-0.05,-0.7,4.05,0.1,6.6)
  for i in -3..3:
    let z = i.float32*0.93-0.065
    a.bar(root(),"frame" & $i,trim,-1.78,0,z,0.079,3,0.048)
    a.bar(root(),"bead" & $i,walnut,-1.736,0,z,0.016,3,0.021)
  for i in [-1,1]:
    a.bar(root(),"rail" & $i,trim,-1.78,i.float32*0.52,0,0.08,0.058,5)
  for i in 0..5:
    a.put(root(),"louvre" & $i,box,trim,moveBy(-1.86,0.77+i.float32*0.154,-0.56)*
      roll(radians(-0.21))*stretch(0.16,0.011,2.48))
  a.bar(root(),"sill",walnut,-1.72,-0.55,0,0.22,0.043,5)
  # Hanging terracotta planter pot with braided twine cords + trailing backlit cordate pothos vines!
  let potSpot = root().child("windowPlanter", moveBy(-1.59, 0.52, -0.98))
  a.put(potSpot, "pot", planterPot, potClay)
  for ci in 0..2:
    let ang = float32(ci) * Turn / 3.0'f32
    let cord = sweep(proc(u: float32): Point[Local] =
      let r = lerp(0.098'f32, 0.008'f32, u)
      localPoint(r * cos(ang), 0.162'f32 + u * 0.58'f32, r * sin(ang)), 0.0022'f32, 8)
    a.put(potSpot, "twine" & $ci, cord, darkCord)
  for i in 0..5:
    let j = i.float32
    let stem = sweep(proc(u: float32): Point[Local] =
      localPoint(-1.59, 0.62 - u * (0.64 + 0.22 * sin(j * 7.0'f32)), -1.24 + 0.11 * j + 0.048 * sin(u * 5.0'f32 + j)),
      0.0024, 16)
    a.put(root(), "vine" & $i, stem, leafMat)
  for i in 0..95:
    let u = i.float32
    let w = (i div 6).float32 / 15.0'f32
    let j = (i mod 6).float32
    let z = -1.24 + 0.11 * j + 0.048 * sin(w * 5.0'f32 + j) + 0.018 * sin(3.4'f32 * u)
    let y = 0.62 - w * (0.64 + 0.22 * sin(j * 7.0'f32))
    let sc = 0.78'f32 + 0.42'f32 * abs(sin(3.7'f32 * u))
    let leafPose = moveBy(-1.59, y, z) * yaw(radians(1.2'f32 + 1.8'f32 * sin(2.3'f32 * u))) *
                   pitch(radians(0.28'f32 + 0.35'f32 * cos(1.7'f32 * u))) *
                   stretch(sc, sc * (0.92'f32 + 0.18'f32 * cos(2.9'f32 * u)), 1.0'f32)
    a.put(root(), "leaf" & $i, leafMeshes[i mod 3], leafMat, leafPose)

  # A second cascade softens the hard right edge of the service niche.
  for j in 0..4:
    let f = j.float32
    proc trail(t:float32):Point[Local] =
      localPoint(1.245+f*0.036+0.084*sin(4*t+f),0.53-t*(0.36+0.14*cos(7*f)), -2.1+0.042*sin(f+5*t))
    a.put(root(),"runner" & $j,sweep(trail,0.003,16),leafMat)
    for k in 0..13:
      let p = trail(k.float32/13)
      let angle = f*3.98+2.4*k.float32
      a.put(root(),"ivy" & $j & "_" & $k,leafMeshes[k mod 3],leafMat,
        moveBy(p.x,p.y,p.z)*yaw(radians(angle))*pitch(radians(0.74+0.48*cos(angle)))*stretch(1.5,1.5,1.5))
  # Multi-variant hand-upholstered slumped cognac leather booth with stitched welt piping & bullnose rail!
  for j in -1..1:
    let seat = root().child("bench" & $j, yaw(radians(j.float32 * Turn / 4)) * moveBy(0, 0, -0.708))
    a.bar(seat, "back", trim, 0, -0.484, -0.052, 1.48, 0.72, 0.062)
    for k in -5..5:
      let vIdx = (abs(k * 3 + j * 5 + 7)) mod 4
      a.put(seat, "bolster" & $k, bolsterMeshes[vIdx], leather, moveBy(k.float32 * 0.119, -0.468, -0.012))
      if k < 5:
        a.put(seat, "welt" & $k, weltCord, pipingLeather, moveBy(k.float32 * 0.119 + 0.0595, -0.468, 0.012))
    a.put(seat, "crown", boothCrown, walnut, moveBy(0, -0.114, 0.004))
    a.bar(seat, "brassTrim", brass, 0, -0.132, 0.054, 1.42, 0.007, 0.005)

  # Lived-in oiled American black walnut bistro table with aged brass rim & 16 hand-set brass rivets!
  let table = root().child("table", moveBy(0, -0.374, 0))
  a.put(table, "burl", top, wornWalnut())
  a.put(table, "inlay", piping, brass, moveBy(0, -0.015, 0))
  for ri in 0..15:
    let rAng = float32(ri) * Turn / 16.0'f32
    a.put(table, "rivet" & $ri, tinySphere, brass,
      moveBy(0.3755'f32 * cos(rAng), -0.015'f32, 0.3755'f32 * sin(rAng)) * stretch(0.0022, 0.0022, 0.0022))

  # Hero table props: 3 hand-thrown speckled stoneware mugs with pulled strap handles, fine tiger crema
  # & 4-tier feathered tulip latte art, ergonomic brushed-silver demitasse spoons & rising morning steam!
  for i, spot in spots:
    let (x, z, angle) = spot
    let place = table.child("place" & $i, moveBy(x, 0, z) * yaw(radians(angle)))
    a.put(place, "plate", saucer, glazes[0])
    let cup = place.child("mug", moveBy(0, 0.007, 0))
    a.china(cup, i)
    a.put(cup, "coffee", drink, if i == 0: espresso else: latte)
    a.put(place, "spoon", spoonMesh, silver, moveBy(0.055, 0.0115, 0.014) * yaw(radians(0.42 + 0.15 * float32(i))) * roll(radians(-0.14)))

  a.breakfast(table.child("pastry", moveBy(-0.036, 0.0, 0.162) * yaw(radians(0.24))))

  # 12-flute French Picardie chilled water tumbler + water meniscus + 10 sparkling micro-bubbles!
  let glassSpot = table.child("waterGlass", moveBy(0.118, 0.0, 0.162))
  a.put(glassSpot, "tumbler", tumbler, glassMat)
  a.put(glassSpot, "water", tumblerWater, waterMat)
  for bi in 0..9:
    let bf = float32(bi)
    let bAng = bf * 2.39996'f32
    let bRad = 0.0245'f32 + 0.0032'f32 * (bf / 10.0'f32)
    let bY = 0.018'f32 + 0.038'f32 * ((bf * 0.37'f32) - floor(bf * 0.37'f32))
    let bSize = 0.0008'f32 + 0.0006'f32 * abs(sin(bf * 3.1'f32))
    a.put(glassSpot, "bubble" & $bi, tinySphere, bubbleMat,
      moveBy(bRad * cos(bAng), bY, bRad * sin(bAng)) * stretch(bSize, bSize, bSize))

  # Low ceramic & aged-brass café sugar bowl centered gracefully near the back of the table
  let sugarSpot = table.child("sugar", moveBy(0.095, 0.0, -0.095))
  a.put(sugarSpot, "bowl", sugarBowl, glazes[0])
  a.put(sugarSpot, "lid", sugarLid, brass)

proc coffeeHouse*(shot: var Exposure, t: Tick, wide: bool) =
  ## The interior stays fixed while the canopy moves on the dialogue clock.
  shot.light.illuminate(
    sunlight(worldDirection(-0.82, rig.elevation, 0.69), rig.sun, degrees(rig.spread)),
    morningDaylight,
    bounces = 2,
  )
  shot.light.film = fmAgXPunchy
  shot.light.exposure = rig.exposure
  shot.light.bloom = 0.028
  shot.light.halation = 0.022
  shot.light.grain = 0.006
  shot.light.vignette = rig.vignette

  shot.art.placeSet(cafeSet)
  let seconds = int64(t).float32/48000
  for i in 0..3:
    let angle = i.float32*2.38
    let sway = 0.032*sin(1.73*seconds+angle)+0.014*sin(3.64*seconds+0.7*angle)
    let site = root().child("canopy" & $i,
      moveBy(-3.04+0.23*cos(angle),0.64+0.27*sin(angle),-0.60+0.85*i.float32) *
      yaw(radians(Turn/4+angle))*roll(radians(sway)))
    for part in branch:
      shot.art.put(site,part.name,part.mesh,part.finish,part.pose)
  if not wide:return
  var air = mist(worldPoint(-0.335, -0.31, -0.27), worldPoint(0.34, -0.086, 0.17), 0,
    vec3(0.72, 0.66, 0.58), [80, 32, 52], metres(0.011))
  for i, spot in spots:
    let (x,z,_) = spot
    for j in 0..38:
      let u = j.float32 / 39.0'f32
      let phase = int64(t).float32 / 24000.0'f32 + 4.76 * i.float32 - 8.4 * u
      let driftX = 0.012 * sin(phase) + 0.032 * u * u
      let driftZ = 0.010 * cos(phase * 1.28)
      air.puff(worldPoint(x + driftX, -0.298 + 0.195 * u, z + driftZ),
        metres(0.0055 + 0.0095 * u), (3.6 + 1.1 * sin(phase)) * ease(0.0, 0.10, u) * (1.0 - ease(0.16, 1.0, u)))

  shot.light.air = air
