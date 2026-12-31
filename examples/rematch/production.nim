## Everything a finished fight needs once its takes, cameras and edit exist: broken road,
## crushed cars, scrap, sparks, dust, light, motion blur, and the passes that check and
## render it. Include it, do not import it: it reads the film's own `m`, `timeline`,
## `traffic` and `cameraAtSource`. The film declares these first.
##   title      what the composition is called
##   solved     the second from which the solver has both machines
##   marks      adds contacts and road loads for motion the solver never saw
##   wakes      releases dust for the same
##   glints     whether a shot may be lit by the glass tower without seeing the panel
##   setPieces  optional: draws what the film moves itself, such as a torn-up slab of road
##   severed    optional: which of the big one's legs have come off by a second
##   lighting, keyed, aired, streetShader, dressed, soiled, graded, lensed
##              optional: a film's own sun, key light, air, asphalt, dirt and lens. Left out,
##              it is Rematch's dusk
##   settling   optional: how thick and how lasting dust raised at a second is, 1 and 1 if left out
##   solid      optional: true keeps every machine and car out of the road, and lets the heavy
##              one break it wherever his armour presses in. Check with `floor`
##   drawCars   optional: draws the film's own traffic, given the broken road. Left out, the
##              film has a `traffic` array of standing sedans
##   seams      who to check for limbs that jump, and between which seconds
# ---------------------------------------------------------- What the takes broke
var hits:seq[Flash]      # Every contact, on the fight clock.
var loads:seq[RoadLoad]
when not declared(drawCars):
  var crushed:array[traffic.len,seq[Dent]]
for i,c in m.cuts:
  let last=m.past(i)
  for f in c.take.flashes:
    if c.start+f.t<last:
      hits.add f
      hits[^1].t+=c.start
  for l in c.take.gouged(c.start,spare=c.spared):
    if l.start<last:loads.add l
  when not declared(drawCars):
    for k,car in traffic:
      for d in c.take.dents(car.name):
        if c.start+d.first<last:
          crushed[k].add d
          crushed[k][^1].first+=c.start
          crushed[k][^1].last+=c.start
marks(hits,loads) # What happened before the solver had them.
when not declared(solid):
  const solid=false
proc fighter(t:float32):auto =
  result=m.crew.big
  when declared(severed):result.severed=severed(t)
proc broken():Pavement =
  result=breakRoad(arena[0],arena[1],loads)
  when solid:
    # Measured off the drawn machine, once for each set of takes.
    let store=dir/"pressed.json"
    var fresh=fileExists(store)
    for f in walkFiles(dir/"takes"/"*.json"):
      if fresh and getLastModificationTime(f)>getLastModificationTime(store):fresh=false
    var holes:seq[RoadLoad]
    if fresh:holes=store.readFile.parseJson.to(seq[RoadLoad])
    else:
      holes=pressed(proc(t:float32):Sculpture=result.emit(fighter(t),m.pose(false,t)),0,
        timeline.actionEnd.source.float32/24,result,bears)
      store.writeFile $(%holes)
    echo &"{holes.len} holes pressed by armour"
    # Kept out of `loads`, which also raise the dust.
    result=breakRoad(arena[0],arena[1],loads & holes)
let road=broken()
echo &"{hits.len} contacts, {loads.len} road loads, {road.plates.len} plates, {road.crumbs.len} crumbs"

let
  raw=enamel(vec3(0.30,0.29,0.28),0.85,0.42)
  redScrap=enamel(vec3(0.42,0.035,0.02),0.35,0.34)
  blueScrap=enamel(hexColor("#174B86"),0.4,0.32)
  glint=enamel(vec3(0.55,0.62,0.64),0.2,0.08)
  paints=[enamel(hexColor("#ed9c18"),0.19,0.24,coat=0.58),enamel(hexColor("#bac0c0"),0.21,0.23,coat=0.68),
    enamel(hexColor("#203044"),0.39,0.22,coat=0.76),enamel(hexColor("#706b64"),0.65,0.2,coat=0.5),
    enamel(hexColor("#7c1f1a"),0.3,0.24,coat=0.7)]
  trims=[enamel(hexColor("#243947"),0.69,0.085,coat=0.83),enamel(hexColor("#191e24"),0.31,0.48),
    enamel(hexColor("#475462"),0.76,0.28),enamel(hexColor("#d7d5c7"),0.04,0.47),
    enamel(vec3(0.30,0.02,0.01),glow=vec3(0.5,0.02,0.01)),enamel(hexColor("#141414"),0.01,0.76),
    enamel(hexColor("#a6abb1"),0.69,0.29),enamel(hexColor("#c6bca6"),0.18,0.51)]
  unitBox=blockMesh()

