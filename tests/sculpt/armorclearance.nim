## Dry fitting plus a half-frame rehearsal of the production mounts.
import std/[os,strutils,tables,sequtils]
import sculpt/clearance
import ../../examples/breakwater/[powerclock,armor,machine,loose_sand]

static:
  doAssert not compiles(block:
    const invalid=pressProfile(0,1,0.5,0.2,0.1)
    discard invalid)
const die=pressProfile(0.55,0.93,0.47,0.13,0.17)
let skin=pressedShell(die)
skin.validate()
let axle=rx(0)
let moved=axle.slidePast(vec3(2,0,0),0.25,0.02,[(rz(90),vec3(1,2,3))])
doAssert abs(moved.translationPart[0]-2.27)<1e-5
doAssert moved.slidePast(vec3(1,0,0),0.25,0.02,[(rz(90),vec3(1,2,3))])==moved
var model:Sculpture
for i,x in [0'f32,0.3,1.1]:
  model.put(root(),"shell" & $i,skin,red,moveBy(x,0,0))
let first=model.pieces[0].clearanceHull
doAssert first.clearanceBound(model.pieces[1].clearanceHull)<0
doAssert first.clearanceBound(model.pieces[2].clearanceHull)>0.09
block:
  var fixture:Sculpture
  fixture.put(root(),"guard",blockMesh(),red,moveBy(0,0,0))
  fixture.put(root(),"link",blockMesh(),red,moveBy(0.8,0,0))
  fixture.put(root(),"neighbour",blockMesh(),red,moveBy(2,0,0))
  let hits=fixture.assemblyCrossings(proc(id:string):string=id)
  doAssert hits.len==1 and hits[0].pieceA.endsWith("guard") and hits[0].pieceB.endsWith("link")
  doAssert fixture.assemblyCrossings(proc(id:string):string="shared").len==0
  proc own(id:string):string=id
  doAssert fixture.assemblyCrossings(own,proc(a,b:string):bool=a=="/guard" and b=="/link")==hits
  doAssert fixture.assemblyCrossings(own,proc(a,b:string):bool=b=="/neighbour").len==0
echo "PASS formed stock, slide stop and overlapping control"

block:
  # A 45-degree cut baked into the stock. World and mount axes overlap
  # and the centre line misses the separating direction by 24 degrees.
  var stock=blockMesh()
  for v in stock.vertices.mitems:
    let q=v.rawVec3
    v=localPoint((q[0]-q[1])*0.70710678,(q[0]+q[1])*0.70710678,q[2])
  var fixture:Sculpture
  fixture.put(root().child("arm",rx(0)),"plate",stock,red)
  fixture.put(root(),"fin",stock,red,moveBy(1.02,0.40,0))
  const armGap=clearanceProfile("/arm",0.002)
  doAssert fixture.scanClearance(armGap).issues.len==1
  let fine=fixture.scanClearance(armGap,refine=true)
  doAssert fine.issues.len==0 and abs(fine.closest.bound-0.00409163)<1e-5
  echo "PASS oblique face clearance"

block:
  const plan=packingPlan(["/bay/hand","/bay/handrail"],0.002)
  static:
    doAssert not compiles(block:
      const ambiguous=packingPlan(["/bay","/bay/hand"],0.002)
      discard ambiguous)
  let bay=root().child("bay",rx(0))
  var car:Sculpture
  car.put(bay.child("hand",rx(0)),"palm",blockMesh(),red,stretch(0.1,0.1,0.1))
  car.put(bay.child("handrail",rx(0)),"rail",blockMesh(),red,moveBy(2,0,0))
  doAssert car.requirePacking(plan).bound>1
  for invalid in [PackingPlan(), packingPlan(["/bay/missing"],0.002),
                  packingPlan(["/bay/hand"],1.5)]:
    try:
      discard car.requirePacking(invalid)
      doAssert false,"Missing stock or an insufficient gap must fail"
    except ValueError:discard
  car.put(root(),"floor",blockMesh(),red)
  # The whole palm is inside the floor. No triangle crosses its surface.
  doAssert car.assemblyCrossings(proc(id:string):string=id).len==0
  doAssert car.scanClearance(clearanceProfile("/bay/hand",0),refine=true).issues.len==1
  try:
    discard car.requirePacking(plan)
    doAssert false,"A buried part must fail the road fit"
  except ValueError as ex:
    doAssert "/bay/hand/palm" in ex.msg and "/floor" in ex.msg
  echo "PASS parked stock and containment"

block:
  const profile=clearanceProfile("/head",0.003,joint="/neck")
  var rig:Sculpture
  let head=root().child("head",rx(0))
  rig.put(head,"shell",skin,red,moveBy(0,2,0))
  rig.put(head.child("crest",rx(0)),"tip",skin,red,stretch(0.1,0.1,0.1))
  rig.put(root().child("neck",rx(0)),"bearing",skin,red)
  rig.put(root().child("headlight",rx(0)),"lens",skin,red)
  rig.put(root(),"other",skin,red,moveBy(0,0,10))
  let scan=rig.scanClearance(profile)
  doAssert scan.subjects==2 and scan.obstacles==2 and scan.joined==1
  doAssert scan.issues.len==1 and scan.closest==scan.issues[0]
  doAssert scan.closest.subject=="/head/crest/tip" and scan.closest.obstacle=="/headlight/lens"
  doAssert scan.projections<scan.subjects*scan.obstacles
  for missing in [clearanceProfile("/absent",0),clearanceProfile("/head",0,"/absent")]:
    try:
      discard rig.scanClearance(missing)
      doAssert false,"A typo must not produce a clean scan"
    except ValueError:discard
  static:
    doAssert not compiles(block:
      const invalid=clearanceProfile("/head",0,"/head/crest")
      discard invalid)
  echo "PASS descendant inside another solid, joint and mount boundaries"

const pilotFit=clearanceProfile("/rescue/pilot",0.003,joint="/rescue/neck")
type PilotReport=object
  nearest:ClearancePair
  frame:float32
  samples,projections:int
  pairs:int64

proc checkPilot(report:var PilotReport,art:Sculpture,frame:float32) =
  let scan=art.scanClearance(pilotFit)
  doAssert scan.subjects>=310 and scan.joined==5 and scan.obstacles>6000
  inc report.samples
  report.projections+=scan.projections
  report.pairs+=scan.subjects*scan.obstacles
  let pair=scan.closest
  if report.samples==1 or pair.bound<report.nearest.bound:
    report.nearest=pair
    report.frame=frame
  doAssert scan.issues.len==0,pair.subject & " vs " & pair.obstacle & " at frame " &
    $frame & ", bound " & $(1000*pair.bound) & " mm"

proc solidCabControl(p:Deployment,f,screen:float32) =
  # Restore the original upper slab on the same mount during emergence.
  var control:Sculpture
  control.dress(p,f,screen)
  let old=root().child("rescue",p.body).child("solidCab",p.cab)
  control.panel(old,wine,0,0.39,0.23,2.24,0.90,1.19)
  let scan=control.scanClearance(pilotFit)
  doAssert scan.issues.anyIt(it.obstacle.startsWith("/rescue/solidCab/"))
  let hits=control.assemblyCrossings(proc(id:string):string =
    if id.startsWith("/rescue/solidCab/"):return "cab"
    if id.startsWith("/rescue/pilot/"):return "head")
  doAssert hits.len==1
  echo "Solid cab control confirmed a surface crossing ",hits[0].pieceA," vs ",hits[0].pieceB

func joined(x,y:string):bool =
  # The names are ordered. Omit rigid laminations and the section of a
  # hinge seated on its own pin. Tires inside curved guards need a radial
  # check since their convex projections overlap by design.
  if y==x & "/crown" or y==x & "/dome" or y.startsWith(x & "/canopy"):return true
  if x.endsWith("/liner") and y==x[0..^6] & "shell":return true
  x.endsWith("/guard") and y==x[0..^6] & "hub"

type Package = object
  shape:ClearanceHull
  lo,hi:Vec3
  count:int

proc add(pack:var Package,v:Piece) =
  if pack.count==0:
    pack.shape=v.clearanceHull
    pack.lo=vec3(Inf,Inf,Inf)
    pack.hi= -pack.lo
  else:pack.shape.enclose(v)
  inc pack.count
  for vertex in v.mesh.vertices:
    let point=v.toWorld.apply(vertex).rawVec3
    for i in 0..2:
      pack.lo[i]=min(pack.lo[i],point[i])
      pack.hi[i]=max(pack.hi[i],point[i])

func distance(a,b:Package):float32 =
  # Cheap separating planes first, retaining the conservative sign.
  for i in 0..2:
    let gap=max(a.lo[i]-b.hi[i],b.lo[i]-a.hi[i])
    if gap>0.015:return gap
  a.shape.clearanceBound(b.shape)

type LinkReport = object
  gap:float32
  count:int
  closest:string

proc checkLinks(report:var LinkReport,art:Sculpture,frame:float32) =
  # A clear tire says nothing about the span to its bearing. Keep each
  # barrel, collar, rod and pin separate so an open fork stays open.
  type Link=tuple[id:string,shape:Package]
  var links:array[RigSide,seq[Link]]
  var hands:seq[tuple[side:RigSide,part:Piece]]
  for piece in art.pieces:
    let id=string(piece.id)
    let side=if id.startsWith("/rescue/port/"):port
             elif id.startsWith("/rescue/starboard/"):starboard
             else:continue
    if "/axleDrive/" in id or "/shoulderDrive/" in id or "/rearDrive" in id:
      var shape:Package
      shape.add(piece)
      links[side].add (id,shape)
    elif "/claw/" in id or "/grip/" in id or "/locker0/" in id:
      hands.add (side,piece)
  for side in RigSide:
    for mount in ["/claw/", "/grip/", "/locker0/"]:
      doAssert hands.anyIt(it.side==side and mount in string(it.part.id))
    # One fixed bracket, three five-piece rams and a three-piece trunnion on each cab rail.
    doAssert links[side].countIt("/axleDrive/" in it.id)==19
    doAssert links[side].countIt("/shoulderDrive/" in it.id)==5
    doAssert links[side].countIt("/rearDrive" in it.id)==2
    doAssert links[side].anyIt("/axleDrive/trunnion/" in it.id)
  doAssert hands.len>200
  for hand in hands:
    var shape:Package
    shape.add(hand.part)
    for link in links[hand.side]:
      let gap=distance(shape,link.shape)
      inc report.count
      if gap<report.gap:
        report.gap=gap
        report.closest=string(hand.part.id) & " vs " & link.id & " at frame " & $frame

proc straightControl(art:Sculpture,p:Deployment,side:RigSide) =
  # Negative control. A vertex inside the former straight octagonal
  # shaft's inscribed cylinder proves penetration, even with a clear hub.
  let limb=p.sides[side]
  let a=p.pos(limb.arm*moveBy(0,0,0.54))
  # Chassis-space hubs from the original shoulder-mounted arrangement
  # at edit frames 79 (near) and 112 (far), independent of the new slide.
  let oldHub=if side==starboard:vec3(5.0418477,0.91273195,-0.6256717)
             else:vec3(-4.264036,2.183883,-1.1570222)
  let d=p.pos(oldHub.shift)-a
  let tag="/rescue/" & $side & "/"
  for piece in art.pieces:
    let id=string(piece.id)
    if not id.startsWith(tag) or ("/grip/" notin id and "/claw/" notin id):continue
    for v in piece.mesh.vertices:
      let r=piece.toWorld.apply(v).rawVec3-a
      let u=dot(r,d)/dot(d,d)
      if u>0 and u<1 and length(r-d*u)<0.192*0.68*0.923:
        echo "Straight shaft intersects ",id
        return
  doAssert false,"Expected the original shaft to catch the forearm on " & $side

proc checkGlass(art:Sculpture,half:int,minimum:var float32) =
  # Keep individual glass, trim, marker lights and wipers separate. A
  # convex envelope around a whole cassette would fill the open lanes.
  var lights:seq[tuple[id,mount:string,pack:Package]]
  var panes=0
  for piece in art.pieces:
    let id=string(piece.id)
    if "/roadGlass/" notin id:continue
    var pack:Package
    pack.add(piece)
    let mount=id[0..<id.rfind('/')]
    if "/light" in mount and (lights.len==0 or lights[^1].mount!=mount):inc panes
    lights.add (id,mount,pack)
  doAssert panes==54
  for piece in art.pieces:
    let id=string(piece.id)
    let road="/roadGlass/" in id
    let mount=if road:id[0..<id.rfind('/')] else:""
    var stock:Package
    stock.add(piece)
    for light in lights:
      if road and (id<=light.id or mount==light.mount):continue
      let gap=distance(light.pack,stock)
      doAssert gap>0.001,light.id & " vs " & id & " at half-frame " & $half
      minimum=min(minimum,gap)

proc audit(take:RigidTake) =
  var glassGap=Inf.float32
  let contact=take.onSand()
  var linkReport=LinkReport(gap:Inf.float32)
  var pilot: PilotReport
  # Use the full 240 Hz contact clock while the wrists pass the carriers.
  # Half-frame samples below cover the rest of the take.
  for i in 65*10..180*10:
    if i mod 5==0:continue
    let t=Tick(i*200)
    var art:Sculpture
    art.dress(contact.inSand(t),int64(mechanismTick(t)).float32/2000,rigFrame(t))
    if i<=124*10:linkReport.checkLinks(art,i.float32/10)
    if i>=105*10:pilot.checkPilot(art,i.float32/10)
  var peak,travel:array[RigSide,float32]
  var previous:array[RigSide,Vec3]
  var bootGap=Inf.float32
  var armGap=Inf.float32
  var armAt=""
  var armChecks=0
  var shellGap=Inf.float32
  var closest=Inf.float32
  var at=""
  var checks=0
  var treadLow=0'f32
  for half in 0..2*(filmFrames-1):
    let t=Tick(half*1000)
    let stamp=mechanismTick(t)
    let f=int64(stamp).float32/2000
    var art:Sculpture
    let loaded=contact.inSand(t)
    art.dress(loaded,f,rigFrame(t))
    pilot.checkPilot(art,half.float32/2)
    if half==2*144:solidCabControl(loaded,f,rigFrame(t))
    art.checkGlass(half,glassGap)
    for side in RigSide:
      let hub=loaded.sides[side].wheels[0].translationPart
      peak[side]=max(peak[side],abs(hub[0]))
      doAssert hub[0]*side.signOf in 0.65'f32..2.28'f32
      # From braking through the rise, including the handoff into the dock.
      if half>2*40 and half<=2*140:
        travel[side]+=length(hub-previous[side])
      if f>=117:
        # The full mounted frame must stay seated through the final step.
        let dock=loaded.cab*moveBy(side.signOf*1.25,-0.08,-1.35)
        let wheel=loaded.sides[side].wheels[0]
        for i in 0..3:
          for j in 0..2:
            doAssert abs(dock.cols[i][j]-wheel.cols[i][j])<1e-5
      previous[side]=hub
    if half==2*79:art.straightControl(loaded,starboard)
    if half==2*112:art.straightControl(loaded,port)
    linkReport.checkLinks(art,half.float32/2)
    # Test every shoulder leaf, wrist fitting and digit against the whole
    # wheel, including the hub caps. Keep the curved fender separate.
    var wheels:array[RigSide,array[3,array[2,Package]]]
    var arms:seq[tuple[side:RigSide,part:Piece]]
    var sole,shin:Package
    for piece in art.pieces:
      let id=string(piece.id)
      if not (id.startsWith("/rescue/port/") or id.startsWith("/rescue/starboard/")):continue
      let side=if id.startsWith("/rescue/port/"):port else:starboard
      let k=if side==port:"/rescue/port".len else:"/rescue/starboard".len
      if side==port and half in 2*88..2*132:
        # The first skins are the solid sole and the main shin housing.
        if sole.count==0 and id.continuesWith("/boot/",k):sole.add(piece)
        if shin.count==0 and id.continuesWith("/shin/",k):shin.add(piece)
      if id.continuesWith("/wheel",k) and id[k+6] in {'0'..'2'}:
        wheels[side][ord(id[k+6])-ord('0')][ord("/guard/" in id)].add(piece)
      elif "/upper/" in id or "/grip/" in id or "/claw/" in id or "/pauldron/" in id:
        arms.add (side,piece)
    if half in 2*88..2*132:
      doAssert sole.count==1 and shin.count==1
      bootGap=min(bootGap,distance(sole,shin))
      for wheel in wheels[port]:
        for part in wheel:
          bootGap=min(bootGap,distance(sole,part))
      doAssert bootGap>0.001,"Right sole at half frame " & $half
    doAssert arms.len>200
    for arm in arms:
      var shape:Package
      shape.add(arm.part)
      for axle in 0..2:
        for rank in 0..1:
          template pack:untyped=wheels[arm.side][axle][rank]
          doAssert pack.count>0
          let gap=distance(shape,pack)
          inc armChecks
          if gap<armGap:
            armGap=gap
            armAt=string(arm.part.id) & " vs wheel" & $axle & [" hub"," guard"][rank] &
              " at frame " & $(half.float32/2)
    # The hard-floor checks below use the dry take. Loaded contacts in
    # the desert version deliberately sink below the undeformed plane.
    art=Sculpture()
    art.dress(take.deploy(stamp),f,rigFrame(t))
    var pieces:OrderedTable[string,ClearanceHull]
    var cores:seq[ClearanceHull]
    var counts:Table[string,int]
    var treadCount=0
    for piece in art.pieces:
      let id=string(piece.id)
      let mount=id[0..<id.rfind('/')]
      let part=counts.getOrDefault(mount)
      counts[mount]=part+1
      let key=mount[mount.rfind('/')+1..^1]
      if key=="upper" and piece.mesh==casque:pieces[mount & "/dome"]=clearanceHull(piece)
      if key=="pilot" and piece.mesh==casque:pieces[mount & "/crown"]=clearanceHull(piece)
      if key=="grip":
        if piece.mesh==fairing:pieces[mount & "/liner"]=clearanceHull(piece)
        if piece.mesh==shieldStock:pieces[mount & "/shell"]=clearanceHull(piece)
      if key=="hub" and part in 1..80:
        pieces[mount].enclose(piece)
        inc treadCount
      if key=="guard" and part==1:pieces[mount].enclose(piece)
      if "/guard/" in id or key=="hub" and part<=80 or
          key in ["runningBoard","crewDoor","cabStep1.0","cabStep-1.0"] or
          "/faceRail" in id or "/noseReturn" in id or "/roadGlass" in id or
          "/locker" in id or "/door" in id or "/bumper" in id:
        for v in piece.mesh.vertices:
          let height=piece.toWorld.apply(v).rawVec3[1]
          if key=="hub":treadLow=min(treadLow,height)
          else:doAssert height >= -0.0001, id & " at half-frame " & $half
      if mount=="/rescue/cab/well" or
          (part==0 and mount in ["/rescue","/rescue/cab"]):cores.add piece.clearanceHull
      if part!=0:continue
      # These mounts put their structural skin first. Trim, linkages and
      # internal details have their own fit requirements.
      if key in ["windscreen1.0","windscreen-1.0","innerPane","outerPane",
          "crewDoor","runningBoard","locker0","locker1","locker2",
          "brow","apron","cheek","door1.0","door-1.0","bumperstarboard",
          "bumperport","guard","hub","thigh","shin","tank","upper","claw",
          "boot","pilot","canopy0","canopy1","canopy2","canopy3","canopy4",
          "canopy5","roof1.0","roof-1.0"]:
        pieces[mount]=clearanceHull(piece)
    doAssert pieces.len==74 and treadCount==480
    # Test the front bulkhead, each separate well piece and the keel
    # against the retracting axle without filling in the opening.
    doAssert cores.len==10
    for side in RigSide:
      for part in ["hub","guard"]:
        let wheel=pieces["/rescue/" & $side & "/wheel0/" & part]
        for core in cores:
          let gap=wheel.clearanceBound(core)
          doAssert gap>0.001,$side & " " & part & " at half-frame " & $half
          shellGap=min(shellGap,gap)
    for x,a in pieces:
      for y,b in pieces:
        if x>=y or joined(x,y):continue
        inc checks
        let gap=clearanceBound(a,b)
        if gap<closest:
          closest=gap
          at=x & " vs " & y & " at frame " & $(half.float32/2)
  for side in RigSide:
    echo side," front hub peak offset ",peak[side]," m, path ",travel[side]," m"
    doAssert travel[side]<6.3
  echo "Glass vs assembly, minimum bound ",1000*glassGap," mm"
  echo pilot.samples," pilot poses, ",pilot.pairs," potential pairs, ",pilot.projections,
    " projected, minimum bound ",1000*pilot.nearest.bound," mm, ",pilot.nearest.subject,
    " vs ",pilot.nearest.obstacle," at frame ",pilot.frame
  echo "Right sole vs shin and all port wheel packages, minimum bound ",1000*bootGap," mm"
  echo "Front wheels vs cab and keel, minimum bound ",1000*shellGap," mm"
  echo linkReport.count," hand and forearm vs linkage checks, minimum bound ",1000*linkReport.gap," mm, ",linkReport.closest
  echo armChecks," arm checks, minimum certified gap ",1000*armGap," mm, ",armAt
  echo checks," pair checks, minimum certified gap ",1000*closest," mm, ",at
  echo "Tread compression ",-1000*treadLow," mm"
  # Tread blocks can compress at the pavement, rigid fenders cannot.
  doAssert treadLow >= -0.003
  doAssert closest>0.001,at
  doAssert armGap>0.001,armAt
  doAssert linkReport.gap>0.01,linkReport.closest

let path=getEnv("BREAKWATER_TAKE")
if path.len>0:audit(machine.machine.readRigid(path))
else:echo "Set BREAKWATER_TAKE for the dressed clearance rehearsal."
