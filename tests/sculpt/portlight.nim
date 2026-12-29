import sculpt/cinema
import ../../examples/outskirts/portlight

proc sampled(offset:float32, power=1'f32,gap=0.06'f32):float32 =
  var shot = composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0),degrees(0.001))
  let screen = patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,v-0.5,0))
  shot.art.put(root(),"screen",screen,enamel(vec3(0.7,0.7,0.7),0,1))
  let key = root().child("key",yaw(radians(0.71)))
  shot.art.slitLight(key,"cut",vec3(2,2,2)*power,metres(0.08),metres(0.08),metres(1),
    metres(0.5),metres(0.22),metres(0.18),metres(gap),metres(offset))
  render(shot.art,3,3,meshLights(0),1024,1,true).rgba[4][0]

let full = sampled(0)
let half = sampled(0.03)
doAssert full>0 and abs(half/full-0.5)<0.04
doAssert sampled(-0.08)==0 and sampled(0.08)==0
doAssert sampled(0,gap=0)==0 and sampled(0,power=0)==0
doAssert abs(sampled(0,power=2)/full-2)<0.001
echo "PASS linear energy and physical flag occlusion. Half-open fraction ", half/full
for bad in [-0.01'f32,NaN.float32,Inf.float32]:
  var caught = false
  try:discard sampled(0,gap=bad)
  except ValueError:caught = true
  doAssert caught
echo "PASS rejected invalid slit dimensions"

# A light or cutter that enters the shot will change the primary hit map.
# Compare names instead of integer IDs since the lamp count changes.
for frame in [0,11,19,40,47]:
  let t = Tick(frame*2000)
  var a = portlight(t,original)
  var b = portlight(t,shutter)
  doAssert a.art.camera==b.art.camera
  doAssert a.light.exposure==b.light.exposure and a.light.focus==b.light.focus
  let before = render(a.art,128,72,a.light,1,4,true)
  let after = render(b.art,128,72,b.light,1,4,true)
  doAssert before.depthM==after.depthM
  for i,j in before.labels:
    let k = after.labels[i]
    if j==0:doAssert k==0
    else:doAssert k!=0 and a.art.pieces[int(j)-1].id.string==b.art.pieces[int(k)-1].id.string
  doAssert before.rgba!=after.rgba
echo "PASS unobstructed lens, unchanged framing and primary surfaces across the turn"
