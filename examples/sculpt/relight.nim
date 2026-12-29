## One tabletop, one movable luminous panel. Hold everything else fixed.
import std/math
import ../../src/sculpt

func stoneware(p: ShadingPoint, s: var SurfaceResponse) {.raises: [].} =
  let x = p.position.x
  let y = p.position.y
  let z = p.position.z
  let mottling = sin(117*x+45*z)*sin(170*y+39*x)*cos(94*z-128*y)
  let grain = tile(91,int32(floor(490*(x+z))),int32(floor(480*y)))
  s.dye = s.dye*(0.96'f32 + 0.08'f32*mottling + 0.035'f32*sin(385*y+1.2*sin(31*x)))
  if grain.draw(2) > 0.973: s.dye = s.dye*0.26'f32

proc clay(rgb: Vec3, rough: float32): Finish =
  enamel(rgb,metal=0,roughness=rough).coated(shader=stoneware)

proc pot(outline: openArray[Profile]): Mesh =
  # Round over the interior and exterior of each lathed profile.
  var pts = @outline
  for step in 0..2:
    var next = @[pts[0]]
    for i in 1..<pts.len:
      for t in [0.25'f32,0.75'f32]:
        next.add ((1-t)*pts[i-1].radius+t*pts[i].radius,
                  (1-t)*pts[i-1].height+t*pts[i].height)
    next.add pts[^1]
    pts = move(next)
  revolve(pts,112)

proc relight*(t: Tick, side: float32, indirect = 2): Exposure =
  result = composeShot(t,worldPoint(0.35,1.56,5.15),worldPoint(0,0.65,0),degrees(24))
  result.light = meshLights(indirect)
  let white = clay(vec3(0.79,0.74,0.62),0.62)
  let rust = clay(vec3(0.54,0.114,0.039),0.75)
  let jade = clay(vec3(0.025,0.142,0.119),0.35)
  let table = enamel(vec3(0.49,0.43,0.37),metal=0,roughness=0.96)
  let wall = enamel(vec3(0.27,0.245,0.204),metal=0,roughness=0.98)
  let vase = pot([(0'f32,0.014'f32),(0.29,0.014),(0.32,0),(0.37,0),(0.38,0.06),
    (0.6,0.29),(0.635,0.69),(0.59,0.89),(0.23,1.16),(0.19,1.24),
    (0.194,1.46),(0.225,1.51),(0.22,1.55),(0.172,1.55),(0.145,1.25),
    (0.2,1.13),(0.54,0.85),(0.54,0.43),(0.36,0.11),(0,0.1)])
  let bowl = pot([(0'f32,0.02'f32),(0.16,0.02),(0.174,0),(0.22,0),(0.23,0.054),
    (0.43,0.15),(0.515,0.325),(0.525,0.408),(0.495,0.41),(0.47,0.33),
    (0.39,0.19),(0.2,0.08),(0,0.08)])
  let cup = pot([(0'f32,0.024'f32),(0.2,0.024),(0.21,0),(0.24,0),(0.25,0.08),
    (0.32,0.61),(0.31,0.625),(0.282,0.623),(0.273,0.56),(0.206,0.093),(0,0.07)])
  let card = patch(1,1,proc(u,v:float32): Point[Local] = localPoint(0,(u-0.5)*1.9,(v-0.5)*1.4))
  let lamp = enamel(vec3(0,0,0),metal=0,glow=vec3(11,10.3,9.6))
  assembly result.art, root():
    part "plaster",blockMesh(vec3(16,0.1,12)),table,moveBy(0,-0.05,0)
    part "wall",blockMesh(vec3(16,7,0.1)),wall,moveBy(0,3.4,-1.26)
    part "reflector",blockMesh(vec3(9,5,0.08)),white,moveBy(0,2.45,5.55)
    part "vase",vase,rust,moveBy(-0.53,0,-0.22)
    part "bowl",bowl,white,moveBy(0.13,0,0.66)
    part "cup",cup,jade,moveBy(0.88,0,-0.05)
    part "window",card,lamp,moveBy(2.65*side,1.96,0.86)

when isMainModule:
  film(proc(t: Tick): Exposure = relight(t,if int64(t) < 2000: -1'f32 else: 1'f32))
