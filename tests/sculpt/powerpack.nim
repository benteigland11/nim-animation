import std/[strutils,algorithm]
import sculpt/[api,palette,powerpack]

const tooling=powerSpec(8,21,10,7)
let
  stocks=powerFinishes(enamelHex("#273844"),enamelHex("#CDD5DC"),
    enamelHex("#A0522D"),enamelHex("#161616"),enamelHex("#8B120B"))
  packed=buildPowerPack(tooling,stocks,individual=false)
  loose=buildPowerPack(tooling,stocks,individual=true)

proc dress(stock:PowerPack,phase:float32):Sculpture =
  let parent=root().child("rack",moveBy(0.45,0.93,-1.25)*yaw(radians(0.45)))
  result.valveBank(parent,stock,1,phase)
  result.pumpRotor(parent.child("pump",moveBy(0,0.9,0)),stock,0.61,phase)
  result.coolerCore(parent.child("vent",moveBy(0,-0.52,0)),stock,0.781,0.14,0.025,phase/180)

proc triangles(a:Sculpture):int =
  for p in a.pieces:result+=p.mesh.triangles.len

proc coords(a:Sculpture,axis:int):seq[float32] =
  for p in a.pieces:
    for v in p.mesh.vertices:result.add p.toWorld.apply(v).rawVec3[axis]
  result.sort()

proc first(a:Sculpture,key:string):Piece =
  for p in a.pieces:
    if key in string(p.id):return p
  raise newException(ValueError,"Missing " & key)

for angle in [0'f32,81,180,331]:
  let a=packed.dress(angle)
  let b=loose.dress(angle)
  doAssert a.pieces.len*5<b.pieces.len
  doAssert a.triangles==b.triangles
  for axis in 0..2:
    let x=a.coords(axis)
    let y=b.coords(axis)
    doAssert x.len==y.len
    for i,v in x:doAssert abs(v-y[i])<2e-6

let a=packed.dress(0)
let b=packed.dress(180)
doAssert a.pieces.len==b.pieces.len
for i,p in a.pieces:
  doAssert string(p.id)==string(b.pieces[i].id)
  doAssert p.mesh==b.pieces[i].mesh
proc mark(p:Piece):Vec3=p.toWorld.apply(localPoint(0,0,0)).rawVec3
let down=b.first("/valve0/").mark-a.first("/valve0/").mark
let up=b.first("/valve4/").mark-a.first("/valve4/").mark
doAssert abs(down[1]+0.038)<1e-6 and length(down+up)<1e-6
for key in ["/volute/stock","/manifold/stock","/core/"]:
  doAssert a.first(key).mark==b.first(key).mark
let probe=localPoint(0.1,0,0)
let tip=a.first("/impeller/").toWorld.apply(probe)
doAssert length((tip-b.first("/impeller/").toWorld.apply(probe)).rawVec3)>0.12
template rejects(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught
rejects:discard powerSpec(fins=0)
rejects:discard powerSpec(ports=20)
rejects:discard default(PowerPack).dress(0)
rejects:discard packed.dress(Inf.float32)
var scene:Sculpture
rejects:scene.coolerCore(root(),packed,1,0,0.2)
rejects:scene.coolerCore(root(),packed,1,1,1,NaN.float32)

# Inspect the emitted geometry in unit cartridge space. The centre must
# clear on both sides and each rack must stay in its own depth lane.
proc checkRacks(stock:PowerPack) =
  var starts:array[6,int]
  var previous:array[6,float32]
  for tick in 0..100:
    var frame:Sculpture
    frame.coolerCore(root(),stock,1,1,1,tick.float32/100)
    var low,high:array[6,float32]
    for i in 0..5:low[i]=1
    for part in frame.pieces:
      let id=string(part.id)
      let j=id.find("/rack")
      if j<0:continue
      let i=ord(id[j+5])-ord('0')
      let sign=if i mod 2==0: -1'f32 else:1'f32
      for vertex in part.mesh.vertices:
        let p=part.toWorld.apply(vertex).rawVec3
        let x=p[0]*sign
        let z=p[2]-0.218*(i div 2).float32
        doAssert z in 0.2'f32..0.415'f32
        doAssert x>0 and x<0.35 and abs(p[1])<0.38
        low[i]=min(low[i],x)
        high[i]=max(high[i],x)
    for i in 0..5:
      doAssert low[i]<high[i] and low[i]+1e-6>=previous[i]
      if tick>0 and starts[i]==0 and low[i]>previous[i]+1e-6:starts[i]=tick
      if tick==100:doAssert low[i]>0.21
    previous=low
  doAssert starts[0]>0
  for i in 1..5:doAssert starts[i]>starts[i-1]
  echo "PASS six telescoping racks, first motion at percent ",starts

checkRacks(packed)
checkRacks(buildPowerPack(powerSpec(fins=6),stocks))
checkRacks(buildPowerPack(powerSpec(fins=44),stocks))
echo "PASS batched vs individual geometry, shared meshes, cam phase, stroke, limits"

let shields=buildCassette(12,14,stocks,false)
let separate=buildCassette(12,14,stocks,true)
var positions:array[12,float32]
for i in 0..11: positions[i]=(i-1).float32/9
var closed,opened,looseShields:Sculpture
closed.slideShields(root(),shields,1,1,1,default(array[12,float32]))
opened.slideShields(root(),shields,1,1,1,positions)
looseShields.slideShields(root(),separate,1,1,1,positions)
doAssert opened.triangles==looseShields.triangles
for axis in 0..2:
  let x=opened.coords(axis)
  let y=looseShields.coords(axis)
  for i,v in x:doAssert abs(v-y[i])<2e-6
for i in 0..11:
  let key="/slider" & $i & "/"
  let delta=opened.first(key).mark-closed.first(key).mark
  doAssert abs(delta[1]+0.4*clamp(positions[i],0'f32,1'f32))<1e-6
  for part in opened.pieces:
    if key notin string(part.id):continue
    for vertex in part.mesh.vertices:
      let p=part.toWorld.apply(vertex).rawVec3
      let center=0.94*(i.float32+0.5)/12-0.47
      doAssert abs(p[0]-center)<0.47/12 and abs(p[1])<0.45
      doAssert p[2] in 0.37'f32..1'f32
rejects:opened.slideShields(root(),shields,1,0,1,positions)
positions[0]=NaN
rejects:opened.slideShields(root(),shields,1,1,1,positions)
