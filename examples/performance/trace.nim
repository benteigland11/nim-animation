## Word to screenplay, on-screen angle, exact actor controls and dependent curves.
import std/[json,os,strutils]
import ./rehearse

proc inspect*(version:int,who:Role,token:string,occurrence:int):JsonNode =
  let score=cuts[version]
  let plan=edits[version].plan
  let local=word(who,token,occurrence)
  let t=score.atMark(if who==professor:"firstLine" else:"reply")+local
  let frame=t div frameTicks
  let placement=plan.index.locate(FilmFrame(frame))
  let camera=plan.entries[placement.slot]
  let line=dialogue[who]
  let pose=score.poseAt(who,t)
  result= %*{"version":version,"source":"story/17_the_unasked_v3_final.fountain",
    "line":line.line,"text":line.text,"word":token,"occurrence":occurrence,
    "actor": $who,"localTick":local,"sceneTick":t,"frame":frame,
    "offsetInFrame":t mod frameTicks,"camera":camera.clip.id,"shot":camera.span,
    "nod":pose.nod,"glance":pose.glance,"muscles":{},"marks":[],"curves":[],
    "drawerJump":score.atMark("drawerJump")}
  for m,v in pose.face: result["muscles"][$m]= %v
  var related:seq[bool]
  for m in score.marks:
    let inside=m.tick==t or (m.parent>=0 and related[m.parent])
    related.add inside
    if inside: result["marks"].add %m
  for c in score.curves:
    if related[c.mark]:
      var item= %c
      item["anchor"]= %score.marks[c.mark].id
      result["curves"].add item

when isMainModule:
  if paramCount()!=3: quit "trace vale|corin WORD OCCURRENCE",2
  let role=case paramStr(1)
    of "vale":professor
    of "corin":archivist
    else: quit "Unknown speaker",2
  let token=paramStr(2).toLowerAscii
  let occurrence=parseInt(paramStr(3))
  try:
    echo pretty(%*[inspect(0,role,token,occurrence),inspect(1,role,token,occurrence)])
  except ValueError as e: quit e.msg,2
