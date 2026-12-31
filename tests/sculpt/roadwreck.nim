import std/[algorithm,math,os,sequtils,strutils]
import sculpt/[compose,roadwreck,wreckage,brawl]

let bones=Skeleton(waist:vec3(0,3.9,0),neck:vec3(0,6.7,0),toe:1,knuckle:0.4,
  hip:[port:vec3(-0.8,3.7,0),starboard:vec3(0.8,3.7,0)],knee:[port:vec3(-0.9,2.2,0.2),starboard:vec3(0.9,2.2,0.2)],
  ankle:[port:vec3(-0.9,0.6,0),starboard:vec3(0.9,0.6,0)],shoulder:[port:vec3(-1.8,6,0),starboard:vec3(1.8,6,0)],
  elbow:[port:vec3(-2,4.7,0),starboard:vec3(2,4.7,0)],wrist:[port:vec3(-2,3.2,0.3),starboard:vec3(2,3.2,0.3)])
var f=Fighter(bones:bones,ring:(1.6'f32,3.3'f32))
f.slide(2,3,vec3(0,0,-2))
f.travel(mark(0,0,-0.1,0,rest),mark(4,0,-0.1,0,rest))
f.stand(0,0,0)
f.pace(port,1,-0.9,2.6,0)

# Two opening stances, one step and a skid under each sole.
let loads=f.footfalls(tread(1,0.09))
var stamps,drags=0
for b in loads:
  if b.stop>b.start:inc drags else:inc stamps
doAssert stamps==3 and drags==2

let road=breakRoad([-6'f32,-7],[6'f32,6],loads)
f.ground=road.ground
doAssert f.ground(-0.9,2.6,1.6) < f.ground(-0.9,2.6,0.99)-0.05
doAssert f.ground(5,5,9)==0

let stock=roadStock(enamel(vec3(0.05,0.05,0.05),0,0.5))
proc build(t:float32):Sculpture=result.emit(road,t,stock)
let calm=build(-2)
let after=build(5)
doAssert calm.pieces.len==2
doAssert after.pieces.len>=3
# Whole road is one flat sheet. Broken road never climbs to the knee.
for p in calm.pieces:
  if p.id.string=="/road/top":
    for v in p.mesh.vertices:doAssert v.rawVec3[1]==0
var top= -9'f32
for p in after.pieces:
  for v in p.mesh.vertices:
    doAssert not v.rawVec3[1].isNaN
    if p.id.string!="/road/earth":top=max(top,v.rawVec3[1])
doAssert top>0.02 and top<0.8
# Rubble is mostly small: far more bits of gravel than plates, all of them on the road.
doAssert road.crumbs.len>2*road.plates.len
var parts:seq[string]
for p in after.pieces:
  parts.add p.id.string
  p.mesh.validate()
for name in ["dusted","strewn","broken","scraped","bed","grit","gravel"]:doAssert "/road/" & name in parts,name
# The hook keeps the film's own argument names and its own road, and adds three finishes.
let hook=wreckGlsl("""void evalProceduralMaterial(uint kind,vec3 w,vec3 l,inout vec3 dye,
    inout float ro,inout float me,inout float co,inout float cr,inout vec3 N) {
  if(kind==1u){dye*=.5;}
}""",4)
doAssert "if(wreck>1u)kind=1u;" in hook and "kind>=4u&&kind<=4u+2u" in hook and "dye*=.5" in hook
doAssert "At" notin hook and hook.count('{')==hook.count('}')
# An authored skid round a bend: pieces that join up, and none where it stands still.
let bend=proc(t:float32):Vec3=vec3(3*cos(min(t,1'f32)),0,3*sin(min(t,1'f32)))
let trench=skidded(bend,0,2,pieces=8)
doAssert trench.len==4 and trench[0].start==0 and trench[^1].stop==1
for i in 1..trench.high:doAssert trench[i].at==trench[i-1].to
doAssertRaises(ValueError):discard skidded(bend,1,1)
# The sparks along it slide the way the claw does, and stop when it stops.
let grind=scraped(bend,0.05,2,"gt.claw",energy=1000,at=3)
doAssert grind[^1].t<1.05 and grind.len in 30..34
for f in grind[0..<30]:
  doAssert abs(f.speed-3)<0.05 and abs(f.energy-1000)<30 and abs(dot(Vec3(f.slip),bend(f.t)))<0.2
# A slab torn out of the street: broken all round, closed, and never bigger than asked for.
var yard:Sculpture
let size=vec3(2.9,0.42,4)
yard.putSlab(moveBy(0,0,0),size,roadStock(enamel(vec3(0.1,0.1,0.1),0,0.9)),seed=11)
doAssert yard.pieces.len==3
var room=0'f32 # The signed volume of a closed skin. Holes and inside-out faces both spoil it.
for p in yard.pieces:
  p.mesh.validate()
  for v in p.mesh.vertices:
    let q=v.rawVec3
    doAssert abs(q[0])<=1.4501 and q[1]<=0.0001 and q[1]>= -0.4201 and q[2]>= -0.0001 and q[2]<=4.0001
  for t in p.mesh.triangles:
    let (a,b,c)=(p.mesh.vertices[t[0]].rawVec3,p.mesh.vertices[t[1]].rawVec3,p.mesh.vertices[t[2]].rawVec3)
    room+=dot(a,cross(b,c))/6
