## Inspect the rendered garment and hand triangles on the movie clock.
## Each player can be checked separately with the same continuous drape.
import std/[os,strutils,math]
import sculpt/[procession,contacts]
import ./principals, ./passage
from ./actions import rehearsal

if paramCount() notin 1..3 or (paramCount()==3 and paramStr(3)!="--refine") or paramStr(1) notin ["0","1","2"]:
  quit "passage_check 0|1|2 [first-frame|--landmarks|--motion|--balance|--uniform|loose|proper|slouchy|neutral|actions] [--refine]"
let who=Player(parseInt(paramStr(1)))
if paramCount()==2 and paramStr(2) in ["--balance","--uniform"]:
  # Report actor-local distances against normalized right heel phase.
  var style=styles[who]
  if paramStr(2)=="--uniform":style.balance=strideBalance(0,0,0)
  let start=style.walkBeat(0).gait.phase
  let rate=style.walkBeat(1).gait.phase-start
  echo "actor,phase,side_mm,lift_mm,forward_mm,bank_deg,turn_deg,shoulder_deg,knee_deg,ankle_mm,ankle_height_mm"
  for n in 0..400:
    let cycle=n.float32/400
    let w=style.walkBeat(((cycle-0.30)*Turn-start)/rate)
    let leg=w.gait.legs[0]
    let cosine=dot(unit(leg.knee-leg.hip),unit(leg.ankle-leg.knee))
    let knee=radToDeg(arccos(clamp(cosine,-1'f32,1'f32)))
    let p=w.gait.pelvis
    echo who,",",cycle,",",1000*p[0],",",1000*p[1],",",1000*p[2],",",
      radToDeg(w.stance.pelvicBank),",",radToDeg(w.stance.pelvicTurn),",",
      radToDeg(w.stance.bank),",",knee,",",1000*(leg.ankle[2]-p[2]),",",1000*leg.ankle[1]
  quit 0
if paramCount()==2 and paramStr(2)=="--motion":
  # Record the near leg in profile at ten samples per film frame.
  echo "tick,knee_deg,pelvis_mm,toe_mm,heel_mm"
  for n in 0..<frames*10:
    let w=steps(who,Tick(200*n)).gait
    let leg=w.legs[0]
    let cosine=dot(unit(leg.knee-leg.hip),unit(leg.ankle-leg.knee))
    let knee=radToDeg(arccos(clamp(cosine,-1'f32,1'f32)))
    let foot=leg.footMount(false)
    let toe=apply(foot,localPoint(0,-ankleHeight,toeReach))
    let heel=apply(foot,localPoint(0,-ankleHeight,-heelReach))
    echo n*200,",",knee,",",w.pelvis[1]*1000,",",toe.y*1000,",",heel.y*1000
  quit 0
if paramCount()==2 and paramStr(2)=="--landmarks":
  # The same acting clock and clothes as the group take. Sample the actual
  # seat and fingertips in addition to the joint centres, all before scale.
  let rig=prepareWalk(who,streetClothes,manners[who])
  let prefix="/" & $who & "/"
  echo "actor,frame,side,eye_anchor_mm,hip_mm,knee_mm,seat_low_mm,wrist_mm,tip_mm"
  for n in 0..<frames:
    let t=Tick(n*2000)
    let w=rig.style.steps(t)
    var art:Sculpture
    art.addWalker(who,t,rig)
    let scale=apply(w.placement,Direction[Local](vec3(0,1,0))).rawVec3[1]
    var seat=Inf.float32
    var tip=[Inf.float32,Inf.float32]
    var wrist:array[2,float32]
    for piece in art.pieces:
      let id=piece.id.string
      if id==prefix & "seat":
        for v in piece.mesh.vertices:seat=min(seat,v.y)
      for i in 0..1:
        if id!=prefix & "hand" & $i & "/flesh":continue
        for v in piece.mesh.vertices:tip[i]=min(tip[i],apply(piece.toWorld,v).y/scale)
        wrist[i]=apply(piece.toWorld,localPoint(0,-0.022,0)).y/scale
    for i,leg in w.gait.legs:
      var row= @[$who,$n,$i]
      for y in [w.lift[1],leg.hip[1],leg.knee[1],seat,wrist[i],tip[i]]:
        doAssert isFinite(y) and y>0
        row.add $(1000*y)
      echo row.join(",")
  quit 0
let directed=paramCount()>=2 and paramStr(2) in ["loose","proper","slouchy","neutral","actions"]
let refine=paramCount()==3
if refine and not directed:quit "Use --refine with an explicit gait"
let first=if paramCount()==2 and not directed:parseInt(paramStr(2)) else:0
if first notin 0..<frames:quit "Expected a frame inside the walk"
let staged=directed and paramStr(2)=="actions"
let rig=if staged:rehearsal(who)
        elif directed:prepareWalk(who,streetClothes,gait(parseEnum[GaitKind](paramStr(2))))
        else:prepareWalk(who,walkingWardrobe())
let prefix="/" & $who & "/"
echo "actor,frame,hand0_leg_mm,hand1_leg_mm,coat_leg0_mm,coat_leg1_mm,coat_seat_mm,hand0_seat_mm,hand1_seat_mm" &
  (if staged:",left_edge_mm,right_edge_mm,hip_height_mm" else:"")
for n in first..<frames:
  var art:Sculpture
  art.addWalker(who,Tick(n*2000),rig)
  var row= @[$who,$n]
  for i in ["0","1"]:
    let hand=prefix & "hand" & i & "/flesh"
    let leg=prefix & "trouser" & i
    var gap=art.surfaceGap(hand,leg).toFloat32
    # For a close pass, also check both half-frame intervals at 240 Hz.
    if refine and gap<0.007:
      for step in -5..5:
        let tick=n*2000+step*200
        if step==0 or tick<0 or tick>=frames*2000:continue
        var sub:Sculpture
        sub.addWalker(who,Tick(tick),rig)
        gap=min(gap,sub.surfaceGap(hand,leg).toFloat32)
    row.add $(1000*gap)
  for part in ["trouser0","trouser1","seat"]:
    row.add $(1000*art.surfaceGap(prefix & "coat",prefix & part).toFloat32)
  for i in ["0","1"]:
    row.add $(1000*art.surfaceGap(prefix & "hand" & i & "/flesh",prefix & "seat").toFloat32)
  if staged:
    # Disjoint extents rule out the reaching arm crossing another player.
    var low=Inf.float32
    var high= -Inf.float32
    for piece in art.pieces:
      for v in piece.mesh.vertices:
        let x=apply(piece.toWorld,v).x
        low=min(low,x)
        high=max(high,x)
    let beat=rig.beatAt(Tick(n*2000))
    let hip=apply(beat.placement,Point[Local](beat.gait.pelvis)).y
    for v in [low,high,hip]:row.add $(1000*v)
  echo row.join(",")
