## Render selected frames with settled cloth or bake a continuous take.
import std/[os,strutils,json,math]
import sculpt/[stagecast,cinema]
import world/[outskirts_sets,props,materials,basin_world,lighting]
import ./[morning,call_take]
import ../outskirts/[principals,passage]
import ../outskirts/collection

let
  box=blockMesh(bevel=metres(0.012))
  cream=enamel(vec3(0.46,0.31,0.16),0,0.72)
proc blockAt(a:var Sculpture,base:Mount,id:string,mat:Finish,p,size:Vec3) =
  a.put(base,id,box,mat,translation[Local,Local](p)*stretch(size[0],size[1],size[2]))
proc book(a:var Sculpture,site:Mount,tint:Vec3) =
  let cover=enamel(tint,0.04,0.50)
  a.blockAt(site,"pages",cream,vec3(0,0,0),vec3(0.15,0.044,0.178))
  for side in [-1'f32,1]:
    a.blockAt(site,"cover" & $side,cover,vec3(0,side*0.025,0),vec3(0.16,0.006,0.184))
  for k in [-1'f32,1]:
    a.blockAt(site,"band" & $k,matAgedBrass,vec3(k*0.061,0,-0.098),vec3(0.0024,0.049,0.001))
    a.blockAt(site,"border" & $k,matAgedBrass,vec3(k*0.070,0.028,0),vec3(0.001,0.00015,0.161))
    a.blockAt(site,"rule" & $k,matAgedBrass,vec3(0,0.028,k*0.080),vec3(0.14,0.00015,0.001))
  # A slip at the fore edge, clear of the actor's contact side.
  a.blockAt(site,"tab",matPaperWarm,vec3(-0.039,0.009,0.094),vec3(0.022,0.00035,0.018))
  for j in -3..3:
    a.blockAt(site,"leaves" & $j,matPaperWarm,vec3(0,j.float32*0.005,0),vec3(0.1506,0.00058,0.179))
  a.blockAt(site,"spine",cover,vec3(0,0,-0.092),vec3(0.16,0.055,0.012))

proc orbitStudy(a:var Sculpture,site:Mount) =
  let ink=enamel(vec3(0.046,0.067,0.087),0,0.88)
  for i in 0..3:
    a.blockAt(site,"page" & $i,if i==3:matPaperWarm else:cream,
      vec3(0,0.0004+i.float32*0.0008,0),vec3(0.315,0.0008,0.228))
  let draft=site.child("draft",moveBy(0,0.0033,0))
  for axis in [-1'f32,1]:
    a.blockAt(draft,"rule" & $axis,ink,vec3(0,0,0.104*axis),vec3(0.295,0.00012,0.00075))
  for i in 0..3:
    let radius=0.031+0.017*i.float32
    let ring=sweep(proc(u:float32):Point[Local]=
        localPoint(radius*1.18*cos(u*Turn),0,radius*0.8*sin(u*Turn)),
        proc(u:float32):float32=0.00042,64,5)
    a.put(draft,"orbit" & $i,ring,ink,moveBy(-0.06+0.006*i.float32,0,0)*yaw(radians(0.33*i.float32)))
  for r in scatter(19,572'u32):
    let w=r.draw(0,0.037,0.082)
    a.blockAt(draft,"note" & $r.index,ink,vec3(0.061+w/2,0,0.088-r.index.float32*0.009),
      vec3(w,0.00014,if r.index mod 6==0:0.0025'f32 else:0.00083'f32))

let office=staticSet(a):
  let room=root().child("office",identity[Local,Local]())
  a.addReadingRoom(room,0.57)
  for i in 0..1:
    let side=2*i.float32-1
    let face=yaw(radians(-side*1.5708))
    for j in 0..1:
      if i==1 and getEnv("SCULPT_LOAD")=="profile":continue # camera inside near bookcase
      a.addBookshelfUnit(room.child("shelf" & $i & $j,moveBy(side*1.93,0,1.32-1.79*j.float32)*face),
        1.73,2.65,7,3+i+j*7,archive=true)
    a.addBookshelfUnit(room.child("back" & $i,moveBy(-1.27+1.29*i.float32,0,2.13)*yaw(radians(3.14159))),
      if i==0:1.06'f32 else:0.19'f32,2.38,6,16+i)
  let desk=room.child("desk",moveBy(-0.57,0,0.48))
  const top=corner[1]-0.055'f32
  static:
    doAssert abs(top-(shelfTop[1]-0.028))<0.0001
    doAssert abs(top-(stack[1]-0.109))<0.0001
  a.addWritingDesk(desk,top)
  a.addBrassDeskLamp(desk.child("task",moveBy(-0.56,top,-0.23)),lit=true)
  a.addRedPen(desk.child("pen",moveBy(0.15,top+0.010,-0.23)*yaw(radians(-0.46))))
  let chart=desk.child("chart",moveBy(-0.078,top+0.005,-0.088)*yaw(radians(0.12)))
  a.orbitStudy(chart)
  a.addWoodenChair(room.child("chair",moveBy(-0.69,0,-0.42)*yaw(radians(2.97))))
  for i in 0..4:
    a.book(desk.child("folio" & $i,moveBy(-0.52,top+0.028+0.056*i.float32,0.18)*yaw(radians(0.21*sin(i.float32)))),BookLeatherPalette[i mod BookLeatherPalette.len])
  # The hillside drops away from the sill. Keep the key's path through
  # the upper lights clear. Build the opposite wing beyond the canopy.
  let quad=room.child("quadrangle",moveBy(0,-3.8,-11))
  a.blockAt(quad,"court",matGravel,vec3(0,-0.1,-4),vec3(54,0.2,25))
  for i in 0..5:
    let x=[-3.55'f32,2.15,5.31,-5.74,0.19,7.6][i]
    a.addOliveBronzeTree(quad.child("olive" & $i,moveBy(x,0,4.3-i.float32*1.15)),
      uint32(129+i*7),[0.97'f32,0.93,1.08,1.03,0.86,1.14][i],limbs=13)
  let wing=quad.child("hall",moveBy(2,0,-6.9)*yaw(radians(-0.21)))
  a.blockAt(wing,"wall",firedBond(),vec3(0,3.45,-1),vec3(23,6.9,2))
  for y in [0.28'f32,3.46,6.78,6.94]:
    a.blockAt(wing,"stone" & $y,matLimestone,vec3(0,y,0.04),vec3(23.4,0.145,0.3))
  for i in -6..6:
    let bay=wing.child("bay" & $i,moveBy(i.float32*1.68,0,0.06))
    for j in 0..1:
      let glass=bay.child("opening" & $j,moveBy(0,1.81+3.14*j.float32,0))
      a.blockAt(glass,"surround",matAshlar,vec3(0,0,0),vec3(1.22,2.29,0.125))
      a.blockAt(glass,"glass",matDarkGlass,vec3(0,0,0.068),vec3(1.04,2.11,0.02))
      a.blockAt(glass,"cross",matOak,vec3(0,0.32,0.094),vec3(1.05,0.065,0.055))
      a.blockAt(glass,"centre",matOak,vec3(0,0,0.094),vec3(0.048,2.1,0.055))
      a.blockAt(glass,"sill",matLimestone,vec3(0,-1.15,0.082),vec3(1.33,0.12,0.26))
  # Frosted light well between the beams. Recessed rails mask the card edges.
  a.lightPanel(room,"well",metres(2.6),metres(1.88),vec3(2.22,2.38,2.74),moveBy(0,3.175,0)*pitch(radians(1.57)))
  for side in [-1'f32,1]:
    a.blockAt(room,"rail" & $side,matWalnut,vec3(side*1.32,3.13,0),vec3(0.08,0.12,1.98))
    a.blockAt(room,"end" & $side,matWalnut,vec3(0,3.13,side*0.96),vec3(2.62,0.12,0.08))
  for i in -2..2:
    a.blockAt(room,"rib" & $i,matWroughtIron,vec3(i.float32*0.44,3.156,0),vec3(0.022,0.038,1.89))

let exterior=staticSet(a):
  let road=root().child("drive",identity[Local,Local]())
  a.blockAt(road,"ground",matBrick,vec3(0,-0.16,5),vec3(104,0.28,144))
  a.blockAt(road,"paving",matWalnut,vec3(0,-0.03,5),vec3(5.5,0.06,144))
  for side in [-1'f32,1]:
    a.blockAt(road,"kerb" & $side,matBrick,vec3(side*2.83,0.09,5),vec3(0.22,0.22,144))
    for j in 0..6:
      a.addOliveBronzeTree(road.child("tree" & $side & $j,moveBy(side*4,0,j.float32*5-2)),uint32(99+j),0.68,Tick(0),limbs=7)

const wardrobe:array[Role,Outfit]=[
  graphiteSuit,
  plumCardigan.changePieces(fabric=fabrics[ClothId.olive],trousers=bottoms[PantsId.bark])]

proc run() =
  const usage="player [--preview] FOLDER (proof [FRAME ...] | film | clip FIRST PAST)"
  var args:seq[string]
  var preview=false
  for arg in commandLineParams():
    case arg
    of "--preview":preview=true
    of "--help","-h":quit(usage & "\nDefault: full GPU delivery. --preview: fast native motion study.",0)
    else:
      if arg.startsWith("--"):quit "Unknown option " & arg & "\n" & usage
      args.add arg
  if args.len<2:quit usage
  let dest=args[0]
  if dirExists(dest):quit "Choose a fresh output directory"
  let proof=args[1]=="proof"
  let clip=args[1]=="clip"
  if clip and args.len!=4:quit "clip FIRST PAST"
  if not proof and not clip and (args[1]!="film" or args.len!=2):quit usage
  let study=getEnv("SCULPT_LOAD")
  let reading=case getEnv("SCULPT_VALE","stern")
    of "stern":Temperament.stern
    of "settled":Temperament.settled
    of "antsy":Temperament.antsy
    else:quit "SCULPT_VALE accepts stern, settled or antsy"
  let profile=actorProfile(61,reading)
  let calling=study=="call"
  let call=if calling:gateTake(profile) else:GateTake()
  let s=case study
    of "call":call.scene
    of "", "walk", "wrap", "aisle":morning(coverage=study.len==0,valeProfile=profile)
    of "profile", "head-on", "three-quarter", "high-reverse":
      morning(coverage=false,singleAngle=true,valeProfile=profile)
    of "broth":morning(valeProfile=profile,route=RouteMode.marked,walking=false)
    of "coffee":morning(valeProfile=profile,route=RouteMode.marked,walking=false,hold=takeHandle)
    of "front":morning(valeProfile=profile,route=RouteMode.marked,walking=false,hold=takeHandle,opening=0)
    of "light":morning(valeProfile=profile,route=RouteMode.marked,walking=false,hold=bothHands,vessel=propFeel(0.46))
    of "hot":morning(valeProfile=profile,route=RouteMode.marked,walking=false,hold=bothHands,vessel=propFeel(0.46,hot=true))
    of "heavy":morning(valeProfile=profile,route=RouteMode.marked,walking=false,hold=bothHands,vessel=propFeel(5.0))
    else:quit "SCULPT_LOAD accepts call, walk, wrap, aisle, profile, head-on, three-quarter, high-reverse, front, coffee, broth, light, hot or heavy"
  let detail=getEnv("SCULPT_OFFICE_INSERT")=="1"
  let frames=int((int64(s.stageDuration)+1999) div 2000)
  let first=if clip:parseInt(args[2]) elif calling:call.first else:0
  let past=if clip:parseInt(args[3]) elif calling:call.past else:frames
  if calling and (first<call.first or past>call.past):quit "Clip outside the phone conversation"
  if first<0 or first>=past or past>frames:quit "Bad review interval"
  let origin=Tick(first*2000)
  createDir(dest)
  let mic=listener(worldPoint(0,1.5,-1),worldPoint(0,1,0))
  writeFile(dest/"foley.json",pretty(s.stageSound(mic).cueSheet))
  let preset=gpuDeliveryPreset(preview)
  echo "Office ",(if preview:"preview" else:"full")," ",preset.settings.width,"x",preset.settings.height
  var players:array[Role,StageCast]
  var rigs:array[Role,StageTake]
  for a in Role:
    let who=castId[a]
    players[a]=preset.bindStageCast(castList[who],wardrobe[a],who.handSkin,spectacles=a==Vale)
  if calling:players[Vale]=players[Vale].onPhone()
  if not proof:
    for a in Role:
      if s.stageAt(a,origin).visible:
        rigs[a]=s.rehearseStage(a,players[a],origin,Tick((past-first+2)*2000))
  # Reference the same performance marks as the edit, even on a partial
  # rehearsal. A retimed walk changes the length of the dolly with it.
  let depart=int64(s.beatAt("lift"))-int64(round(48000*approachLead))
  let arrive=int64(s.beatAt("glint"))
  var grip=depart
  for event in s.contacts:
    if event.id=="grip.broth":grip=int64(event.at)
  proc camera(v:Angle):Composition =
    result=proc(t:Tick):Exposure =
      let vessel=s.propAt(broth,t)
      let cup=vessel.center
      let van=gate-s.propAt(pod,t).center # reverse axis in the street set
      let timed=((study.len==0 or calling) and v in {pickup,fingers,carryWide,window}) or (calling and v==reaction)
      let n=int64(t)
      let approach=ease(-0.15,1.12,(n-depart).float32/max(1,grip-depart).float32)
      let travel=ease(-0.08,0.91,(n-grip).float32/max(1,arrive-grip).float32)
      let settle=ease(-0.91,windowHold.float32,(n-arrive).float32/48000)
      let (eye,aim,mm)=case v
        of doorway:(vec3(-0.54,1.47,-1.31),vec3(0.20,1.31,1.26),46'f32)
        of service:
          if detail:(vec3(-0.22,1.58,0.08),vec3(0.225,0.875,0.588),33'f32)
          else:(vec3(-0.82,1.40,0.94),vec3(0.35,1.19,0.67),26'f32)
        of library:
          if detail:(vec3(-1.39,1.38,-0.19),vec3(-0.21,1.235,1.16),24'f32)
          else:(vec3(-1.39,1.38,-0.19),vec3(-0.21,1.39,1.24),48'f32)
        of pickup, fingers, carryWide:
          if calling and v==pickup:
            (vec3(1.49-0.21*approach,1.57,-0.24),vec3(0.19,1.50,1.22-0.32*approach),47'f32)
          elif timed and v==pickup:
            (vec3(-1.53+0.23*approach,1.24,-1.98),vec3(-0.12+0.37*approach,1.08,1.22-0.32*approach),34'f32)
          elif timed and v==fingers:
            (vec3(-0.44,1.19,1.49),corner+(cup-corner)*0.68+vec3(0.053,0.061,-0.04),43'f32)
          elif timed and v==carryWide:
            (vec3(-1.63,1.49,0.96-0.94*travel),vec3(0.45-0.46*travel,1.09,0.51-1.63*travel),24'f32)
          elif study=="profile":(vec3(2.05,0.94,0.08),vec3(0.55,0.93,0.08),14.5'f32)
          elif study=="three-quarter":
            # Watch Vale come around the desk from the window corner.
            (vec3(-1.44,1.11,-2.07),vec3(0.54,0.90,0.03),20.5'f32)
          elif study=="high-reverse":
            # Look over the desk from the door side, clear of the stack.
            (vec3(-1.62,2.72,1.82),vec3(0.44,0.86,0.12),23'f32)
          elif study=="head-on":
            # Inspect step width down the aisle. Keep the axis fixed and
            # match magnification to the distance from the window.
            let body=s.stageAt(Vale,t).body
            let depth=apply(body.placement,Point[Local](body.gait.pelvis)).rawVec3[2]
            (vec3(0.57,0.86,-2.18),vec3(0.57,0.86,depth),max(7'f32,7.8'f32*(depth+2.18)))
          elif study=="wrap" or v==fingers:(vec3(-0.36,1.20,1.42),cup+vec3(0.04,0.042,-0.03),49'f32)
          elif study=="walk" or v==carryWide:(vec3(-1.22,1.25,-1.91),vec3(0.49,0.96,0.30),19'f32)
          elif study in ["","aisle"]:(vec3(1.50,1.13,-2.10),vec3(0.45,0.94,0.56),23'f32)
          else:(vec3(-0.85,1.35,1.88),vec3(0.31,1.27,0.66),21'f32)
        of window:
          if timed:(vec3(-1.59+0.167*settle,1.625,-2.055),vec3(0.018,1.60,-1.30),73'f32)
          else:(vec3(-1.39,1.32,0.55),vec3(0.55,1.21,cup[2]+0.39),36'f32)
        of street:(vec3(2.68,5.3,-7.7),van+vec3(0,0.74,0),53'f32)
        of reaction:
          if calling:
            let push=ease(-0.08,1.13,(n-call.reverse.int64*2000).float32/((call.past-call.reverse)*2000).float32)
            (vec3(0.84-0.15*push,1.635,-2.20+0.18*push),vec3(-0.055,1.603,-1.22),60'f32)
          else:(vec3(-0.16,1.65,-2.22),vec3(0.54,1.63,-1.21),62'f32)
        of returnDesk:(vec3(-1.36,1.53,1.76),vec3(0.30,1.23,0.63),37'f32)
      result=composeShot(t,Point[World](eye),Point[World](aim))
      let focus=if timed and v==fingers:dot(cup-eye,unit(aim-eye))
        elif timed:
          let body=s.stageAt(Vale,t).body
          let mark=apply(body.placement,Point[Local](body.lift)).rawVec3
          dot(mark-eye,unit(aim-eye))
        elif study in ["three-quarter","high-reverse"] and v in {pickup,fingers,carryWide}:
          let body=s.stageAt(Vale,t).body
          let hips=apply(body.placement,Point[Local](body.gait.pelvis)).rawVec3
          dot(hips-eye,unit(aim-eye))
        else:length(eye-aim)
      result.photograph(lens(mm,24,if timed:3.8'f32 else:6.3'f32),metres(focus),samplePupilOnce=true)
      let sun=if v==street:sunlight(worldDirection(0.19,0.38,-1),vec3(4.1,3.12,1.83),degrees(5))
              else:sunlight(worldDirection(-0.121,0.192,-1),vec3(3.86,2.82,1.82),degrees(1.54))
      result.light.illuminate(sun,kDwarfMorningSky,2)
      result.light.film=fmAgXPunchy
      result.light.exposure=if v==street:1.34'f32 else:1.96'f32
      if v==street:
        result.art.placeSet(exterior)
        let car=root().child("car",translation[Local,Local](van))
        result.art.addDowntownTransitPod(car)
        result.art.put(car,"windscreen",blockMesh(vec3(2.165,0.53,4.68),metres(0.25),5),
          matDarkGlass,moveBy(0,1.20,0))
        return
      result.art.placeSet(office)
      for a in Role:
        if proof:
          if not s.stageAt(a,t).visible:continue
          rigs[a]=s.rehearseStage(a,players[a],t,Tick(4000),still=true)
        if rigs[a]!=nil:result.art.playStage($a,rigs[a],t)
      result.art.addCeramicCup(root().child("cup",vessel.mugMount))
      result.art.book(root().child("volume",translation[Local,Local](s.propAt(volume,t).center)),BookLeatherPalette[0])
      let pile=s.propAt(journals,t).center
      for i in 0..3:
        result.art.book(root().child("journal" & $i,translation[Local,Local](pile+vec3(0,-0.081+i.float32*0.056,0))),BookLeatherPalette[i mod BookLeatherPalette.len])
  let device=getEnv("SCULPT_GPU","7900 XTX")
  if proof:
    var checks:seq[int]
    for i in 2..<args.len:checks.add parseInt(args[i])
    if checks.len==0 and calling:checks= @[first,first+20,first+64,call.reverse-7,call.reverse,past-1]
    if checks.len==0:
      func frame(name:string):int=int(int64(s.beatAt(name)) div 2000)
      checks= @[0,frame("serve")+20,frame("serve")+54,frame("lift")+12,
        frame("lift")+28,frame("glint"),frame("glint")+53,frame("silence")+6,
        frame("return")+20,frames-1]
    for f in checks:
      if calling and f notin first..<past:quit "Proof outside the phone conversation"
      if f notin 0..<frames:quit "Frame outside take"
      let v=s.viewAt(Tick(f*2000))
      echo f," ",v
      # Start history at the requested instant. Preserve the survey layout.
      s.stageEdit(camera,Tick(f*2000)).renderGpuFinal(dest / $f / "01",f,f+1,device,preset)
  else:
    s.stageEdit(camera,origin).renderGpuFinal(dest/"film",first,past,device,preset)
run()