doAssert room>0.6*size[0]*size[1]*size[2] and room<size[0]*size[1]*size[2]
for n in yard.pieces[0].mesh.normals:doAssert Vec3(n)[1]>0.99
echo "roadwreck ok"
# Nothing passes through the road. A heavy box a metre deep breaks it as far as it may, along
# the way it lies, and rides up on that. A light panel rides over and leaves no mark.
block:
  let flat=breakRoad([-6'f32,-6],[6'f32,6],[])
  let bears=proc(id:string):Bearer=
    if id.startsWith("/heavy"):Bearer(part:"heavy",pit:"heavy",dig:0.3)
    elif id.startsWith("/hand"):Bearer(part:"hand",on:"heavy")
    elif id.startsWith("/panel"):Bearer(part:"panel")
    else:Bearer()
  proc drawn(t:float32):Sculpture =
    let y=if t<1:1'f32 else: -0.7'f32
    result.put(root(),"heavy",blockMesh(vec3(2.4,0.6,0.4)),stock.top,moveBy(0,y,0)*spin(0,30,0))
    result.put(root(),"hand",blockMesh(vec3(0.2,0.2,0.2)),stock.top,moveBy(0,3,0))
    result.put(root(),"panel",blockMesh(vec3(0.4,0.1,0.4)),stock.top,moveBy(4,-0.4,4))
    result.put(root(),"free",blockMesh(vec3(0.4,0.1,0.4)),stock.top,moveBy(-4,-2,4))
  let holes=pressed(drawn,0,3,flat,bears)
  doAssert holes.len==1 and abs(holes[0].depth-0.3)<1e-4 and holes[0].start in 0.9'f32..1.01'f32
  let broken=breakRoad([-6'f32,-6],[6'f32,6],holes)
  doAssert broken.heightAt(0,0,2)< -0.28
  let way=spin(0,30,0).aim(vec3(1,0,0))
  doAssert broken.heightAt(way[0],way[2],2)< -0.25,"the hole lies the way the box does"
  doAssert broken.heightAt(-way[2]*1.3,way[0]*1.3,2)> -0.1,"and no wider than it has to be"
  var a=drawn(2)
  let ups=a.keepAbove(0,broken,2,bears)
  proc low(k:int):float32 =
    result=9
    for v in a.pieces[k].mesh.vertices:
      let q=a.pieces[k].toWorld.apply(v).rawVec3
      result=min(result,q[1]-min(0'f32,broken.heightAt(q[0],q[2],2)))
  doAssert ups.len==3
  doAssert abs(low(0)+0.05)<1e-3 and abs(low(2)+0.05)<1e-3 and low(3)< -1.9
  doAssert abs(a.pieces[1].toWorld.cols[3][1]-3-(a.pieces[0].toWorld.cols[3][1]+0.7))<1e-4,"what hangs from a part goes up with it"
  var calm=drawn(0)
  doAssert calm.keepAbove(0,broken,0,bears).allIt(it.part=="panel")

block works: # What is kept, and made on many cores, is the road a plain `emit` draws, at any time in any order.
  let blows=footfalls(f,tread(1,0.12,chunks=14,throwing=3)) & @[stamp(1,-2,2.0,1.5,0.4,chunks=30),stamp(1.6,-2.4,2.9,1.2,0.3,chunks=20)]
  let hit=breakRoad([-6'f32,-7],[6'f32,6],blows)
  let kept=hit.roadWorks
  # Every vertex of one part, each direction sorted on its own: moving all of them by less
  # than a step moves no sorted value by more.
  proc spread(a:Sculpture,part:string):array[3,seq[float32]] =
    for p in a.pieces:
      if p.id.string.split('/')[^1].split('.')[0]!=part:continue
      for v in p.mesh.vertices:
        for k in 0..2:result[k].add v.rawVec3[k]
    for q in result.mitems:q.sort
  var reused=0
  for t in [0.5'f32,2.05,2.2,9,2.95,3.0,2.21,1.02,9,3.3,9.5]:
    var plain,quick,again:Sculpture
    plain.emit(hit,t,stock)
    quick.emit(kept,t,stock)
    again.emit(kept,t,stock)
    for part in ["top","dusted","strewn","bed","broken","scraped","grit","gravel"]:
      let (p,q)=(plain.spread(part),quick.spread(part))
      for k in 0..2:
        doAssert p[k].len==q[k].len,part & " at " & $t
        # Plates are exact. Loose bits lie still once they are within half a millimetre of rest.
        let most=if part in ["top","dusted","strewn","bed"]:0'f32 else:0.0006
        for i,x in p[k]:doAssert abs(x-q[k][i])<=most,part & " at " & $t & ": " & $abs(x-q[k][i])
    doAssert quick.pieces.len==again.pieces.len
    for i,p in quick.pieces:
      doAssert p.mesh.vertices==again.pieces[i].mesh.vertices and p.mesh.triangles==again.pieces[i].mesh.triangles
      if p.mesh==again.pieces[i].mesh and p.mesh.kept:inc reused
  doAssert reused>0,"what lies still is made once"
  # A film draws it thousands of times, so nothing may be left behind.
  if fileExists("/proc/self/statm"):
    proc held():int=readFile("/proc/self/statm").splitWhitespace[1].parseInt*4096
    proc passes(n:int)=
      for k in 0..<n:
        var a:Sculpture
        a.emit(kept,1.0'f32+(k mod 9).float32/20,stock)
    passes(40)
    let before=held()
    passes(200)
    echo "240 passes keep ",(held()-before) div 1000," kB more"
    doAssert held()-before<20_000_000
