import std/math
import sculpt/[compose,brawl,robotfoley]

block: # A swing that stops dead, a pause, and one that eases out.
  var v:seq[float32]
  for i in 0..<240:
    let t=i.float32/120
    v.add(if t<0.2:0'f32 elif t<0.6:3*sin((t-0.2)/0.4*PI.float32*0.5) elif t<1.0:0'f32
          elif t<1.8:1.5'f32*sin((t-1)/0.8*PI.float32) else:0'f32)
  let s=v.strokes(120)
  doAssert s.len==2,$s
  doAssert abs(s[0].start-0.2)<0.05 and abs(s[0].stop-0.6)<0.03,$s[0]
  doAssert abs(s[0].travel-0.76)<0.08,$s[0]
  doAssert s[0].hard>2.5 and s[1].hard<0.6,"A dead stop is harder than an easing one"
block: # Slowing and going again is two movements. Shaking on the spot is none.
  var v:seq[float32]
  for i in 0..<240:v.add 1.6'f32+1.5'f32*cos(i.float32/120*2*PI.float32)
  doAssert v.strokes(120).len in 2..3
  var still:seq[float32]
  for i in 0..<240:still.add 0.2
  doAssert still.strokes(120).len==0
doAssertRaises(ValueError):discard strokes([1'f32],0)

# A flap that opens on a tumbling body, and a pin on the flap that seats after it.
let brick=blockMesh()
let skin=enamel(vec3(0.4,0.1,0.1),0.2,0.4)
proc slab(a:var Sculpture,m:Mount,name:string,x,y,z:float32)=a.put(m,name,brick,skin,scaling[Local,Local](x,y,z))
proc body(t:float32):Pose=moveBy(3*t,2,0)*roll(radians(4*t))
proc build(a:var Sculpture,t:float32) =
  let site=root().child("bot",moveBy(0,0,0)).child("arm",body(t))
  let u=clamp((t-0.2)/0.3,0'f32,1'f32)
  let w=clamp((t-0.6)/0.1,0'f32,1'f32)
  a.slab(site,"frame",1,1,1)
  let plate=site.child("deck",moveBy(0,0,0)).child("flap",moveBy(0,0.5,0)*pitch(radians(1.2'f32*u)))
  a.slab(plate,"skin",1,0.05,1)
  let pin=plate.child("pin",moveBy(0,0.1+0.1*w,0))
  a.slab(pin,"rod",0.05,0.05,0.05)
let found=panels(build,body,0,1,depth=2)
var flaps,pins=0
for p in found:
  if p.name=="/bot/arm/deck/flap":
    inc flaps
    doAssert abs(p.stroke.start-0.2)<0.04 and abs(p.stroke.stop-0.5)<0.04,$p
  elif p.name=="/bot/arm/deck/flap/pin":
    inc pins
    doAssert abs(p.stroke.stop-0.7)<0.04,"The pin is not carried along by its flap: " & $p
  else:doAssert false,"Nothing else moves against the body: " & $p
doAssert flaps==1 and pins==1,$found
let heard=found.latches
doAssert heard.len==2 and heard[0].weight>heard[1].weight
doAssert found.latches(gap=0.5).len==1
doAssert found.chatter(0.65)>0 and found.chatter(0.3)==0 and found.heaving(0.3)>0
echo "robotfoley ok"
