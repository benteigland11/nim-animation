## Included by pickup.nim. The three cameras and sound read the same score.
import std/[os,json]
import sculpt/[cinema,finalrender,gpu_interior,interior,foley]
import ./counter

let room=staticSet(a):
  let base=root().child("room",identity[Local,Local]())
  let box=blockMesh(bevel=metres(0.02))
  template board(site,id,mat,x,y,z,w,h,d:untyped)=
    a.put(site,id,box,mat,moveBy(x,y,z)*stretch(w,h,d))
  let wood=oiledWalnutWood()
  let dark=darkWalnutTrim()
  let gold=agedCafeBrass()
  a.barRoom(base.child("pass",moveBy(-0.47,1.47,-3.32)))
  a.barRoom(base.child("side",moveBy(-2.26,1.47,-1.52)*yaw(radians(1.571))))
  board(base,"back",limewash(),0,1.6,-4.84,15,4,0.08)
  board(base,"end",limewash(),-2.42,1.6,0,0.08,4,15)
  for j in 0..8:
    board(base,"panel" & $j,dark,-2.36,0.48,0.216+j.float32*0.36,0.055,0.96,0.354)
  board(base,"rail",wood,-2.334,0.964,1.67,0.10,0.055,3.34)
  board(base,"brass",gold,-2.28,0.953,1.67,0.011,0.008,3.34)
  board(base,"base",dark,0,-0.061,0,10,0.10,10)
  for j in 0..42:
    board(base,"oak" & $j,wood,0,-0.03,j.float32*0.20-4.0,8,0.06,0.198)
  let seat=base.child("chair",translation[Local,Local](chair.center)*yaw(radians(-0.41)))
  for side in [-1'f32,1'f32]:
    board(seat,"leg" & $side,dark,side*0.168,0.218,0.157,0.033,0.436,0.033)
    board(seat,"post" & $side,dark,side*0.168,0.436,-0.157,0.033,0.872,0.033)
    board(seat,"rung" & $side,wood,side*0.168,0.173,0,0.018,0.018,0.32)
  board(seat,"seat",dark,0,0.443,0,0.399,0.047,0.38)
  board(seat,"pad",rubbedHide(),0,0.476,0,0.386,0.029,0.36)
  board(seat,"back",wood,0,0.797,-0.157,0.37,0.126,0.034)
  board(seat,"inlay",gold,0,0.78,-0.139,0.33,0.004,0.002)
  let bar=base.child("table",moveBy(-0.03,-0.014,0.88))
  board(bar,"stone",honedMarbleBar(),0,0.970,0,1.27,0.04,0.79)
  board(bar,"edge",gold,0,0.941,0,1.23,0.018,0.755)
  board(bar,"base",dark,0,0.47,0,1.16,0.94,0.68)
  for i in 0..23:
    board(bar,"flute" & $i,wood,-0.555+i.float32*0.048,0.51,-0.346,0.041,0.82,0.024)
  a.breakfast(bar.child("breakfast",moveBy(0.09,0.99,0.042)*yaw(radians(-0.78))))
  for i in 0..13:
    board(bar,"side" & $i,wood,0.586,0.51,-0.307+i.float32*0.047,0.028,0.82,0.038)
  a.lightPanel(base,"fill",metres(2.4),metres(1.1),vec3(3.1,2.75,2.34),
    moveBy(0,2.9,0.76)*pitch(radians(-1.4)))

let
  ceramic=revolve(@[(0'f32,-0.054'f32),(0.022,-0.054),(0.024,-0.049),
    (0.033,-0.018),(0.036,0.0),(0.035,0.022),(0.034,0.046),(0.031,0.046),
    (0.030,0.012),(0.0,0.005)],56)
  liquid=revolve(@[(0'f32,0.039'f32),(0.032,0.039),(0.032,0.041),(0.0,0.041)],48)

proc roomTone(p:Pickup,path:string) =
  var sound=soundStage(Tick(count*2000))
  let ear=listener(worldPoint(2.8,1.32,1.80),worldPoint(0,1,-0.5))
  for i in 1..p.approach.stepCount:
    let t=p.approach.landing(i)
    sound.impact("sole",t,0.8,ear,p.approach.footfall(i))
  sound.impact("cup",p.contact,0.34,ear,Point[World](p.target))
  writeFile(path,pretty(sound.cueSheet))

