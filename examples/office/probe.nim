## Rehearse the edit without allocating a renderer. Zero-based 24 fps.
import std/[json,os,strutils]
import sculpt/staging
import ./morning

let pause=if paramCount()>0:parseFloat(paramStr(1)) else:3.0
let s=morning(stillness=pause)
let ticks=int64(s.stageDuration)
let frames=(ticks+1999) div 2000
var views=newJArray()
var transfers=newJArray()
var old:Angle
for frame in 0..<frames:
  let t=Tick(frame*2000)
  let shot=s.viewAt(t)
  if frame==0 or old!=shot:
    let cup=s.propAt(broth,t)
    views.add %*{"frame":frame,"view": $shot,"cup":(if cup.held: $cup.owner else:"desk")}
  old=shot
  for a in Role:
    discard s.stageAt(a,t)
for h in s.contacts:
  if h.id!="sole":transfers.add %*{"event":h.id,"sample":int64(h.at),"point":h.point}
echo pretty(%*{"rate":48000,"samples":ticks,"fps":24,"frames":frames,
  "shots":views,"events":transfers,"contacts":s.contacts.len})
