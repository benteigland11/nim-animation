import std/[math,strutils]
import sculpt/[cinema,alpine,trace]

template rejects(body:untyped) =
  block:
    var failed = false
    try: body
    except ValueError: failed = true
    doAssert failed

# Ray intersections and occlusion on an analytically known sloping plane.
func plane(x,d:float32):float32 = x*0.5'f32+d*0.25'f32
var m = carveRange(-8,0,1,16,16,plane,0)
for p in [vec3(1.125,10,-4.5),vec3(-6.5,10,-1.125),vec3(4,10,-9)]:
  let h = probe(addr m,p,vec3(0,-1,0))
  doAssert h.piece==0 and abs(h.dist-(10-plane(p[0],-p[2])))<1e-4
  doAssert dot(h.normal,unit(vec3(-0.5,1,0.25)))>0.99999
  let light = AlpineLight(sun:vec3(0,1,0),irradiance:vec3(1,1,1),snowline:100)
  doAssert slopeLight(addr m,h,light)[0]>0
m.close()
doAssert probe(addr m,vec3(0,2,0),vec3(0,-1,0)).piece == -1
rejects: discard carveRange(0,0,0,1,1,plane)
rejects: discard carveRange(0,0,1,2000,2000,plane)

func wall(x,d:float32):float32 =
  if x>1: 5'f32 else: 0'f32
var ridge = carveRange(-8,0,1,16,16,wall,0)
let h = probe(addr ridge,vec3(-0.5,2,-7.5),vec3(0,-1,0))
let blockedSun = AlpineLight(sun:unit(vec3(1,0.5,0)),irradiance:vec3(2,2,2))
doAssert slopeLight(addr ridge,h,blockedSun)==default(Vec3)
doAssert abs(airlight(vec3(1,1,1),vec3(0,0,0),ln(2'f32))[1]-0.5)<1e-6

# Opposite faces have exact light-path lengths of 0 and 1. Use a single
# midpoint camera sample in this uniform two-node cell.
let a = mist(worldPoint(0,0,0),worldPoint(1,1,1),1,vec3(0,0,0),[2,2,2],metres(1))
var g = a.bake(nil,Tick(0))
g.lightFromSun(worldDirection(0,1,0),vec3(1,2,3))
let t = g.integrate(vec3(0,0.5,0.5),vec3(1,0,0),0,1)
doAssert abs(t.transmission-exp(-1.0))<1e-6
doAssert abs(t.radiance[0]-0.5*(1-exp(-2.0)))<1e-6
doAssert abs(t.radiance[2]-3*t.radiance[0])<1e-6
rejects: g.lightFromSun(worldDirection(0,0,0),vec3(1,2,3))
proc sky(o:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} = vec3(1,2,3)
var s = composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
s.light = meshLights(0)
s.light.environment = sky
let img = render(s.art,4,4,s.light,1,1,true)
doAssert img.rgba[0] == vec4(1,2,3,1)
echo "PASS relief, shadow, airlight, attenuated cloud light and environment-only image"

# Equal range, different heights. At the base exactly half of green reaches
# the eye. At one scale height the optical depth drops by a factor of e.
let sigma=ln(2'f32)/100
let air=valleyAir(-15,185,vec3(0,sigma,2*sigma),vec3(0.3,0.8,1))
let black=vec3(0,0,0)
let base=air.throughValley(black,-15,-15,100)
let elevated=air.throughValley(black,170,170,100)
doAssert abs(base[1]-0.4)<1e-6 and abs(base[2]-0.75)<1e-6 and base[0]==0
doAssert abs(elevated[1]-0.8*(1-exp(-100*sigma/exp(1.0))))<1e-6
let far=vec3(0.71,0.08,0.6)
let whole=air.throughValley(far,-115,285,1000)
let top=air.throughValley(far,-15,285,750)
doAssert length(air.throughValley(top,-115,-15,250)-whole)<1e-6
doAssert default(ValleyAir).throughValley(far,1,2,11)==far
doAssert air.throughValley(far,0,0,0)==far
rejects:discard valleyAir(0,0,black,black)
rejects:discard valleyAir(0,1,vec3(0,-1,0),black)
rejects:discard valleyAir(0,1,black,vec3(0,NaN,0))

func meadow(p,n,rock:Vec3):Vec3 {.raises:[].}=vec3(0,0.25,0)
let fill=AlpineLight(sky:vec3(1,1,1),snowline:800)
let patchLight=slopeLight(addr ridge,h,fill,meadow)
doAssert patchLight[0]==0 and patchLight[1]>0 and patchLight[2]==0
echo "PASS exponential RGB airlight, split rays, invalid coefficients and slope cover"

# Sky fill must never become negative when a bounce reaches the underside
# of a steep ledge. Test with no atmospheric veil to hide a negative value.
var underside=h
underside.normal=vec3(0,-1,0)
doAssert slopeLight(addr ridge,underside,fill)==black
func invalidFilter(o:Point[World],d:Direction[World],m:Metres,t:Tick,c:var Vec3) {.raises:[].} =
  c[0]= -1
s.light.filterRay=invalidFilter
var explained=false
try:discard render(s.art,4,4,s.light,1,2,true)
except ValueError as problem:
  explained=problem.msg.contains("tick 0") and problem.msg.contains("Invalid camera filter response")
doAssert explained
echo "PASS nonnegative sky fill from below and render worker diagnostics"