when declared(drawCars):
  proc emitCars(a:var Sculpture,t:float32)=a.drawCars(t,road)
else:
  type Panel=tuple[trim:SedanTrim,mesh:Mesh,at:Pose]
  proc carKit(taxi:bool):seq[Panel] =
    var kit:seq[Panel]
    sedanParts(moveBy(0,-0.52,0),taxi,unitBox,proc(trim:SedanTrim,shape:Mesh,at:Pose,w,h,d:float32) =
      var s=Mesh(normals:shape.normals,uv:shape.uv,triangles:shape.triangles)
      for v in shape.vertices:
        let p=v.rawVec3
        s.vertices.add localPoint(p[0]*w,p[1]*h,p[2]*d)
      kit.add (trim,(if trim in {SedanTrim.body,SedanTrim.glass}:s.finely(0.24) else:s),at))
    kit
  let kits=[carKit(false),carKit(true)]

  proc emitCars(a:var Sculpture,t:float32) =
    let i=m.cutAt(t)
    let c=m.cuts[i]
    for k,car in traffic:
      let at=c.take.bodyAt(car.name,clamp(t-c.start,0'f32,c.take.seconds))
      let site=root().child(car.name,at)
      let first=a.pieces.len
      let burst=crushed[k].len>0 and t>crushed[k][0].first+0.05
      for j,p in kits[ord(car.paint==0)]:
        if p.trim==SedanTrim.glass and burst and crushed[k].len>1:continue # The glass is on the road.
        let stock=if p.trim==SedanTrim.body:paints[car.paint] else:trims[ord(p.trim)-1]
        let mesh=p.mesh.crumple(p.at,crushed[k],t,uint32(k+1))
        if mesh.triangles.len>0:a.put(site,"p" & $j,mesh,stock,p.at)
      if burst:
        let s=crushed[k][0]
        let from0=c.take.bodyAt(car.name,clamp(s.first-c.start,0'f32,c.take.seconds)).point(s.at)
        let shards=scrapBurst(from0+vec3(0,0.4,0),vec3(0,1,0),t-s.first,130,uint32(k+40),5.5,0.09,grit=0.1)
        if shards!=nil:a.put(root(),"glass." & $k,shards,glint,moveBy(0,0,0))
      when solid:a.keepAbove(first,road,t,proc(id:string):Bearer=
        (if id.startsWith("/car."):Bearer(part:"car") else:Bearer()),give=0.02)

func steel(name:string):bool=name.len>3 and name[2]=='.'
let fire=hits.sparksFrom(0.02)
echo &"{fire.flights.len} sparks"
const brightness=15000'f32
# The finished picture is twice this, both ways. A film sets its own in its config.nims.
# `fullSlices` caps the shutter slices a fast frame may take: too few and its blur shows stripes.
const fullWide {.intdefine.}=840
const fullHigh {.intdefine.}=360
const fullSlices {.intdefine.}=12
# `fullStep` is how far something may move between two slices, in tenths of a pixel.
const fullStep {.intdefine.}=30
let stepPixels=when defined(sculptDevelopment):getEnv("STEP",$fullStep).parseFloat.float32/10 else:fullStep.float32/10
proc emitScrap(a:var Sculpture,t:float32) =
  for i,h in hits:
    let age=t-h.t
    if age<=0 or age>30 or h.energy<=1.2e5 or not (h.a.steel and h.b.steel):continue
    let power=sqrt(h.energy/1e4)
    let n=clamp(int(power*0.9),3,30)
    for j,who in [h.a,h.b]:
      let mesh=scrapBurst(h.at,Vec3(h.normal)*(if j==0:1'f32 else: -1'f32)+vec3(0,0.3,0),age,n,uint32(i*3+j),
        clamp(2+power*0.55,4,15),clamp(0.1+power*0.012,0.12,0.42))
      if mesh!=nil:
        a.put(root(),"scrap" & $i & $j,mesh,(if (i+j) mod 3==0:raw elif who.startsWith("bw"):redScrap else:blueScrap),moveBy(0,0,0))

let stock=roadStock(roadTop)
let works=road.roadWorks
when not declared(lighting):
  proc lighting():SceneLook=duskAvenue()
when not declared(keyed):
  proc keyed(a:var Sculpture,m:Bout,view:FightView,t:float32)=a.towerGlint()
when not declared(aired):
  proc aired(w:DustWake):string=
    w.dustGlsl(0.0024,ceiling=46).replace("1.11,.711,.346","1.02,.60,.36").replace("1.23,1.01,.78","1.28,.74,.42")
when not declared(streetShader):
  const streetShader=urbanGlsl
when not declared(dressed):
  proc dressed(a:var Sculpture)=discard
when not declared(kerbside):
  const kerbside=true ## The district's own parked cars.
let street=staticSet(a):
  a=city(arena,parked=kerbside)
  a.dressed

when not declared(settling):
  func settling(t:float32):tuple[thick,lasting:float32]=(1'f32,1'f32)
proc dust():string =
  ## Clouds where the road gave way, thickest where most of it did.
  var w=dustWake(vec3(0.7,0,0.55))
  var big:seq[RoadLoad]
  for l in loads:
    if l.depth>0.13 and l.start>solved:big.add l
  # The deepest first, so the budget goes to the blows.
  big.sort(proc(a,b:RoadLoad):int=cmp(b.depth*b.radius,a.depth*a.radius))
  var used=0
  w.wakes
  for l in big:
    let long=hypot(l.to[0]-l.at[0],l.to[1]-l.at[1])
    if used>=46:break
    let size=min(1'f32,l.depth*2.2)
    let way=vec3(l.to[0]-l.at[0],0,l.to[1]-l.at[1])*(if long>0.3:1.2'f32/max(l.stop-l.start,0.05) else:0'f32)
    let calm=settling(l.start)
    w.release dustCue(vec3((l.at[0]+l.to[0])/2,0.1,(l.at[1]+l.to[1])/2),way*0.35+vec3(0.4,0,0.3),
      timeline.screenSeconds(min(l.start,timeline.actionEnd.source.float32/24)),(2.6+2.6*size)*calm.lasting,l.radius*(1.0+1.2*size),0.8+1.7*size,(1.0+1.3*size)*calm.thick)
    inc used
  # Paint, rust and old road dirt jump off the armour where it is hit.
  var puffs=0
  for h in hits:
    if h.energy<4.5e4 or not (h.a.steel and h.b.steel) or puffs>=18:continue
    let size=clamp(pow(h.energy/2e5,0.4),0.5,1.6)
    w.release dustCue(h.at-vec3(0,0.3,0),unit(Vec3(h.slip)+vec3(0,0.4,0.01))*2.2,timeline.screenSeconds(h.t),
      1.1+0.5*size,1.0*size,0.9*size,0.75*size)
    inc puffs
  w.aired

proc stagePlayers(a:var Sculpture,t:float32) =
  let big=a.pieces.len
  a.emit(fighter(t),m.pose(false,t))
  a.rattle(m,false,big,t)
  let car=a.pieces.len
  a.emit(m.crew.car,m.pose(true,t),m.drive(t))
  if m.drive(t).live>=1:a.rattle(m,true,car,t)
  when solid:a.keepAbove(big,road,t,bears)
  when declared(soiled):a.soiled(big)
  when declared(battered):a.battered(big,car,m,t)

proc cue(view:FightView,tick:Tick):CameraCue =
  let t=timeline.shutterTick(tick)
  view.cameraAtSource(timeline.sourceSeconds(t),int64(t).float32/48000,m,hits)

proc probe(tick:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
  ## What moves in the picture: every body in frame, and the street far behind.
  let c=timeline.actionAt(timeline.shutterTick(tick)).angle.cue(tick)
  let t=timeline.sourceSeconds(timeline.shutterTick(tick))
  let ahead=unit(c.aim-c.eye)
  # The background as this frame's own tick sees it, so a camera move slides it.
  let own=timeline.actionTick(int((int64(tick)+1000) div 2000))
  let level=timeline.actionAt(own).angle.cue(own)
  let far=level.eye+unit(level.aim-level.eye)*400'f32
  var shot=composeShot(tick,worldPoint(c.eye[0],c.eye[1],c.eye[2]),worldPoint(c.aim[0],c.aim[1],c.aim[2]),degrees(30))
  shot.photograph(lens(c.mm,24,4),metres(length(c.eye-c.aim)))
  result.camera=shot.art.camera
  result.marks= @[worldPoint(far[0],far[1],far[2])]
  func middle(h:array[8,Vec3]):Vec3 =
    for corner in h:result=result+corner*0.125'f32
  # Whether a body counts is settled once, at the frame's own moment. Asked again at each end
  # of the exposure, one on the edge of the picture leaps to the horizon and back, and a calm
  # frame is given every slice there is.
  let now=timeline.sourceSeconds(own)
  let front=unit(level.aim-level.eye)
  for gt in [false,true]:
    let there=m.hulls(gt,now)
    let car=gt and m.drive(now).live<0.5
    for i,h in m.hulls(gt,t):
      let q=there[i].middle
      var p=h.middle
      if car or dot(unit(q-level.eye),front)<=0.87 or length(q-level.eye)<=1.2 or dot(p-c.eye,ahead)<0.3:p=far
      result.marks.add worldPoint(p[0],p[1],p[2])

proc lensAt(tick:Tick):Exposure =
  let c=timeline.actionAt(timeline.shutterTick(tick)).angle.cue(tick)
  result=composeShot(tick,worldPoint(c.eye[0],c.eye[1],c.eye[2]),worldPoint(c.aim[0],c.aim[1],c.aim[2]),degrees(30))
  result.photograph(lens(c.mm,24,4),metres(length(c.eye-c.aim)))
let trails:LinearOverlay=proc(image:var Image,frame:int,open,close:Tick) =
  ## Sparks, drawn through the lens as it moves while the shutter is open.
  var eyes:seq[SparkEye]
  let own=timeline.actionTick(frame)
  let shot=timeline.actionAt(own).angle
  var glass:Exposure
  for k in 0..8:
    let tick=Tick(int64(open)+(int64(close)-int64(open))*int64(k) div 8)
    # The ends of an exposure can fall over a cut. Stay in this shot.
    if int64(tick)<0 or timeline.actionAt(timeline.shutterTick(tick)).angle!=shot:continue
    let seen=lensAt(tick)
    if k<=4:glass=seen
    let t=timeline.sourceSeconds(timeline.shutterTick(tick))
    if eyes.len==0 or t>eyes[^1].t:eyes.add (t,seen.art.camera)
  if eyes.len>1:image.streaks(fire,eyes,brightness,glass.light.focus,glass.light.aperture)
  when declared(lensed):image.lensed

when not declared(setPieces):
  proc setPieces(a:var Sculpture,t:float32)=discard
proc make():Edit =
  proc track(view:FightView,eye:bool):PointTrack =
    result=proc(t:Tick):Point[World]=
      let c=view.cue(t)
      let p=if eye:c.eye else:c.aim
      worldPoint(p[0],p[1],p[2])
  let light=lighting()
  let movie=composeScene(title):
    look light
    layer:
      let sample=timeline.actionAt(timeline.shutterTick(ctx.tick))
      let t=int64(sample.source).float32/48000
      let c=sample.angle.cue(ctx.tick)
      ex.photograph(lens(c.mm,24,4),metres(length(c.eye-c.aim)))
      ex.art.camera.farM=820
      ex.art.placeSet(street)
      when declared(graded):ex.light.graded
      if sample.angle.glints:ex.art.keyed(m,sample.angle,t)
      ex.art.stagePlayers(t)
      ex.art.emitCars(t)
      ex.art.emitScrap(t)
      ex.art.sparkLight(fire,t,brightness)
      ex.art.emit(works,t,stock)
      ex.art.setPieces(t)
  for span in timeline.shotRanges:
    let start=timeline.actionTick(span.first.frame)
    movie.stage.addShot($span.angle,start,track(span.angle,true),track(span.angle,false),
      mm=span.angle.cue(start).mm,gateMm=24,stop=4)
  movie.compileEdit()

let shader=streetShader.wreckGlsl(4) & dust()
let bindings= @[pavement,pane,crownDye,rubbleDye,dustedDye,strewnDye]
const overlayId=when declared(lensed):"sparks-lens-1" else:"sparks-1"
let device=getEnv("SCULPT_CARD","7900 XTX") ## frames.py deals the shots out over every card named here.
template settings(w,samples,h,blur:int):untyped =
  take(w,max(1,(samples+blur-1) div blur),12,slices=blur,shutter=degrees(172),height=h).finalRender
case paramStr(4)
of "read":
  # What each shot shows of the fight, before anything is rendered.
  for r in timeline.shotRanges:
    var shot:seq[Seen]
    for i in r.first.frame..<r.past.frame:
      let t=timeline.sourceSeconds(timeline.actionTick(i))
      let c=r.angle.cameraAtSource(t,i.float32/24,m,hits)
      shot.add Seen(view:c,bodies:[m.hulls(false,t),(if m.drive(t).live<0.5: @[] else:m.hulls(true,t))]) # A car until it unfolds.
    let q=shot.readFight(840/360)
    echo &"{$r.angle:10}{q.frames:4} frames  size {q.fill[0]:.2f} {q.fill[1]:.2f}  pace {q.pace*100:.1f}%  rush {q.rush*100:.0f}%  sweep {q.sweep*100:.0f}%  tangle {q.tangle*100:.0f}%  out {q.off*100:.0f}%  contrast {q.contrast:.0f}"
    # A camera that jumps while the shutter is open leaves two pictures on one frame.
    for i in r.first.frame..<r.past.frame:
      var was:CameraCue
      var step=0'f32
      for k in -6..6:
        let c=r.angle.cue(Tick(int64(timeline.actionTick(i))+int64(k*77)))
        if k> -6:step=max(step,length(unit(c.aim-c.eye)-unit(was.aim-was.eye))*c.mm/24)
        was=c
      if step>0.04:echo &"          frame {i}: the camera jumps {step*100:.0f}% of the frame inside one exposure"
    for n in q.notes:echo "          ",n
  # A body that teleports smears one frame, and stills never show it.
  for (who,gt,first,past) in seams:
    for p in pops(proc(t:float32):seq[array[8,Vec3]]=m.hulls(gt,t),first,past):
      echo &"{who}: {Limb(p.body)} jumps {p.metres:.2f} m at {p.t:.3f} s"
of "preflight":
  # Validate every moving mesh on every frame before the GPU sees one.
  for i in countup(paramStr(5).parseInt,timeline.actionEnd.frame-1,paramStr(6).parseInt):
    let t=timeline.sourceSeconds(timeline.actionTick(i))
    var a:Sculpture
    a.emitScrap(t)
    a.emitCars(t)
    a.emit(works,t,stock)
    a.setPieces(t)
    for p in a.pieces:
      try:p.mesh.validate()
      except ValueError as e:quit &"Frame {i}, {p.id.string}: {e.msg}"
of "floor":
  # Every point of whatever moves, against the road as it is broken at that moment. A fist
  # in its own crater is fine; a plate under the bottom of it is not. One row for each piece
  # and frame that is under by more than 3 cm.
  for i in countup(paramStr(5).parseInt,timeline.actionEnd.frame-1,paramStr(6).parseInt):
    let t=timeline.sourceSeconds(timeline.actionTick(i))
    var a:Sculpture
    when solid: # How far each part had to go up, which should never be sudden.
      var bare:Sculpture
      bare.emit(fighter(t),m.pose(false,t))
      bare.emit(m.crew.car,m.pose(true,t),m.drive(t))
      for (part,up) in bare.keepAbove(0,road,t,bears):echo &"up\t{i}\t{t:.3f}\t{part}\t{up:.3f}"
    a.stagePlayers(t)
    a.emitCars(t)
    a.emitScrap(t)
    a.setPieces(t)
    for p in a.pieces:
      var deep,crater=0'f32
      var at:Vec3
      var under=0
      for v in p.mesh.vertices:
        let q=p.toWorld.apply(v).rawVec3
        if q[1]> -0.03:continue
        let floor=min(0'f32,road.heightAt(q[0],q[2],t))
        if floor-q[1]>0.03:inc under
        if floor-q[1]>deep:(deep,crater,at)=(floor-q[1],-floor,q)
      if deep>0.03:
        echo &"under\t{i}\t{t:.3f}\t{p.id.string}\t{deep:.3f}\t{crater:.3f}\t{under}\t{p.mesh.vertices.len}\t{at[0]:.2f}\t{at[1]:.2f}\t{at[2]:.2f}"
of "cost":
  # What one pass costs before the card sees it, a part at a time. A first pass warms the
  # caches, and the next ones are a shutter slice apart, as in a render. cost FRAME [PART PASSES]
  let first=paramStr(5).parseInt
  let only=if paramCount()>5:paramStr(6) else:""
  let passes=if paramCount()>6:paramStr(7).parseInt else:6
  type Stage=tuple[name:string,emit:proc(a:var Sculpture,t:float32)]
  let stages:seq[Stage]= @[
    ("big one",proc(a:var Sculpture,t:float32)=a.emit(fighter(t),m.pose(false,t))),
    ("small one",proc(a:var Sculpture,t:float32)=a.emit(m.crew.car,m.pose(true,t),m.drive(t))),
    ("both, finished",proc(a:var Sculpture,t:float32)=a.stagePlayers(t)),
    ("cars",proc(a:var Sculpture,t:float32)=a.emitCars(t)),
    ("scrap",proc(a:var Sculpture,t:float32)=a.emitScrap(t)),
    ("spark light",proc(a:var Sculpture,t:float32)=a.sparkLight(fire,t,brightness)),
    ("road",proc(a:var Sculpture,t:float32)=a.emit(works,t,stock))]
  for q in stages:
    if only.len>0 and q.name!=only:continue
    var took:seq[float]
    var (pieces,triangles)=(0,0)
    var before=0
    proc held():int=(if fileExists("/proc/self/statm"):readFile("/proc/self/statm").splitWhitespace[1].parseInt*4096 else:0)
    for k in 0..passes:
      if k==passes div 2:before=held()
      let t=timeline.sourceSeconds(timeline.actionTick(first))+(k mod 7).float32/24/2/6
      var a:Sculpture
      let start=cpuTime()
      q.emit(a,t)
      took.add (cpuTime()-start)*1000
      pieces=a.pieces.len
      triangles=0
      for p in a.pieces:triangles+=p.mesh.triangles.len
    echo &"{q.name:15} {took[1..^1].sum/passes.float:7.1f} ms  first {took[0]:7.1f}  {pieces:5} pieces {triangles:8} triangles  grew {(held()-before).float/1e6/(passes-passes div 2).float:6.2f} MB a pass"
of "slices":
  # How many shutter slices each shot will ask for, before anything is rendered.
  let cfg=settings(fullWide,16,fullHigh,2).settings
  for r in timeline.shotRanges:
    var n:seq[int]
    for i in r.first.frame..<r.past.frame:n.add cfg.adaptShutter(i,probe,stepPixels,fullSlices).slices
    echo &"{$r.angle:10} {n.sum/n.len:5.1f} mean  {n}"
of "prints":
  # What a later version compares itself with, for every so many frames. Needs no card. PIECES=1 names what differs.
  var frames:seq[int]
  for i in countup(paramStr(5).parseInt,paramStr(6).parseInt-1,paramStr(7).parseInt):frames.add i
  make().printFrames(frames,settings(fullWide,16,fullHigh,2).followMotion(probe,stepPixels,fullSlices).withOverlay(overlayId,trails),
    extraMaterialGlsl=shader,shaderBindings=bindings,pieces=getEnv("PIECES").len>0)
of "film","draft":
  let first=paramStr(5).parseInt
  let past=paramStr(6).parseInt
  if first<0 or first>=past or past>timeline.actionEnd.frame:quit "Shot range outside edit"
  let final=paramStr(4)!="draft"
  let quality=if final:settings(fullWide,16,fullHigh,2).followMotion(probe,stepPixels,fullSlices).withOverlay(overlayId,trails) else:settings(350,4,150,1).withOverlay(overlayId,trails)
  # EARLIER lists frame folders of older versions. Their unchanged shots are not rendered again.
  make().renderGpuFinal(dir/paramStr(4),first,past,device,quality.reusing(getEnv("EARLIER").split(PathSep)),extraMaterialGlsl=shader,
    shaderBindings=bindings,pipeline=true,resume=getEnv("RESUME").len>0)
of "scout":
  let edit=make()
  for i in 5..paramCount():
    let f=paramStr(i).parseInt
    @[edit.compositionAt(timeline.actionTick(f))].renderGpuSurvey(dir/"scout"/align($f,4,'0'),f,device,
      settings(if getEnv("BIG")=="":350 else:840,(if getEnv("BIG")=="":4 else:16),if getEnv("BIG")=="":150 else:360,1).withOverlay(overlayId,trails),extraMaterialGlsl=shader,shaderBindings=bindings)
else:quit "Expected preflight, floor, prints, draft, film or scout"
