import std/math
import sculpt/procession
import ../../examples/outskirts/[principals,passage,ensemble]

const mixed=gait(posture=slouchy,arms=loose,steps=proper,rhythm=loose)
static:
  doAssert mixed==mixGait(gait(slouchy),gait(loose),gait(proper),gait(loose))
  doAssert not compiles(block:
    const bad=gait(loose,arms=1.5)
    discard bad)
  doAssert not compiles(block:
    const bad=gait(proper,posture= -0.2)
    discard bad)
  doAssert not compiles(block:
    const bad=stepShape(clearance=0.2)
    discard bad)
  doAssert not compiles(block:
    const bad=gait(posture=slouchy,arms=loose,steps=proper,rhythm=42)
    discard bad)

# A change of costume, actor or order of sampling must never advance a clock.
for who in Player:
  let base=styles[who]
  let free=base.withGait(gait(loose))
  let tidy=base.withGait(gait(proper))
  let bowed=base.withGait(gait(slouchy))
  let hybrid=base.withGait(mixed)
  doAssert bowed.walkingSpeed(1)<free.walkingSpeed(1) and free.walkingSpeed(1)<tidy.walkingSpeed(1)
  doAssert hybrid.walkingSpeed(1)==free.walkingSpeed(1)
  doAssert free.grade==tidy.grade and tidy.grade==bowed.grade
  for n in countdown(80,0):
    let d=n.float32/20
    let b=base.walkBeat(d)
    let m=hybrid.walkBeat(d)
    let a=free.walkBeat(d)
    let p=tidy.walkBeat(d)
    let s=bowed.walkBeat(d)
    doAssert base.withGait(gait(neutral)).walkBeat(d)==b
    doAssert base.withGait(gait(loose,0,0,0,0)).walkBeat(d)==b
    doAssert base.withGait(gait(slouchy,steps=0,rhythm=0)).walkBeat(d).gait==b.gait
    doAssert m.gait==base.withGait(mixGait(Gait(),Gait(),gait(proper),gait(loose))).walkBeat(d).gait
    doAssert m.stance.rounding==s.stance.rounding
    doAssert m.stance.arms==a.stance.arms
    doAssert s.lift[2]>p.lift[2]+0.03
    doAssert s.stance.incline>p.stance.incline+0.10
    doAssert s.stance.shoulderTravel(builds[who],false)[2]>p.stance.shoulderTravel(builds[who],false)[2]
    doAssert hybrid.walkBeat(d)==m

  # Sweep at 480 Hz. Compare the world-space contact to the *first*
  # sample of the same pivot, including heel roll and heel lift.
  for look in [free,tidy,bowed,hybrid]:
    var anchors:array[2,array[2,Vec3]]
    var active:array[2,array[2,bool]]
    var hits:array[2,int]
    var drift,bone,variance:float32
    var last= -Inf.float32
    var prevRate=0'f32
    for n in -96..1920:
      let beat=look.steps(Tick(100*n))
      let w=beat.gait
      doAssert w.phase>last
      if n > -95:variance=max(variance,abs(w.phase-last-prevRate))
      prevRate=w.phase-last
      last=w.phase
      doAssert abs(w.legs[0].support+w.legs[1].support-1)<1e-5
      for i,leg in w.legs:
        bone=max(bone,abs(length(leg.hip-leg.knee)-look.thigh))
        bone=max(bone,abs(length(leg.knee-leg.ankle)-look.shin))
        for j,down in [leg.heelDown,leg.toeDown]:
          let point=localPoint(0,-ankleHeight,if j==0: -heelReach else:toeReach)
          let q=apply(beat.placement*leg.footMount(i==1),point).rawVec3
          doAssert q[1] >= -1e-6
          if down:
            doAssert abs(q[1])<1e-6
            if not active[i][j]:
              anchors[i][j]=q
              if j==0:inc hits[i]
            drift=max(drift,length(anchors[i][j]-q))
          active[i][j]=down
    doAssert min(hits[0],hits[1])>=3 and variance>1e-6
    doAssert drift<0.000003 and bone<0.000001
    echo "PASS ",who," speed ",look.walkingSpeed(1.064)," m/s, heel counts ",hits,
      ", maximum pivot drift ",1000*drift," mm"
