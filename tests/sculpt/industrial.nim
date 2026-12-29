import std/math
import sculpt/[industrial, cinema, surface]

template rejects(code:untyped) =
  try:
    code
    doAssert false
  except ValueError:discard

let a=vec3(-0.2,0,0)
let b=vec3(0.2,0,0)
let down=vec3(0,-1,0)
for d in [0.4'f32,0.44,0.575]:
  let hose=serviceHose(a,b,down,d,0.01,0.05)
  doAssert length(hose.hosePoint(0)-a)<1e-6
  doAssert length(hose.hosePoint(1)-b)<1e-6
  doAssert hose.hosePoint(0.5)[1]<=0
  for last in [false,true]:
    let socket=hose.fittingFrame(last)
    let origin=socket.apply(localPoint(0,0,0)).rawVec3
    let ahead=socket.apply(localPoint(0,1,0)).rawVec3
    let tip=hose.hosePoint(if last:0.999 else:0.001)
    doAssert dot(unit(tip-origin),ahead-origin)>0.999
  hose.hoseMesh(19).validate()
  hose.hoseMesh().validate()
rejects:discard serviceHose(a,b,down,0.39,0.01)
rejects:discard serviceHose(a,b,down,0.6,0.01,0.5)
rejects:discard serviceHose(a,b,b-a,0.6,0.01)
rejects:discard serviceHose(a,a,down,0.4,0.01)
rejects:discard serviceHose(a,b,down,0.4,NaN.float32)

let bare=enamel(vec3(0.4,0.3,0.2),0.43,0.32)
for f in [bare.turnedSteel,bare.sandCast,bare.chippedPaint,bare.coachPaint,bare.brushedStock]:
  doAssert f.program.independentOfUV
  var p=ShadingPoint(local:localPoint(0.481,0.3,0.02),pixelSpan:0.0005)
  var r=SurfaceResponse(dye:f.base,roughness:f.roughness,metal:f.metal)
  var other=r
  f.shader(p,r)
  p.position=worldPoint(-3,12,50)
  f.shader(p,other)
  doAssert r.dye==other.dye and r.roughness==other.roughness
  doAssert r.dye!=f.base and r.roughness in 0'f32..1'f32

# Grazing lamp reflections must disappear at the same chips that expose
# metal. Sample the entire panel so this also catches a dead damage mask.
let panel=enamel(vec3(0.25,0.016,0.009),0.19,0.21,coat=0.95,coatRoughness=0.11).coachPaint
var edgeChips,fieldChips:int
for i in 0..<512:
  for rim in [false,true]:
    let p=ShadingPoint(local:localPoint(i.float32/512-0.5,if rim:0.499'f32 else:0.1'f32,0.5))
    var r=SurfaceResponse(dye:panel.base,roughness:panel.roughness,metal:panel.metal,
      coat:panel.coat,coatRoughness:panel.coatRoughness)
    panel.shader(p,r)
    doAssert r.coat in 0'f32..panel.coat and r.coatRoughness in 0.055'f32..0.32'f32
    if r.metal>0.75:
      doAssert r.coat==0 and r.dye[1]>0.3
      if rim:inc edgeChips
      else:inc fieldChips
doAssert edgeChips>fieldChips*3 and edgeChips in 10..300
rejects:discard panel.brushedStock

var rig:Sculpture
let pose=moveBy(0,0,2)
rig.stripSoftbox(root(),"work",pose,1,2,vec3(1,2,3),3,0.08)
doAssert rig.pieces.len==3
doAssert abs(rig.pieces[0].toWorld.translationPart[0]+0.36)<1e-6
rejects:rig.stripSoftbox(root(),"bad",pose,0.2,2,vec3(1,2,3),3,0.11)
rig.stampNumber(root(),82,0.015,bare)
doAssert rig.pieces.len==15
doAssert stopRecoil(-0.1,4,12)==0 and stopRecoil(0,4,12)==0
doAssert stopRecoil(0.0625,4,12)>0 and stopRecoil(0.1875,4,12)<0
doAssert abs(stopRecoil(1,4.2,12))<0.00001
echo "PASS hose seats, material anchoring, strip lighting, instrument strokes and stop recoil"

# A hydraulic stroke must carry velocity into its seat. Reversal belongs
# to the mounting, while the driven piece stays still.
const fastRam=ramStroke(seconds(1),seconds(1.25),0.2)
const slowRam=ramStroke(seconds(0.75),seconds(1.25),0.2)
static:
  doAssert not compiles(block:
    const bad=ramStroke(seconds(2),seconds(1))
    discard bad)
rejects:discard ramStroke(seconds(0),seconds(1),0)
rejects:discard ramStroke(seconds(0),seconds(1),1.1)
doAssert fastRam.ramTravel(seconds(0))==0
doAssert fastRam.ramTravel(seconds(1.25))==1
doAssert fastRam.ramTravel(seconds(9))==1
doAssert fastRam.ramTravel(seconds(1.01))<0.01
doAssert abs(fastRam.ramTravel(seconds(1.05))-1'f32/9)<1e-5
doAssert 1-fastRam.ramTravel(seconds(1.24))>0.044
doAssert fastRam.seatKick(seconds(1.24),4,8)==0
let hit=seconds(1.31)
doAssert fastRam.seatKick(hit,4,8)>0
doAssert fastRam.seatKick(seconds(1.43),4,8)<0
doAssert abs(fastRam.seatKick(hit,4,8)-2*slowRam.seatKick(hit,4,8))<1e-6
doAssert fastRam.ramSeated(seconds(0.8),seconds(1.25))
doAssert not fastRam.ramSeated(seconds(1.25),seconds(2))
echo "PASS powered ram, hard seat and velocity-dependent mount recoil"
