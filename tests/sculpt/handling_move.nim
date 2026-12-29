import sculpt/[handling,handrig]
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds
const crate=handledLoad(0.39,9)
for kind in HandlingKind:
  let lift=crate.moveLoad(kind,vec3(-0.115,1.04,0.46),vec3(0.125,if kind==HandlingKind.slide:1.04 else:1.11,0.46),Tick(72000),Tick(148000),0.105)
  for who in Player:
    var error:float32
    for tick in countup(0,220000,400):
      let p=lift.handlingPose(styles[who],builds[who],Tick(tick))
      if tick in 72000..148000:
        for i,m in p.hands:
          let target=crate.handleAt(p.center,i==1)
          let grip=apply(p.body.placement*m,Point[Local](inverse(gripSocket()).value.translationPart)).rawVec3
          error=max(error,length(target-grip))
    echo who," ",kind," ",error
    var low=1'f32
    var topGap=1'f32
    var slatGap=1'f32
    var worst=0
    for f in 0..111:
      let p=lift.handlingPose(styles[who],builds[who],Tick(f*2000))
      let h=p.handleHand
      for i,m in p.hands:
        let c=crate.handleAt(p.center,i==1)
        let hand=p.body.placement*m
        for v in h.flesh.vertices:
          let pos=apply(hand,v).rawVec3
          let d=pos-c
          if abs(d[1])<=0.087:
            let gap=length(vec3(d[0],0,d[2]))-0.016
            if gap<low:low=gap;worst=f
          if pos[2]>=0.303:topGap=min(topGap,pos[1]-0.87)
          if kind==HandlingKind.lift and pos[2]>=0.337 and pos[0]>=0.0035:slatGap=min(slatGap,pos[1]-0.94)
    echo who," low ",low," worst ",worst," counter ",topGap," raised ",slatGap
    doAssert error<0.00002 and low >= -0.000002 and topGap>0 and slatGap>0