proc run() =
  if paramCount()!=3 or paramStr(3) notin ["proof","film","check"]:quit "pickup timing.json directory check|proof|film"
  let rows=parseFile(paramStr(1))
  var line=recordedLines([rows[^1]])[0]
  line.start=0
  let p=direction(line)
  let dest=paramStr(2)
  createDir(dest)
  p.roomTone(dest/"sounds.json")
  echo "Contact ",int64(p.contact)," stop ",p.approach.stop
  let rig=castWalk(p)
  if paramStr(3)=="check":
    # Rehearse the high-resolution seam against the whole moving body.
    var failed=0
    for n in 0..<count:
      let t=Tick(n*2000)
      let w=rig.beatAt(t)
      let body=lowerBody(w,rig.sampleDrape(t),rig.tissue.sampleLegs(t))
      try:discard rig.pants.dressedLegs(body,t)
      except ValueError as e:
        echo "frame ",n," ",e.msg
        inc failed
    if failed!=0:quit "Unresolved trouser frames " & $failed,1
    echo "PASS moving garment at ",count," frames"
    return
  let other=listenerAcross(p)
  let hand=rig.actor.handAnchors(p.contact)
  let error=length(p.propCenter(p.contact,hand)-p.target)
  if error>0.0001:raise newException(ValueError,"Recheck acting offsets at the pickup")
  echo "Grip error (mm) ",error*1000
  proc view(index:int):Composition =
    result=proc(t:Tick):Exposure =
      let s=int64(t).float32/48000
      let w=rig.beatAt(t)
      let center=p.propCenter(t,rig.actor.handAnchors(t))
      let (eye,aim,mm)=case index
        of 0:(worldPoint(3.65,1.41,1.18),worldPoint(-0.18,0.87,-0.29+0.20*ease(0,3,s)),37'f32)
        of 1:(worldPoint(1.42,1.34,0.94),worldPoint(0.25,1.056+0.08*ease(3.74,4.18,s),0.49),64'f32)
        else:(worldPoint(0.28,1.55,1.84-0.13*ease(3.90,6.38,s)),worldPoint(0,1.42,0.05),61'f32)
      result=composeShot(t,eye,aim)
      result.photograph(lens(mm,24,5.6),metres(length((eye-aim).rawVec3)),samplePupilOnce=true)
      result.light.illuminate(sunlight(worldDirection(0.83,0.56,0.49),vec3(3.4,3.0,2.52),degrees(7)),morningDaylight,2)
      result.light.film=fmAgXPunchy
      result.light.exposure=1.21
      result.art.placeSet(room)
      result.art.dressWalker(root().child("guest",w.placement),who,t,rig,grip=p.pickupGrip(t))
      let listener=other.beatAt(t)
      result.art.dressWalker(root().child("friend",listener.placement),avenSolt,t,other)
      let pot=root().child("cup",translation[Local,Local](center))
      result.art.put(pot,"glaze",ceramic,tealStoneware())
      result.art.put(pot,"coffee",liquid,espressoCrema())
  let device=getEnv("SCULPT_GPU","7900 XTX")
  let preset=take(640,4,12,height=360).finalRender
  let lock=int(round(int64(p.contact).float64/2000))
  if lock<45 or lock+8>=count:quit "Pickup outside the rehearsal edit"
  if paramStr(3)=="proof":
    for f in [0,lock-45,lock-12,lock,count-2]:
      let views= @[view(0),view(if f<lock+8:1 else:2)]
      views.renderGpuSurvey(dest / $f,f,device,preset,extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings())
  else:
    let movie=edit(view(0),Beat(tick:Tick((lock-21)*2000),name:"reach").cut(view(1)),
                   Beat(tick:Tick((lock+8)*2000),name:"answer").cut(view(2)))
    movie.renderGpuFinal(dest/"film",0,count,device,preset,extraMaterialGlsl=interiorGlsl,
      shaderBindings=interiorBindings(),pipeline=true,overlap=true,resident=true,hip=true)

run()
