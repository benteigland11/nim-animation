## Mechanical and breath cues for One More. No shutter subsampling here.
import std/[math,os,json]
import sculpt/[laughter,foley,tailoring]
import ./booth_act, ./principals
import ../voice/[score,wav]

let dir=paramStr(1)
createDir(dir)
const samples=(frames+60)*2000
let mic=listener(worldPoint(0,0,0.86),worldPoint(0,0,0))
let lens=worldPoint(-0.03,0.13,0.56)
var stage=soundStage(Tick(samples))
stage.impact("switch",Tick(5800),0.63,mic,worldPoint(-0.31,-0.18,0.59))
for i in photos:stage.impact("shutter",Tick(i*2000),1,mic,lens)
stage.impact("print",Tick(frames*2000),0.9,mic,worldPoint(0,-0.17,0.57))
let role=castList[corinDace].role
var keys:seq[Key[22]]
var prior=posture(Tick(-160)).shift
var last=0'f32
for k in countup(0,frames*2000,160):
  let t=Tick(k)
  let s=k.float64/rate
  let l=chuckles.laughAt(t)
  let p=performance(role,t)
  let b=p.body
  let at=worldPoint(root(),apply(b.head,Point[Local](role.anatomy.mouth)))
  let q=posture(t).shift
  let inhale=max(0'f32,(b.response.breath-last)*300)
  stage.control("air",t,l.air,mic,at)
  stage.control("in",t,min(1'f32,0.28*inhale),mic,at)
  stage.control("cloth",t,min(1'f32,length(q-prior)*800),mic,worldPoint(q[0],-0.16,q[2]))
  stage.control("throat",t,1,mic,at)
  last=b.response.breath
  prior=q
  # Breath noise leads the brief voiced part of each puff.
  let airflow=l.air.float64
  let pressure=airflow*max(0.0,1.0-0.62*l.bounce.float64)
  let catch=exp(-pow((s-6.29)/0.119,2))+0.53*exp(-pow((s-7.80)/0.16,2))
  let hz=215+56*airflow+24*sin(5.8*s)+42*l.jaw.float64-38*l.bounce.float64+
    92*exp(-pow((s-6.52)/0.095,2))+73*exp(-pow((s-7.93)/0.071,2))
  var area=resampleAreas[22](uhArea)
  for j,a in resampleAreas[22](ahArea):area[j]+=0.19*l.jaw.float64*(a-area[j])
  let effort=(0.205+0.075*cos(10.4*s))*pressure+0.022*catch
  var g=pose(area,hz,effort,jaw=l.jaw.float64,spread=0.46,
    openness=0.81,breath=0.93,instability=0.82)
  g.velum=0.39+0.26*l.bounce.float64
  g.areas[^1]*=0.33+0.37*l.jaw.float64
  g.excitation.softness=0.83
  g.excitation.leak=0.86
  keys.add Key[22](tick:k,pose:g)
writeFile(dir/"events.json",$stage.cueSheet)
let phrase=score.build(rate,keys)
var v=voice(phrase,wordWalls,seed,Radiation(fold:integratedLF,dampingHz:3280,coupling:0.31))
var pcm=newSeq[float64](samples)
for k in 0..<phrase.duration:pcm[k]=v.nextSample()
pcm.save("laugh",1,dir)
