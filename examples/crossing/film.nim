import std/[os,strutils]
import ./[avenue,coverage]
import sculpt/clearance
import sculpt/[compose,finalrender]
import ../breakwater/[machine,loose_sand]
import ./stunt
if paramCount()<4:quit "film TRUCK.json GT.json DIR inspect|film FIRST PAST|scout FRAME..."
let rig=machine.machine.readRigid(paramStr(1)).onSand()
let gt=apexRig.readRigid(paramStr(2))
var gp=apexGrounding()
gp.setApproach(proc(t:Tick):Vec3=vec3(0,0,0))
gp.weightEvents.setLen(0)
let shader=urbanGlsl & smoke()
let street=staticSet(a):a=city()
proc mark(view:CityView,eye:bool):PointTrack =
  result=proc(t:Tick):Point[World]=
    let cam=view.frameAt(t,rig)
    if eye:cam.eye else:cam.aim

proc make():Edit =
  let lookDev=avenueDay()
  let litter=rig.streetDebris()
  let movie=composeScene("Crossing"):
    look lookDev
    layer:
      let sample=timeline.actionAt(ctx.tick)
      let s=int64(sample.source).float32/48000
      let shot=sample.angle
      if shot==flyover:
        let c=shot.frameAt(ctx.tick,rig)
        ex.photograph(lens(c.mm,24,6.3),metres(length((c.eye-c.aim).rawVec3)))
      ex.art.camera.farM=820
      ex.art.placeSet(street)
      ex.art.scrape(s)
      ex.art.slipstream(litter,s)
      if shot!=sprint:ex.art.truck(rig,s)
      if shot in {sprint,challenge,flyover}:ex.art.sportsCar(gt,gp,s)
  for span in timeline.shotRanges:
    let shot=span.angle
    let start=timeline.actionTick(span.first.frame)
    movie.stage.addShot($shot,start,mark(shot,true),mark(shot,false),
      mm=shot.frameAt(start,rig).mm,gateMm=24,stop=6.3)
  movie.compileEdit()

proc inspectRide() =
  # Include the dressed tire meshes and splitter, not just the axle frames.
  for i in [0,40,80,270,288,420,421,422,423,424,426,432,444,457,466]:
    let s=i.float32/24
    var a:Sculpture
    a.sportsCar(gt,gp,s)
    var tires=0
    var low=99'f32
    var high= -99'f32
    var lip=99'f32
    for p in a.pieces:
      let id=p.id.string
      let wheel=id.endsWith("/spin/tire")
      if not wheel and not id.endsWith("/front_splitter"):continue
      var y=99'f32
      for v in p.mesh.vertices:y=min(y,p.toWorld.apply(v).rawVec3[1])
      if wheel:
        inc tires
        low=min(low,y)
        high=max(high,y)
      else:lip=min(lip,y)
    doAssert tires==4 and low>= -0.001 and high<0.001
    doAssert lip>0 and lip<1
    echo "road ",s," tires ",tires," range ",low," ",high," splitter ",lip

proc inspect() =
  inspectRide()
  var n=0
  for i in 2*(chase.launch.frame-12)..2*(chase.miss.frame+12):
    let s=timeline.sourceSeconds(Tick(int64(timeline.actionTick(i)) div 2))
    var a:Sculpture
    a.truck(rig,s)
    let boundary=a.pieces.len
    a.sportsCar(gt,gp,s)
    var top=0'f32
    var bottom=99'f32
    for j,p in a.pieces:
      if j<boundary and "/claw/" notin p.id.string:continue
      for v in p.mesh.vertices:
        let y=p.toWorld.apply(v).rawVec3[1]
        if j<boundary:top=max(top,y)
        else:bottom=min(bottom,y)
    block:
      let hits=a.assemblyCrossings(proc(id:string):string =
        if "apex/" in id:"gt" else:"truck")
      if hits.len>0:
        echo "hit ",i," ",hits[0].pieceA," ",hits[0].pieceB
        inc n
    if i mod 4==0:echo s," GT underside ",bottom," claw ",top
  echo "crossings ",n
  doAssert n==0
let dir=paramStr(3)
let device="7900 XTX"
let mode=paramStr(4)
if mode=="inspect":inspect()
else:
  let edit=make()
  if mode=="film":
    let first=paramStr(5).parseInt
    let past=paramStr(6).parseInt
    if first<0 or first>=past or past>timeline.actionEnd.frame:quit "Shot range outside edit"
    edit.renderGpuFinal(dir/mode,first,past,device,
      take(840,10,12,height=360).finalRender,extraMaterialGlsl=shader,
      shaderBindings= @[pavement,pane,crownDye],pipeline=true,overlap=true)
  elif mode=="scout":
    for i in 5..paramCount():
      let f=paramStr(i).parseInt
      @[edit.compositionAt(timeline.actionTick(f))].renderGpuSurvey(dir/mode/align($f,4,'0'),f,device,
        take(350,4,12,height=150).finalRender,extraMaterialGlsl=shader,shaderBindings= @[pavement,pane,crownDye])
  else:quit "Expected inspect, film or scout"
