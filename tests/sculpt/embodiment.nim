import sculpt/[cinema,embodiment]
import sculpt/trace as tracer
import ../../examples/outskirts/[recognition,tovin,portlight]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block cues:
  rejected recognize(Tick(0),NaN)
  rejected signal.holdBreath(-0.1)
  rejected signal.suppressFear(1.01)
  let a = signal.respond(Tick(20*2000))
  let b = signal.respond(Tick(30*2000))
  doAssert a.breath==1 and a.breath==b.breath and b.brace>0.7
  doAssert signal.respond(Tick(0))==Reaction()
  doAssert signal.respond(Tick(180000))==Reaction()
  doAssert signal.suppressFear(0).respond(Tick(60000)).brace==0
  doAssert signal.holdBreath(0).respond(Tick(60000)).breath<b.breath
  echo "PASS timed hold, restraint, release and invalid inputs"

proc piece(s:Exposure,name:string):Piece =
  for p in s.art.pieces:
    if p.id.string==name:return p
  raise newException(ValueError,"Missing " & name)

block acting:
  let opening = recognition(Tick(0))
  let held = recognition(Tick(27*2000))
  let intake = recognition(Tick(16*2000))
  let shut = recognition(Tick(11*2000))
  let after = recognition(Tick(47*2000))
  let repeat = recognition(Tick(27*2000))
  let base = opening.piece("/cast/face").mesh
  let posed = held.piece("/cast/face").mesh
  let replay = repeat.piece("/cast/face").mesh
  doAssert posed.vertices==replay.vertices and posed.strain==replay.strain
  doAssert posed.uv==base.uv and posed.varying==base.varying
  doAssert posed.triangles==base.triangles and posed.strain.len==posed.vertices.len
  doAssert posed.vertices!=base.vertices and posed.strain!=base.strain
  let jaw= intake.piece("/cast/mouth/mandible/lower2")
  let upper= intake.piece("/cast/mouth/upper2")
  proc inSkull(s:Exposure,p:Piece):Vec3 =
    let inv = inverse(s.piece("/cast/face").toWorld)
    apply(inv.value,apply(p.toWorld,localPoint(0,0,0))).rawVec3
  doAssert length(intake.inSkull(upper)-opening.inSkull(opening.piece(upper.id.string)))<1e-6
  doAssert intake.inSkull(jaw)[1] < opening.inSkull(opening.piece(jaw.id.string))[1]-0.001
  var moved,count:int
  for k,v in base.vertices:
    if abs(v.x) in 0.031..0.051 and v.y in -0.151 .. -0.125 and v.z>0.058:
      inc count
      if length(posed.vertices[k].rawVec3-v.rawVec3)>0.0002:inc moved
  doAssert count>40 and moved>count div 2
  echo "PASS moving cheek vertices ",moved,"/",count," with fixed maxilla and mobile lower arch"
  for i in 0..1:
    var gap=0'f32
    for d in shut.piece("/cast/eye" & $i).mesh.varying:gap=max(gap,min(d[0],d[1]))
    doAssert gap<0.0005
  proc rise(s:Exposure):float32 = apply(s.piece("/tunic").toWorld,localPoint(0,0,0)).y
  doAssert held.rise>0.005 and after.rise<held.rise
  let original = portlight(Tick(27*2000))
  doAssert held.art.camera==original.art.camera and held.light.exposure==original.light.exposure
  for id in ["/port/beam/source","/port/beam/upper","/window/sky"]:
    doAssert held.piece(id).toWorld==original.piece(id).toWorld
  echo "PASS blink clearance, breath motion, deterministic replay, matched camera and lights"

block strainChannel:
  var s = composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
  let tile = patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,v-0.5,0))
  for uv in tile.uv:
    tile.varying.add vec3(0,0,0.7)
    tile.strain.add vec3(uv[0],uv[1],1)
  s.art.put(root(),"patch",tile,enamel(vec3(1,1,1),0,1))
  for useInstances in [false,true]:
    var w = if useInstances:tracer.buildInstanced(s.art) else:tracer.build(s.art)
    defer:w.close()
    let h = trace(addr w,vec3(0.1,0.2,1),vec3(0,0,-1),0.00001,3)
    doAssert h.piece==0 and length(h.strain-vec3(0.6,0.7,1))<1e-5
    doAssert length(h.varying-vec3(0,0,0.7))<1e-6
  var pt=ShadingPoint(local:localPoint(0.031,-0.127,0.082),normal:Normal[World](vec3(0,0,1)),
    worldToLocal:identity[World,Local](),varying:vec3(0.031,-0.127,0.082))
  var neutral,stretched,compressed:SurfaceResponse
  let color=vec3(0.32,0.16,0.09)
  dermalResponse(color,pt,neutral)
  pt.strain=vec3(0,0.6,1.1)
  dermalResponse(color,pt,stretched)
  pt.strain=vec3(0.6,0,0.9)
  dermalResponse(color,pt,compressed)
  doAssert stretched.roughness<neutral.roughness and neutral.roughness<compressed.roughness
  doAssert stretched.dye[1]>neutral.dye[1] and compressed.dye[1]<neutral.dye[1]
  tile.strain.setLen(1)
  rejected (block:tile.validate();true)
  echo "PASS coexisting pigment and strain on instanced and flat meshes, stretch and compression shading"
