import sculpt/socketrail

const shutters=driveBank(1,4,0.5,[2'f32,1,1])
static:
  doAssert shutters==actuatorCascade(1,4,0.5,[2'f32,1,1])
  doAssert not compiles(block:
    let invalid=driveBank(0,1,0.2,[1'f32,0])
    discard invalid)
  doAssert not compiles(block:
    let invalid=driveBank(0,1,1.1,[1'f32,1])
    discard invalid)
  doAssert shutters[1].release<shutters[0].seat
  doAssert shutters[2].seat==4
let partial=shutters.cascadeAt(seconds(2),10,30)
doAssert partial[0]>10 and partial[0]<30
doAssert partial[1]==10 and partial[2]==10
for i,stroke in shutters:
  doAssert shutters.cascadeAt(seconds(stroke.release),30,10)[i]==30
  doAssert shutters.cascadeAt(seconds(stroke.seat),30,10)[i]==10

const
  lift=driveBank(1,1.6,0.42,[0.41'f32,1.6,0.89])
  shut=driveBank(1.78,2.38,0.32,[1.1'f32,0.5,1.52])
  plates=shuttleBank(lift,shut,reverseReturn=true)
static:
  doAssert not compiles(block:
    const bad=shuttleBank(lift,lift)
    discard bad)
  doAssert plates.inward[2]==shut[0]
  doAssert plates.inward[0]==shut[2]
for i,stroke in lift:
  doAssert plates.opening(i,seconds(stroke.release))==0
  doAssert plates.opening(i,seconds(stroke.seat))==1
  doAssert plates.opening(i,seconds(plates.inward[i].release))==1
  doAssert plates.opening(i,seconds(plates.inward[i].seat))==0
  doAssert plates.opening(i,seconds(3))<0.00001

# A short slide can already be on its way back as its neighbour extends.
const crossing=shuttleBank(
  driveBank(0,1,1,[0.2'f32,1]),
  driveBank(0.3,1.9,0,[1'f32,1]))
let before=seconds(0.48)
let after=seconds(0.52)
doAssert crossing.opening(0,before)>crossing.opening(0,after)
doAssert crossing.opening(1,before)<crossing.opening(1,after)
doAssert crossing.opening(0,seconds(1.13))>0 # recoil after the first seat
