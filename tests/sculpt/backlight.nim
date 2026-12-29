## Thin sheet direct transmission, measured on linear pixels.
import std/math
import sculpt/cinema

let sheet = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(4*u-2,4*v-2,0))
let ink = enamel(vec3(0.72,0.38,0.11),0,1)
proc read(share:float32, front=false, shadow=false, spectral=false):Vec4 =
  var s = composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
  s.art.put(root(),"cloth",sheet,ink.backlit(share))
  if shadow: s.art.put(root(),"wall",sheet,ink,moveBy(0,0,-1))
  s.light = meshLights(0)
  s.light.spectral = spectral
  s.light.sun = sunlight(worldDirection(0,0,if front: 1 else: -1),vec3(1,1,1),degrees(0.5))
  render(s.art,3,3,s.light,512,1,true).rgba[4]

for f in [-1'f32,1.1,NaN]:
  var failed = false
  try: discard ink.backlit(f)
  except ValueError: failed = true
  doAssert failed
let back = read(0.4)
let half = read(0.4,true)
let full = read(0,true)
for c in 0..2:
  doAssert abs(back[c]-ink.base[c]*0.4/PI)<1e-5
  doAssert abs(half[c]-full[c]*0.6)<1e-5
for spectral in [true,false]:
  doAssert read(0,spectral=spectral)[0] == 0
  doAssert read(1,shadow=true,spectral=spectral)[0] == 0
  doAssert read(1,spectral=spectral)[0] > 0
echo "PASS Lambertian transmission, front energy split, opaque shadows, spectral and RGB"
