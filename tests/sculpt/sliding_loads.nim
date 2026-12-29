import sculpt/sliding
import ../../examples/cafe/brake

let shot=rehearsal()
let control=rehearsal(softStop)
var peak,slide:float32
var count=0
for event in shot.slideImpacts:
  let t=event.tick
  let h=event.contact
  let x=shot.slideAt(0,t).offset
  doAssert h.impulse>0.1
  if count==0:
    doAssert h.first==0 and h.second==1
    doAssert abs(shot.slideAt(1,t).offset-x-0.093)<1e-6
    doAssert abs(int64(t)-39*2000)<24
  else:
    doAssert h.first == -1 and h.second==0
    doAssert abs(x+railLimit-0.0465)<1e-6
    doAssert abs(int64(t)-91*2000)<24
  inc count
  echo int64(t).float/48000," s ",h
doAssert count==2
for hit in control.slideImpacts: doAssert false,"Unexpected contact on gentle stop"
for k in 0..int64(takeDuration):
  let t=Tick(k)
  let a=shot.slideAt(0,t)
  let b=shot.slideAt(1,t)
  peak=max(peak,max(abs(a.slope),abs(b.slope)))
  slide=max(slide,a.offset-cups[0].x.float32)
  doAssert a.offset >= -railLimit+0.046499 and b.offset <= railLimit-0.046499
  doAssert b.offset-a.offset>=0.092999
  for i in 0..1:
    doAssert control.slideAt(i,t).offset==cups[i].x.float32
for t in [Tick(96000),takeDuration]:
  doAssert abs(control.deckAt(t)-shot.deckAt(t))<1e-6
  for i in 0..1:doAssert shot.slideAt(i,t).speed==0
for i in 0..1:
  doAssert abs(shot.slideAt(i,takeDuration).slope)<0.01
  doAssert shot.slideAt(i,Tick(-1))==shot.slideAt(i,Tick(0))
  doAssert shot.slideAt(i,Tick(300000))==shot.slideAt(i,takeDuration)
doAssert peak>0.18 and 0.063+0.041*peak<0.074 and slide>0.15
echo "PASS gentle and abrupt stops, peak slope ",peak,", travel ",slide," m"
