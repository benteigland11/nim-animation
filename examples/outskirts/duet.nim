## Two anatomical sources under the same direction, lens and lights.
import sculpt/[tailoring,cinema,portraitcast]
import ./tovin
from ./rell import flightDeck

let navigator* = castPortrait(adultBasis,FaceShape(jaw:0.34,angular:0.24,cheekbones:0.37,
  noseDepth:0.23,noseWidth:0.21,noseTip:0.12,lip:0.27,lowerLip:0.35,underEye:0.19),
  iris=vec3(0.043,0.037,0.024),hair=vec3(0.055,0.026,0.015),style=pulledBack,filmSkin=true,
  lidLift=[-0.14'f32,-0.12'f32],
  skin=portraitSkin(albedo=vec3(0.344,0.171,0.107)))

proc duet*(t:Tick):Exposure =
  let i = int64(t) div 2000
  let a = float32(i mod 24)/24
  let turn = ease(0.19,0.88,a)
  let glance = ease(0.18,0.34,a)
  let pose = yaw(radians(-0.29+0.48*turn))*pitch(radians(0.06-0.079*turn))
  let face = expression(blink=beat(0.17,0.25,0.28,0.4,a),smile=turn*0.22,
    concern=0.13+turn*0.16,frown=0.22*(1-turn))
  let mark = worldPoint(-0.51+0.79*glance,-0.16+0.124*glance,1.21)
  result = flightDeck(t,-0.52)
  result.photograph(lens(47,15,4.5),metres(0.923))
  result.light.diffuseBounces = 2
  result.art.dressTorso(root(),flight)
  let crown = root().child("actor",pose*moveBy(0,0.11,0))
  if i<24:
    result.art.addCastHead(crown,tovinRell,face,mark)
  else:
    result.art.addCastHead(crown,navigator,face,mark)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args = commandLineParams()
  if args.len<5:quit "duet out width samples workers frame [frame ...]",1
  createDir(args[0])
  let width = parseInt(args[1])
  let clean:LinearFinish = proc(img:var Image,g:Guides) = img.denoise(g)
  let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=width)
  for ix in 4..<args.len:
    let frame = parseInt(args[ix])
    if frame notin 0..47:quit "Use 0..23 or 24..47",1
    let image = expose(duet,frame,cfg,finish=clean)
    image.writeFrame(args[0]/align($frame,4,'0'))
    echo frame," ",image.faces
