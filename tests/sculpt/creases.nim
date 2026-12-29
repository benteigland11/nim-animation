import std/strutils
import sculpt/[skinfinish,living,cinema]
import sculpt/trace as tracer
import ../../examples/outskirts/binding

const
  width = 0.001'f32
  x = vec3(1,0,0)
  y = vec3(0,1,0)
  # One patch shortens 20% horizontally and extends 10% vertically.
  load = StrainMetric(diagonal:vec3(-0.36,0.21,0))

static:
  doAssert not compiles(block:
    discard restRelief(x,0):
      crease "missing metric",width,1: rest[0])
  doAssert not compiles(block:
    discard restRelief(x,0):
      crease "invalid",-width,1,load: rest[0])
  doAssert not compiles(block:
    discard restRelief(x,0):
      band "same",width,1: rest[1]
      crease "same",width,1,load: rest[0])
  doAssert not compiles(block:
    discard restRelief(x,0):
      band "scalar strain",width,1,0.3: rest[1])

block profile:
  func line(d:float32,span=0'f32):ReliefSample =
    restRelief(vec3(d,0,0),span):
      crease "fold",width,1,load: rest[0]
  doAssert line(0).height<0 and line(width*2).height>0
  doAssert line(0,2*width)==default(ReliefSample)
  doAssert creaseResponse(load,0,y,width)==default(ReliefSample)
  doAssert creaseResponse(default(StrainMetric),0,x,width)==default(ReliefSample)
  doAssert reliefGain(load,x)>1 and reliefGain(load,y)<1
  doAssert reliefGain(load,vec3(0,0,0))==1
  let bands=restRelief(vec3(width,width,0),0):
    band "gather",width,1,load: rest[0]
    band "ease",width,1,load: rest[1]
  doAssert length(bands.slope+vec3(reliefGain(load,x),reliefGain(load,y),0))<1e-5
  var area=0.0
  for i in -160..160:
    let d=width*float32(i)/20
    let generated=line(d)
    let direct=creaseResponse(load,d,x,width)
    doAssert abs(generated.height-direct.height)<1e-8
    doAssert length(generated.slope-direct.slope)<1e-5
    let eps=width/500
    let slope=(line(d-eps).height-line(d+eps).height)/(2*eps)
    doAssert abs(slope-generated.slope[0])<0.0002
    area+=float64(generated.height/width)/20
  doAssert abs(area)<1e-5
  echo "PASS declaration checks, tension, balanced profile and analytic slopes"

block channel:
  var s=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
  let first=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,v-0.5,-1))
  let tile=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,v-0.5,0))
  for uv in tile.uv:
    tile.varying.add vec3(uv[0],uv[1],1)
  first.bindMetrics(tile)
  for metric in tile.metrics:doAssert metric==default(StrainMetric)
  for i,uv in tile.uv:
    tile.metrics[i]=StrainMetric(diagonal:vec3(uv[0],uv[1],0))
  s.art.put(root(),"back",first,enamel(x,0,1))
  s.art.put(root(),"patch",tile,enamel(y,0,1))
  for instances in [false,true]:
    var w=if instances:tracer.buildInstanced(s.art) else:tracer.build(s.art)
    defer:w.close()
    let h=trace(addr w,vec3(0.1,0.2,1),vec3(0,0,-1),0.00001,3)
    doAssert h.piece==1 and length(h.varying-vec3(0.6,0.7,1))<1e-5
    doAssert length(h.metricAt(tile).diagonal-vec3(0.6,0.7,0))<1e-5
  tile.metrics.setLen(1)
  try:
    tile.validate()
    doAssert false
  except ValueError:discard
  tile.triangles.setLen(1)
  try:
    first.bindMetrics(tile)
    doAssert false
  except ValueError:discard
  echo "PASS topology, neutral translation, flat and instanced interpolation"

proc checkBeat(i,frame:int):float32 =
  let scene=recognitionBeat(i,Tick(frame*2000))
  for piece in scene.art.pieces:
    if not piece.id.string.endsWith("/face"):continue
    let m=piece.mesh
    doAssert m.metrics.len==m.vertices.len and m.varying.len==m.metrics.len
    var count=0
    for k,metric in m.metrics:
      let q=m.varying[k]
      let side=piece.anatomy.side[ord(q[0]>piece.anatomy.mouth[0])]
      let arc=side.smileFold(q[1])
      if q[2]<0.045 or abs(abs(q[0])-arc.x)>0.003 or arc.extent notin 0'f32..1'f32:continue
      let sign=if q[0]>0:1'f32 else: -1'f32
      let dy=(side.smileFold(q[1]-width).x-side.smileFold(q[1]+width).x)/(2*width)
      result=max(result,-metric.directionalStrain(vec3(sign,dy,0)))
      inc count
    doAssert count>10
    return
  doAssert false,"Missing head"

for i in [0,1,2,4]:
  let peak=checkBeat(i,23)
  doAssert peak>0.05 and checkBeat(i,0)<0.005 and checkBeat(i,47)<0.005
  doAssert checkBeat(i,23)==peak
  echo "PASS ",labels[i]," smile and release, peak shortening ",peak

