## Three readings of the word. The same local tick drives sound and face.
import std/[os,strutils,math]
import sculpt/[phonation,cinema,denoise]
import ../outskirts/quiet
import ./score

proc actorFrame(t:Tick):Exposure =
  let tick=clamp(int(t),0,3*rate-1)
  let local=tick mod rate
  let version=tick div rate
  let g=[direct,guarded,urgent][version].poseAt(local)
  let a=float32(local)/rate.float32
  let beat=sin(PI.float32*a)^2
  let nod=[0.021'f32,0.038,-0.028][version]*beat
  let blink=if version==1: blinkAt(a,0.73) else: 0'f32
  let base=expression(blink=blink,concern=0.16+0.18*beat,frown=0.25,inhale=0.15)
  var reading=Reading(her:true,emotion:voiceFace(g,base))
  reading.head=moveBy(0,-0.04*nod,0)*yaw(radians(-0.259'f32))*
    pitch(radians(-0.013'f32+nod))*roll(radians(0.021'f32))*moveBy(0,0.106,0)
  reading.target=worldPoint(-0.33,0.064,1.19)
  closeUp(t,reading,0.15)

proc finishImage(image:var Image,g:Guides) =
  for c in image.rgba.mitems:
    for k in 0..2: c[k]=min(18'f32,c[k])
  image.denoise(g)

if paramCount()<2: quit "portrait DIR FRAME [FRAME ...]",2
createDir(paramStr(1))
for arg in 2..paramCount():
  let f=parseInt(paramStr(arg))
  doAssert f in 0..71
  let image=expose(actorFrame,f,take(576,8,8,height=240),finish=finishImage)
  image.writeFrame(paramStr(1)/align($f,4,'0'))
  echo f
