import std/[math,strutils]
import sculpt/[cinema,stride]
import ../../examples/outskirts/beside

proc footChecks() =
  var worstSlide, worstError: float32
  var contacts = 0
  for step in [0.30'f32,0.574,0.60]:
    var last:WalkPose
    var prev:float32
    for n in -1000..6000:
      let d = n.float32*0.001
      let p = walking(d,step,0.318)
      doAssert p.legs[0].planted or p.legs[1].planted
      for i,leg in p.legs:
        let other = last.legs[i]
        for k in [leg.knee-leg.hip,leg.knee-leg.ankle]:
          worstError = max(worstError,abs(length(k)-0.457'f32))
        doAssert leg.knee[2] < (leg.hip[2]+leg.ankle[2])*0.5
        # The shoe bottom spans [-0.201, 0.075] from the ankle along local Z.
        for z in [-0.201'f32,0.075]:
          let sole = leg.ankle[1]-0.083*cos(leg.pitch)-z*sin(leg.pitch)
          doAssert sole > -1e-5
          if leg.planted: doAssert abs(sole)<1e-6
        if leg.planted and other.planted:
          let slip = (leg.ankle[2]-d)-(other.ankle[2]-prev)
          worstSlide = max(worstSlide,abs(slip))
          inc contacts
        if n > -1000: doAssert length(leg.ankle-other.ankle)<0.005
      last = p
      prev = d
  doAssert contacts>20000 and worstSlide<2e-6 and worstError<1e-6
  echo "PASS grounded soles, ",contacts," contact intervals, max slip ",worstSlide,
       " m, max segment error ",worstError," m"
  for invalid in [0'f32,0.7,float32(NaN)]:
    var caught = false
    try: discard walking(0,invalid)
    except ValueError: caught=true
    doAssert caught

proc rollingChecks() =
  # Exercise the authored width, heel lead and angles on the two ends of
  # the stride range. Both pivots must remain continuous at cycle wrap.
  const rolls=[footRoll(0.46,0.10,0.12,0.45),footRoll(0.56,0.18,0.34,0.80)]
  for step in [0.30'f32,0.60]:
    for shoe in rolls:
      var prev:WalkPose
      for n in -100..2100:
        let d=n.float32*step*0.001
        let gait=walking(d,step,rollToe=true,shoe=shoe)
        for i,leg in gait.legs:
          if n > -100:
            doAssert length(leg.ankle-prev.legs[i].ankle)<0.003
            doAssert length(leg.knee-prev.legs[i].knee)<0.004
          for pivot in [-heelReach,toeReach]:
            let y=leg.ankle[1]-ankleHeight*cos(leg.pitch)+pivot*sin(leg.pitch)
            doAssert y >= -1e-6
            if (if pivot>0:leg.toeDown else:leg.heelDown):doAssert abs(y)<1e-6
        prev=gait
  let narrow=walking(0,rollToe=true,shoe=rolls[0]).legs[0]
  let wide=walking(0,rollToe=true,shoe=rolls[1]).legs[0]
  doAssert abs(narrow.ankle[0]-wide.ankle[0]-0.040)<1e-6
  doAssert abs(narrow.ankle[2]-wide.ankle[2]-0.054)<1e-6
  echo "PASS rolling heel and toe, ankle and knee continuity, foot spacing"

proc blockingChecks() =
  var before = 1'f32
  for n in 0..143:
    let time = Tick(2000*n)
    let gap = progress(time,true)-progress(time,false)
    doAssert gap>=0 and gap<=before+1e-6
    if n==0: doAssert gap>0.5
    if n>=110: doAssert gap==0
    before = gap
  for n in [0,67,143]:
    let frame = expose(beside.beside,n,take(216,2,4,height=90),true)
    var body:array[2,int]
    for id in frame.image.labels:
      if id==0: continue
      let path = string(frame.names[id-1])
      if path.startsWith("/promenade/Vale/"): inc body[0]
      if path.startsWith("/promenade/Corin/"): inc body[1]
    doAssert min(body[0],body[1])>200
    if n==67:
      let single = expose(beside.beside,n,take(216,2,1,height=90),true)
      doAssert single.image.rgba==frame.image.rgba
      doAssert single.image.labels==frame.image.labels
    echo "PASS visible walkers ",body," at frame ",n
  echo "PASS side by side for final 34 frames, repeatable across workers"

footChecks()
rollingChecks()
blockingChecks()

block matchCameras:
  let t = Tick(67*2000)
  let wide = beside.beside(t)
  let view = overlook(t)
  doAssert wide.art.camera != view.art.camera
  doAssert wide.light.focus != view.light.focus and wide.light.sun == view.light.sun
  doAssert wide.art.pieces.len == view.art.pieces.len
  var found: set[0..4]
  for i,piece in wide.art.pieces:
    let other = view.art.pieces[i]
    let name = string(piece.id)
    doAssert name == string(other.id) and piece.toWorld == other.toWorld
    doAssert piece.mesh.vertices == other.mesh.vertices
    for k,prefix in ["/promenade/Corin/","/promenade/Vale/","/ridge/","/stand/","/college/"]:
      if name.startsWith(prefix): found.incl(k)
  doAssert found.card==5
  echo "PASS camera coverage has identical staging across ", wide.art.pieces.len," pieces"
