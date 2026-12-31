## See the scene as blocks in seconds, before anything is rendered. No graphics card.
## board TRUCK.json GT.json DIR side|film [EVERY]   writes DIR/board/0000.ppm ...
import std/[os,strformat,strutils]
import sculpt/compose
import ../breakwater/machine
import ../ford_gt/race_gt
when defined(trial):import ./trial as script ## Try a scene of your own: `scene trial, ...` in trial.nim.
else:import ./last_punch as script
import ./stage

let dir=paramStr(3)
let m=newFight(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2)),dir/"takes")
when defined(trial):m.trial
else:m.lastPunch
echo m.report
for g in m.cuts[0].take.nearest:echo &"{g.start:5.2f}  {g.hand:14} comes within {g.gap:.2f} m of {(if g.target==\"\":\"the air\" else:g.target)} at {g.at:.2f}"
if paramStr(4)=="numbers":quit 0
let into=dir/"board"
if dirExists(into):
  for f in walkFiles(into/"*.ppm"):removeFile f
createDir into
let every=if paramCount()>4:paramStr(5).parseFloat.float32 else:0.2'f32
var t=0'f32
var n=0
while t<m.past(0):
  var blocks:seq[Block]
  for gt in [false,true]:
    for h in m.hulls(gt,t):blocks.add (h,(if gt:vec3(0.3,0.5,0.95) else:vec3(0.95,0.3,0.22)))
  var v:fightcam.View
  if paramStr(4)=="side":
    let c=(m.centre(false,t)+m.centre(true,t))*0.5
    v=(vec3(24,3,c[2]),vec3(0,2.8,c[2]),44'f32)
  else:
    var i=0
    for k,s in m.shots:
      if t>=s.start:i=k
    v=m.shots[i].view(m,t,m.shots[i].start,(if i<m.shots.high:m.shots[i+1].start else:m.past(0)))
  writeFile(into / &"{n:04}.ppm",v.sketch(blocks,420,180))
  inc n
  t+=every
