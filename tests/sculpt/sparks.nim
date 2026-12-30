## Sparks: thrown along the slide, drawn as shutter-long trails, hidden by what is in front.
import std/math
import sculpt/[compose,sparks]

let spec=sparkSpec()
func raw(v:Triple):Vec3=vec3(v[0],v[1],v[2])

# A slide throws them one way. A square hit throws them round the gap, not through the metal.
block:
  var along,across=0'f32
  let slid=spec.strike(vec3(0,1,0),vec3(0,0,1),vec3(12,0,0),0,2e5,12,3)
  doAssert slid.len>150
  for f in slid:
    along+=f.velocity(f.born)[0]
    across+=abs(f.velocity(f.born)[2])
  doAssert along/slid.len.float32>4
  doAssert along>across*3
  let hit=spec.strike(vec3(0,1,0),vec3(0,0,1),vec3(0,0,0),0,2e5,12,3)
  var flat,through=0'f32
  for f in hit:
    let v=f.velocity(f.born)
    flat+=hypot(v[0],v[1])
    through+=abs(v[2])
  doAssert flat>through*2.5
  doAssert spec.strike(vec3(0,1,0),vec3(0,0,1),vec3(0,0,0),0,2e6,12,3).len>hit.len

let field=gather(@[spec.launch(0,[-1'f32,1,0],[8'f32,0,0],0.0006)])
proc picture(depth:float32):Image =
  result.width=200
  result.height=100
  result.rgba.setLen(20000)
  result.depthM.setLen(20000)
  for d in result.depthM.mitems:d=depth
proc camera(x=0'f32):Camera =
  var shot=composeShot(Tick(0),worldPoint(x,1,8),worldPoint(x,1,0),degrees(30))
  shot.art.camera
func sum(i:Image):float32 =
  for c in i.rgba:result+=c[0]
func spread(i:Image):int =
  var (lo,hi)=(9999,-1)
  for k,c in i.rgba:
    if c[0]>1e-4:
      lo=min(lo,k mod 200)
      hi=max(hi,k mod 200)
  hi-lo

# A longer exposure draws a longer trail. The same light in the same time, however the
# camera moves.
block:
  var short,long,panned=picture(0)
  doAssert short.streaks(field,[(0.10'f32,camera()),(0.11'f32,camera())])==1
  long.streaks(field,[(0.10'f32,camera()),(0.125'f32,camera()),(0.15'f32,camera())])
  doAssert long.spread>short.spread*2
  panned.streaks(field,[(0.10'f32,camera()),(0.15'f32,camera(0.36))])
  doAssert panned.spread<long.spread div 2,"a camera that keeps up sees a dot"
  doAssert abs(panned.sum/long.sum-1)<0.1

# Nothing shows through a wall, and all of it shows in front of one.
block:
  var hidden,open,clear=picture(0)
  for d in hidden.depthM.mitems:d=5
  for d in clear.depthM.mitems:d=20
  let eyes=[(0.10'f32,camera()),(0.12'f32,camera())]
  doAssert hidden.streaks(field,eyes)==0
  doAssert hidden.sum==0
  open.streaks(field,eyes)
  clear.streaks(field,eyes)
  doAssert open.sum==clear.sum and open.sum>0

# Out of focus is wider, not brighter.
block:
  var sharp,soft=picture(0)
  let eyes=[(0.10'f32,camera()),(0.105'f32,camera())]
  sharp.streaks(field,eyes)
  soft.streaks(field,eyes,focus=2,aperture=0.03)
  doAssert soft.spread>sharp.spread
  doAssert abs(soft.sum/sharp.sum-1)<0.1

# Shared out over the cores, thousands of trails still add up, and twice gives the same.
block:
  let many=gather(spec.strike(vec3(0,1,0),vec3(0,0,1),vec3(9,0,0),0,2e6,12,3))
  let eyes=[(0.05'f32,camera()),(0.06'f32,camera(0.1)),(0.07'f32,camera(0.2))]
  var once,twice=picture(20)
  doAssert once.streaks(many,eyes)>500
  for i in 1..20:
    for c in twice.rgba.mitems:c=default(Vec4)
    twice.streaks(many,eyes)
    doAssert twice.rgba==once.rgba

# Light on the scene while they burn, and none after.
block:
  var lit,dark:Sculpture
  let shower=gather(spec.strike(vec3(0,2,0),vec3(0,0,1),vec3(9,0,0),1,3e5,12,3,floor=0))
  lit.sparkLight(shower,1.05)
  dark.sparkLight(shower,0.9)
  dark.sparkLight(shower,30)
  doAssert lit.pieces.len in 1..5
  doAssert dark.pieces.len==0
  var n=0
  for f in shower.during(1.0,1.2):inc n
  doAssert n>50
echo "sparks ok"
