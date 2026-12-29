## Dry atoms triggered once per recorded contact, independent of shutter samples.
import std/[os,json]
import sculpt/foley
import ./call_take
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

bindFoleyCatalog(OfficeAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

let take=gateTake()
let folder=paramStr(1)
let library=currentSourcePath().parentDir/"../../departments/sound-design/foley_lib"
var bank=initBank()
for atom in [faCafeCafeDoorClose1,faOutdoorsWoodStepDry,faCafeClothBrushSoft,faCafeCupClinkSoft]:
  let key=OfficeAtom.resolveAtomKey(atom)
  bank.loadAtomIntoBank(key,library/(key & ".wav"))
let first=take.first*2000
let samples=(take.past-take.first)*2000
var sheet=FoleySheet(name:"study",durationSec:samples/48000)
var steps,grips:int
for hit in parseFile(folder/"foley.json").cueImpacts:
  let n=int(hit.tick)-first
  if n notin 0..<samples:continue
  template strike(atom:OfficeAtom,speed,volume,cutoff:float64)=
    sheet.addCue FoleyCue(atomName:OfficeAtom.resolveAtomKey(atom),startSec:n/48000,
      rate:speed,gain:volume,pan:hit.pan*0.42,lpHz:cutoff,hpHz:58,fadeInMs:1.5,sliceDurSec:(if hit.id=="sole":0.151 else:0.0),fadeOutMs:51)
  case hit.id
  of "sole":
    let rate=[0.94,0.86,0.91,0.83,0.895][steps mod 5]
    let weight=hit.impulse*(if steps mod 2==0:0.72 else:0.62)
    strike(faCafeCafeDoorClose1,rate*1.16,weight,1120.0)
    strike(faOutdoorsWoodStepDry,rate,weight*0.011,1180.0)
    strike(faCafeClothBrushSoft,rate*0.93,weight*0.34,2700.0)
    inc steps
  of "grip.broth":
    strike(faCafeClothBrushSoft,0.89,0.22,5100.0)
    strike(faCafeCupClinkSoft,0.81,hit.impulse*0.52,4400.0)
    inc grips
  else:discard
if steps==0 or grips!=1:raise newException(ValueError,"Expected a walking pickup")
let pcm=renderFoleySheet(bank,sheet,tailSec=0.0,roomWet=0.12,roomDecay=0.27)
var interleaved=newSeq[float32](2*samples)
for i in 0..<samples:
  interleaved[2*i]=pcm.left[i]
  interleaved[2*i+1]=pcm.right[i]
let file=open(folder/"contacts.f32",fmWrite)
let bytes=sizeof(float32)*interleaved.len
doAssert file.writeBuffer(addr interleaved[0],bytes)==bytes
file.close()
echo "Footfalls ",steps,", cup grips ",grips,", stereo sample frames ",samples
