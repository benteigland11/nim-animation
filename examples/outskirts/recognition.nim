## Tovin recognizes the signal, catches his breath and contains the reaction.
import sculpt/[tailoring,cinema,embodiment]
import ./tovin
from ./rell import flightCue, flightDeck
from ./portlight import addWindow

let signal* = recognize(Tick(22400)).holdBreath(0.52).suppressFear(0.78)

proc recognition*(t:Tick):Exposure =
  let cue = flightCue(t)
  let eyes = tovinRell.role.eyes
  let body = signal.respond(t).directBody(cue.face,cue.head,(eyes[0]+eyes[1])*0.5)
  result = flightDeck(t,cue.turn,port=false)
  result.art.dressTorso(root(),flight,body.response.breath,body.response.brace,body.collar)
  result.art.addReaction(root(),tovinRell,body,cue.mark,moveBy(0,0.105,0))
  result.addWindow(t)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args = commandLineParams()
  if args.len<5:quit "recognition out width samples workers frame [frame ...]",1
  createDir(args[0])
  let width = parseInt(args[1])
  let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=width*9 div 16)
  let clean:LinearFinish = proc(image:var Image,g:Guides) = image.denoise(g)
  for ix in 4..<args.len:
    let frame = parseInt(args[ix])
    if frame notin 0..47:quit "Expected frame 0 through 47",1
    let stem = args[0]/align($frame,4,'0')
    let picture = expose(recognition,frame,cfg,finish=clean,linearPath=stem & ".lin")
    picture.writeFrame(stem)
    echo frame
