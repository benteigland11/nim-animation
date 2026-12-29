import std/[math,tables]
import sculpt/[procession,costume,contacts]
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds
from ../../examples/outskirts/layer_check import skinGap

static:
  doAssert not compiles(block:
    const bad=fittedTorso(TorsoBuild.compact,362,245,302,248,306,304,734,hips=40)
    discard bad)
  doAssert not compiles(block:
    const bad=walkStyle(0.54,0,0.25,0.02).standingFit(1650,920,280)
    discard bad)
  doAssert not compiles(block:
    const bad=fittedTorso(TorsoBuild.compact,362,290,302,248,306,304,734)
    discard bad)
  doAssert not compiles(block:
    const bad=fittedTorso(TorsoBuild.compact,362,245,302,190,306,304,734)
    discard bad)
  for who in Player:
    let style=styles[who]
    let knee=ankleHeight+style.shin
    let hip=knee+style.thigh
    doAssert abs(knee-[0.493'f32,0.479,0.491][who.ord])<1e-6
    doAssert abs(hip-[0.908'f32,0.895,0.918][who.ord])<1e-6
    let rest=style.standingLandmarks
    doAssert abs(rest.eyeHeight-[1643'f32,1607,1655][who.ord])<0.001
    doAssert abs(rest.hipHeight-1000*hip)<0.001
    doAssert abs(rest.kneeHeight-1000*knee)<0.001
  doAssert not compiles(block:
    const bad=strideBalance(transfer=1.2)
    discard bad)
  doAssert not compiles(block:
    const bad=strideBalance(follow=1.1)
    discard bad)
  doAssert not compiles(block:
    const bad=strideBalance(delay= -0.01)
    discard bad)
  doAssert not compiles(block:
    const bad=torsoGrade(20,15,190,65)
    discard bad)
  doAssert not compiles(block:
    const bad=walkStyle(0.54,0,0.25,0.02,shin=0.15)
    discard bad)
  doAssert not compiles(block:
    const bad=walkStyle(0.7,0,0.25,0.02)
    discard bad)
  doAssert not compiles(block:
    const bad=walkStyle(0.5,0,0.25,0.02,scale=0)
    discard bad)

  doAssert not compiles(block:
    const bad=armCarriage(lead=0.6)
    discard bad)
  doAssert not compiles(block:
    const bad=armCarriage(room=65)
    discard bad)
  doAssert not compiles(block:
    const bad=armCarriage(hang=1.1)
    discard bad)
  doAssert not compiles(block:
    const bad=footRoll(lead=0.9)
    discard bad)
  doAssert not compiles(block:
    const bad=footRoll(width=0.04)
    discard bad)

# Changing the upper body alone must leave both foot paths untouched.
block:
  const legacy=walkStyle(0.55,0,0.22,0.03,balance=strideBalance(0,0,0))
  const held=walkStyle(0.55,0,0.22,0.03,balance=strideBalance(follow=0))
  const free=walkStyle(0.55,0,0.22,0.03)
  for i in 0..100:
    let d=i.float32*0.011
    let a=legacy.walkBeat(d)
    let b=held.walkBeat(d)
    let c=free.walkBeat(d)
    doAssert a.gait.pelvis[2]==0
    doAssert b.gait==c.gait
    if i==20:doAssert abs(c.stance.bank-b.stance.bank)>0.01
    for j,leg in a.gait.legs:
      if leg.toeDown or leg.heelDown:
        let other=b.gait.legs[j]
        let point=localPoint(0,-ankleHeight,if leg.toeDown:toeReach else: -heelReach)
        let before=apply(leg.footMount(j==1),point)
        let after=apply(other.footMount(j==1),point)
        doAssert length(after.rawVec3-before.rawVec3)<1e-6

# Fixed contact anchors alone allowed a deep squat on every transfer. Measure
# both bending peaks and the height of the body over a whole heel cycle.
for who in Player:
  let start=steps(who,Tick(0)).gait.phase
  let rate=steps(who,Tick(48000)).gait.phase-start
  var low=1'f32
  var high,peak,whenPeak,loading,ahead,behind:float32
  for n in 0..400:
    let phase=n.float32/400
    let t=(phase*Turn-0.30*Turn-start)/rate
    let beat=steps(who,Tick(round(48000*t)))
    let leg=beat.gait.legs[0]
    let centre=beat.gait.pelvis
    ahead=max(ahead,centre[2])
    behind=min(behind,centre[2])
    if n==0:doAssert beat.stance.bank>0.015
    if n==160:doAssert beat.stance.bank < -0.010
    if n==320:doAssert leg.ankle[2]<centre[2]
    if n==336:doAssert leg.ankle[2]>centre[2]
    let femur=unit(leg.knee-leg.hip)
    let shin=unit(leg.ankle-leg.knee)
    let knee=radToDeg(arccos(clamp(dot(femur,shin),-1'f32,1'f32)))
    if n in 24..76:loading=max(loading,knee)
    if n==0:doAssert knee<15 and leg.pitch < -0.20
    if n==120:
      doAssert knee<12 and leg.planted
      doAssert beat.gait.pelvis[0] < -0.02
    if n==200:
      doAssert leg.toeDown and not leg.heelDown
      doAssert knee in 20'f32..32'f32
    if n==312:
      let toe=apply(leg.footMount(false),localPoint(0,-ankleHeight,toeReach))
      doAssert toe.y in 0.01'f32..0.03'f32
    if n==380:doAssert knee<15
    if n in [0,200]:
      # The humerus opposite the arriving leg should be ahead.
      let i=int(n==0)
      doAssert beat.stance.arms[i].swing>beat.stance.arms[1-i].swing+0.29
    if knee>peak:
      peak=knee
      whenPeak=phase
    low=min(low,beat.gait.pelvis[1])
    high=max(high,beat.gait.pelvis[1])
  doAssert ahead-behind in 0.022'f32..0.030'f32
  doAssert loading in 13'f32..21'f32
  doAssert peak in 55'f32..65'f32 and whenPeak in 0.67'f32..0.73'f32
  doAssert high-low in 0.015'f32..0.04'f32
  echo "PASS ",who," loading ",loading," deg, swing ",peak," deg at ",whenPeak,
    ", pelvic travel ",(high-low)*1000," mm"

# Clothing and reach queries must agree on the new shoulder and elbow.
for who in Player:
  let fit=Stance().reachSpan(builds[who],grade=styles[who].grade)
  let other=Stance().reachSpan(builds[who],left=true,grade=styles[who].grade)
  doAssert abs(fit.span-[0.550'f32,0.518,0.552][who.ord])<1e-6
  doAssert abs(other.socket[0]-fit.socket[0]-[0.362'f32,0.332,0.364][who.ord])<1e-6
  doAssert abs(fit.socket[1]+[0.245'f32,0.249,0.252][who.ord])<1e-6

proc sameWearer() =
  # A shawl has extra support rows below the hips. They must not drive
  # any vertex in the trousers when only the outer garment changes.
  let w=steps(corinDace,Tick(0))
  func still(t:Tick):TorsoPose =
    TorsoPose(stance:w.stance,collar:moveBy(w.lift[0],w.lift[1],w.lift[2]))
  proc sample(cut:CoatCut):Sculpture =
    let frame=prepareDrape(cut,builds[corinDace],still,grade=styles[corinDace].grade).sampleDrape(Tick(0))
    doAssert abs(frame.hipBreadth-0.358)<1e-6
    let matte=enamel(vec3(0.4,0.4,0.4),0,1)
    result.addStride(root(),w,frame,matte)
    result.put(root(),"form",frame.waistForm,matte)
  let a=sample(shawl)
  let b=sample(pullover)
  for i,part in a.pieces:
    doAssert part.mesh.vertices==b.pieces[i].mesh.vertices
  echo "PASS garment-independent waist, seat and legs"

sameWearer()

proc checkLayers(beat:WalkBeat,frame:DrapeFrame,sample:LegSample) =
  let body=lowerBody(beat,frame,sample)
  let skin=body.surface
  let shell=body.trouserShell
  skin.validate()
  shell.validate()
  doAssert skin.triangles==shell.triangles
  # No open edges at either thigh or the medial saddle. Each internal
  # edge must be visited exactly twice in opposite directions.
  var edges=initCountTable[(int32,int32)]()
  for f in skin.triangles:
    for i in 0..2:edges.inc((f[i],f[(i+1) mod 3]))
  var boundary,pinned:int
  for edge,count in edges:
    doAssert count==1
    if (edge[1],edge[0]) notin edges:
      inc boundary
      for k in [edge[0],edge[1]]:doAssert skin.uv[k][1] in [0'f32,1'f32]
  doAssert boundary==2*drapeCols+2*(drapeCols+8)
  # One connected pair of pants has Euler characteristic -1.
  doAssert skin.vertices.len-(edges.len+boundary) div 2+skin.triangles.len == -1
  for i,p in skin.vertices:
    let offset=shell.vertices[i].rawVec3-p.rawVec3
    if p==shell.vertices[i]:
      inc pinned
      doAssert skin.uv[i][1]==1
    else:
      doAssert dot(offset,skin.normals[i].rawVec3)>0
  doAssert pinned==2*drapeCols
  doAssert skinGap(skin,shell).distance>0
  doAssert skin.vertices!=lowerBody(beat,frame).surface.vertices
  doAssert body.trouserShell.vertices==shell.vertices

proc checkJoin(art:Sculpture,frame:DrapeFrame,prefix:string) =
  let top=frame.waistForm
  var seat:Mesh
  var legs:array[2,Mesh]
  for p in art.pieces:
    if p.id.string==prefix & "seat":seat=p.mesh
    for i in 0..1:
      if p.id.string==prefix & "trouser" & $i:legs[i]=p.mesh
  for part in [top,seat,legs[0],legs[1]]:part.validate()
  # Half steps must also lie on the actual rim of the upper mesh.
  const cols=2*drapeCols
  for i in 0..<cols:
    let j=cols-i
    template rim(k:int):Vec3=top.vertices[waistRow*drapeCols+(k mod drapeCols)].rawVec3
    let p=seat.vertices[seat.vertices.len-cols+i]
    doAssert p.rawVec3==(rim(j div 2)+rim((j+1) div 2))*0.5
    let leg=legs[int(i<drapeCols)]
    doAssert p.y>seat.vertices[i].y
    let match=leg.vertices.find(seat.vertices[i])
    doAssert match>=0
    # Separate pattern pieces need the very same shading normal at the
    # join. A positional match alone can leave a stripe across the thigh.
    doAssert seat.normals[i].rawVec3==leg.normals[match].rawVec3
  # Every terminal vertex of each leg meets either the rise or the
  # opposite leg along the shared inseam.
  for i,leg in legs:
    for j,uv in leg.uv:
      if uv[1]==1:
        let p=leg.vertices[j]
        if p notin seat.vertices:
          let other=legs[1-i]
          let match=other.vertices.find(p)
          doAssert match>=0 and leg.normals[j].rawVec3==other.normals[match].rawVec3

var slip,error:float32
for who in Player:
  var last:WalkBeat
  var changes:array[2,int]
  var strike,push,mid:int
  for n in 0..frames*20:
    let w=steps(who,Tick(n*100))
    let pair=w.gait.legs
    doAssert abs(pair[0].support+pair[1].support-1)<1e-5
    doAssert abs(length(pair[1].hip-pair[0].hip)-0.178)<1e-6
    doAssert w.gait.twist==w.stance.pelvicTurn
    doAssert w.gait.tilt == -w.stance.pelvicBank
    for i,leg in w.gait.legs:
      let prev=last.gait.legs[i]
      if leg.planted and not prev.planted:inc changes[i]
      error=max(error,abs(length(leg.knee-leg.hip)-styles[who].thigh))
      error=max(error,abs(length(leg.ankle-leg.knee)-styles[who].shin))
      if leg.heelDown and not leg.planted:inc strike
      if leg.toeDown and not leg.planted:inc push
      if leg.planted and leg.support>0.99:inc mid
      if leg.support>0:doAssert leg.toeDown or leg.heelDown
      for z in [-heelReach,toeReach]:
        let q=localPoint(0,-ankleHeight,z)
        let sole=apply(w.placement*leg.footMount(i==1),q).rawVec3
        doAssert sole[1] >= -1e-6
        if (if z>0:leg.toeDown else:leg.heelDown):
          doAssert abs(sole[1])<1e-6
          if (if z>0:prev.toeDown else:prev.heelDown):
            let old=apply(last.placement*prev.footMount(i==1),q)
            slip=max(slip,length(sole-old.rawVec3))
    last=w
  doAssert min(strike,min(push,mid))>100
  doAssert min(changes[0],changes[1])>=3
  echo "PASS ",who," contacts ",changes
doAssert slip<2e-6 and error<1e-6
echo "PASS sole drift ",slip," m, bone error ",error," m"

let rig=prepareWalk(edrinVale)
let first=rig.sampleDrape(Tick(0))
let next=rig.sampleDrape(Tick(12675))
for left in [false,true]:
  let socket=next.cuffMount(left)
  let anchor=localPoint(0,-0.022,0)
  let wrist=apply(socket,anchor).rawVec3
  doAssert inverse(socket).issues.len==0
  let loose=next.cuffMount(left,hang=0.6)
  doAssert length(wrist-apply(loose,anchor).rawVec3)<1e-6
  let along=Direction[Local](vec3(0,1,0))
  doAssert apply(loose,along).rawVec3[1]<=apply(socket,along).rawVec3[1]+1e-6
  doAssert length(wrist-apply(first.cuffMount(left),anchor).rawVec3)>0.03
  let points=next.sleevePoints[int(left)]
  let count=fittingSleeves.columns
  var centre:Vec3
  for i in points.len-count..<points.len:centre=centre+points[i].rawVec3
  doAssert length(centre*(1'f32/count.float32)-wrist)<1e-6
block:
  var raised=DrapeFrame()
  raised[]=next[]
  raised.sleevePoints[0]= @[]
  for j in 0..2:
    for i in 0..<fittingSleeves.columns:raised.sleevePoints[0].add localPoint(0,j.float32*0.1,0)
  let mount=raised.cuffMount(hang=0.5)
  doAssert inverse(mount).issues.len==0
  doAssert length(apply(mount,localPoint(0,-0.022,0)).rawVec3-vec3(0,0.2,0))<1e-6
doAssert first.neckwear.offset!=next.neckwear.offset
discard rig.sampleDrape(Tick(0))
let repeat=rig.sampleDrape(Tick(12675))
doAssert next.sleevePoints==repeat.sleevePoints
doAssert next.neckwear.offset==repeat.neckwear.offset
echo "PASS sleeves, wrist sockets, neckwear and subframe replay"

# Check actual triangles through the hand swing. The rounded tread
# ends just short of the nominal toe pivot, so allow for the bevel.
for who in Player:
  let wardrobe=if who==edrinVale:rig else:prepareWalk(who)
  let prefix="/" & $who & "/"
  # Sweep a whole cycle. Measure the mesh mount after the thigh guard,
  # including the two passages where a one-frame wrist kick used to hide.
  var previous:array[2,float32]
  var peaks:array[2,array[2,float32]]
  var cycles:array[2,array[2,float32]]
  var jump:float32
  for n in 0..29:
    let t=Tick(n*2000)
    let frame=wardrobe.sampleDrape(t)
    let w=steps(who,t)
    var hands:Sculpture
    hands.walkingHands(root(),w,wardrobe.actor.handAnchors(t),enamel(vec3(1,1,1),0,1))
    for i in 0..1:
      let p=hands.pieces[i]
      doAssert string(p.id)=="/hand" & $i & "/flesh"
      let anchor=localPoint(0,-0.022,0)
      let wrist=apply(p.toWorld,anchor).rawVec3
      let centre=apply(frame.cuffMount(i==1),anchor).rawVec3
      let anatomical=wardrobe.actor.bonesAt(t).arm[i][2]
      doAssert length(wrist-anatomical)<1e-6
      # The cut includes 12 mm of cuff ease beyond the anatomical wrist.
      doAssert length(wrist-centre)<0.020
      let palm=apply(p.toWorld,localPoint(0,0.055,0)).rawVec3
      let down=unit(palm-wrist)
      let angle=radToDeg(arctan2(down[0],-down[1]))
      if n>0:jump=max(jump,abs(angle-previous[i]))
      previous[i]=angle
      doAssert abs(angle)<6 and down[1] < -0.94
      let leg=w.gait.legs[i]
      var lowest=Inf.float32
      for v in p.mesh.vertices:lowest=min(lowest,apply(p.toWorld,v).rawVec3[1])
      doAssert (leg.hip[1]-lowest)/(leg.hip[1]-leg.knee[1]) in 0.30'f32..0.59'f32
      let cycle=w.gait.phase/Turn+0.30-i.float32*0.5
      for k,z in [palm[2],w.gait.legs[1-i].ankle[2]]:
        if z>peaks[i][k]:
          peaks[i][k]=z
          cycles[i][k]=cycle-floor(cycle)
  for pair in cycles:
    doAssert pair[0] in 0.40'f32..0.49'f32 and abs(pair[0]-pair[1])<0.05
  doAssert jump<3
  echo "PASS ",who," palm and opposite ankle peaks ",cycles," max wrist change ",jump," deg"
  var clearance=1'f32
  for n in [0,3,6,7,12]:
    let t=Tick(2000*n)
    let frame=wardrobe.sampleDrape(t)
    let w=steps(who,t)
    # The original cropped suits ended well above a full-length hip.
    # Keep the bottom course near the joint through the double support.
    var hem=0'f32
    for j in 0..<drapeCols:
      hem+=frame.garment[drapeRows*drapeCols+j].rawVec3[1]/drapeCols.float32
    doAssert abs(hem-w.gait.pelvis[1])<0.075
    for left in [false,true]:
      let cuff=apply(frame.cuffMount(left),localPoint(0,-0.022,0)).rawVec3
      doAssert w.lift[1]-cuff[1] in 0.66'f32..0.86'f32
    var art:Sculpture
    art.addWalker(who,t,wardrobe)
    checkJoin(art,frame,prefix)
    checkLayers(w,frame,wardrobe.tissue.sampleLegs(t))
    # Check the actual seat in actor space. A long shawl skirt used to
    # pull this point over 200 mm below the hip.
    var bottom=Inf.float32
    for piece in art.pieces:
      if piece.id.string==prefix & "seat":
        for v in piece.mesh.vertices:bottom=min(bottom,v.y)
    doAssert w.gait.pelvis[1]-bottom in 0.060'f32..0.085'f32
    if n==6:
      var rigid:Sculpture
      rigid.addWalker(who,t,wardrobe,enabled=false)
      doAssert rigid.pieces.len==art.pieces.len
      var moved=0
      for j,piece in art.pieces:
        let refPiece=rigid.pieces[j]
        let id=string(piece.id)
        doAssert id==string(refPiece.id) and piece.toWorld==refPiece.toWorld
        if id in [prefix & "seat",prefix & "trouser0",prefix & "trouser1"]:
          doAssert piece.mesh.triangles==refPiece.mesh.triangles
          doAssert piece.mesh.vertices!=refPiece.mesh.vertices
          inc moved
        else:
          doAssert piece.mesh.vertices==refPiece.mesh.vertices
      doAssert moved==3
    for id in ["seat","trouser0","trouser1"]:
      clearance=min(clearance,art.surfaceGap(prefix & "coat",prefix & id).toFloat32)
    for i,leg in steps(who,t).gait.legs:
      let hand=prefix & "hand" & $i & "/flesh"
      doAssert art.surfaceGap(hand,prefix & "trouser" & $i).toFloat32>0
      doAssert art.surfaceGap(hand,prefix & "seat").toFloat32>0
      var low=Inf.float32
      for piece in art.pieces:
        if string(piece.id)!=prefix & "foot" & $i & "/sole":continue
        for v in piece.mesh.vertices:
          low=min(low,apply(piece.toWorld,v).rawVec3[1])
      doAssert isFinite(low) and low >= -1e-6
      if leg.toeDown or leg.heelDown:doAssert low<0.0035
  doAssert clearance>0
  echo "PASS ",who," hands, soles and coat clearance ",clearance," m"

# A slouch must not carve a transverse trench through the torso. Compare
# the moving wall and facing separately, including their frame-to-frame rate.
block:
  let rig=prepareWalk(avenSolt,streetClothes,manners[avenSolt])
  var previous,peakTravel,peakLoss,peakStep:float32
  for n in 0..<frames:
    let frame=rig.sampleDrape(Tick(n*2000))
    let a:AbdomenStats=frame.abdomen
    doAssert a.minRatio>0.8 and a.maxRatio<1.2
    doAssert abs(a.totalRatio-1)<0.01
    if abs(a.predictedRatio-1)>0.01:
      doAssert abs(a.totalRatio-1)<0.6*abs(a.predictedRatio-1)
    peakTravel=max(peakTravel,a.travelMm)
    peakLoss=max(peakLoss,abs(1-a.predictedRatio))
    let profile=frame.abdominalProfile()
    doAssert profile==frame.abdominalProfile(drapeCols)
    doAssert frame.abdominalProfile(-1)==frame.abdominalProfile(drapeCols-1)
    for j,r in profile:
      doAssert abs(r.bodyMm)<8 and abs(r.coatMm)<14, $n & " " & $j & " " & $r
    let belly=profile[4]
    doAssert abs(belly.bodyMm)<4 and abs(belly.coatMm)<6
    if n>0:peakStep=max(peakStep,abs(belly.coatMm-previous))
    previous=belly.coatMm
  doAssert peakTravel in 2'f32..12'f32 and peakLoss>0.015
  doAssert peakStep<4
  echo "PASS slouch, peak tissue correction ",peakTravel," mm, jacket change ",peakStep," mm/frame"
