## Compose independently typed performances without changing any scene clock.
import std/[algorithm, json, macros, strutils]
import ./filmmaking
import ../../cg/data_clip_frame_index_nim/src/clip_frame_index_lib as clips
from ../clock/api import tickAt
from ../../contracts/v1 import Rate
export filmmaking except screenplay

type
  Casting* = tuple[name:string, style:RoleStyle]
  ScenePage* = object
    id*,act*,title*,place*,action*:string
    inside*:bool
    time*:Daypart
    players*:seq[Casting]
    cuts*:seq[int]            ## Full local shot boundaries, including exclusive end.
    dialogue*:seq[tuple[speaker,text:string]]
  Performance*[A:enum;M:enum;V:enum;E:enum] = object
    page*:ScenePage
    direction*:FilmScene[A,M,V,E]
    tracks*:SceneScript[A,M,V,E]
  FilmPlan* = object
    title*:string
    fps*:int
    pages*:seq[ScenePage]
    index:ClipIndex
  FilmPosition* = object
    id*,act*:string
    slot*,local*,shot*,inShot*:int
    filmTick*,localTick*:int64
  Selection* = object
    id:string
    first,past,shot:int

func role(company:openArray[Casting],name:string):Casting =
  for c in company:
    if cmpIgnoreCase(c.name,name)==0:return c
  raise newException(ValueError,"Unknown cast member " & name)

func passage*(id,act,title,place:string,inside:bool,time:Daypart,action:string,
              duration:int,players:openArray[string],company:openArray[Casting]):ScenePage =
  ## A visual scene uses an existing rendered source or composition.
  if action.strip.len==0:raise newException(ValueError,"Missing action in " & id)
  result=ScenePage(id:id,act:act,title:title,place:place,time:time,inside:inside,
                   action:action,cuts: @[0,duration])
  for name in players:result.players.add company.role(name)

func rehearse*[A,M,V,E](id,act:string,film:FilmScene[A,M,V,E],take:openArray[RecordedLine],
                         company:openArray[Casting],fps:int):Performance[A,M,V,E] =
  ## Each scene gets a fresh copy of the company defaults. Local style wins.
  result.direction=film
  result.page=ScenePage(id:id,act:act,title:film.title,place:film.place,
                        inside:film.inside,time:film.time)
  for actor in A:
    let member=company.role($actor)
    if film.styles[actor]==RoleStyle.natural:result.direction.styles[actor]=member.style
    result.page.players.add (member.name,result.direction.styles[actor])
  try:
    result.tracks=film.script.perform(take,fps)
  except ValueError as err:
    raise newException(ValueError,id & ": " & err.msg)
  result.page.cuts=result.tracks.cuts
  for line in result.tracks.lines:result.page.dialogue.add ($line.speaker,line.text)

func filmPlan*(title:string,fps:int,pages:openArray[ScenePage]):FilmPlan =
  if title.strip.len==0 or fps notin 1..240:
    raise newException(ValueError,"Expected a film title and 1..240 fps")
  var specs:seq[ClipSpec]
  for p in pages:
    if p.title.strip.len==0 or p.place.strip.len==0 or p.act.strip.len==0:
      raise newException(ValueError,"Incomplete heading in " & p.id)
    if p.cuts.len<2 or p.cuts[0]!=0:raise newException(ValueError,"Missing opening in " & p.id)
    for i in 1..<p.cuts.len:
      if p.cuts[i]<=p.cuts[i-1]:raise newException(ValueError,"Invalid cuts in " & p.id)
    for i,c in p.players:
      for j in 0..<i:
        if cmpIgnoreCase(p.players[j].name,c.name)==0:
          raise newException(ValueError,"Repeated actor " & c.name & " in " & p.id)
    specs.add spec(p.id,p.id,frames(p.cuts[^1]))
  FilmPlan(title:title,fps:fps,pages: @pages,index:buildIndex(specs))

func frameCount*(plan:FilmPlan):int = plan.index.length

func slotOf(plan:FilmPlan,id:string):int =
  for i,p in plan.pages:
    if p.id==id:return i
  raise newException(ValueError,"Unknown scene " & id)

func filmFrameAt*(plan:FilmPlan,id:string,local:int):int =
  let i=plan.slotOf(id)
  let first=plan.index.startAt(i)
  let origin=int(plan.index.locate(FilmFrame(first)).local)
  if local<origin or local-origin>=plan.index.startAt(i+1)-first:
    raise newException(ValueError,"Frame outside the edit of " & id)
  first+(local-origin)

proc tick(f,fps:int):int64 =
  let t=tickAt(f,Rate(num:fps.int32,den:1))
  if t.issues.len>0:raise newException(ValueError,t.issues[0].message)
  int64(t.value)

proc positionAt*(plan:FilmPlan,f:int):FilmPosition =
  let (i,source)=plan.index.locate(FilmFrame(f))
  let p=plan.pages[i]
  let local=int(source)
  let shot=p.cuts.upperBound(local)
  FilmPosition(id:p.id,act:p.act,slot:i,local:local,shot:shot,
    inShot:local-p.cuts[shot-1],filmTick:tick(f,plan.fps),localTick:tick(local,plan.fps))

func whole*(id:string):Selection = Selection(id:id)
func onlyShot*(id:string,number:int):Selection =
  if number<1:raise newException(ValueError,"Shot numbers start at one")
  Selection(id:id,shot:number)
func excerpt*(id:string,first,past:int):Selection =
  if first<0 or past<=first:raise newException(ValueError,"Invalid excerpt")
  Selection(id:id,first:first,past:past)

func reviewCut*(plan:FilmPlan,items:openArray[Selection]):FilmPlan =
  ## Ranges are in original scene frames. A second trim can only narrow a cut.
  result.title=plan.title
  result.fps=plan.fps
  var specs:seq[ClipSpec]
  for pick in items:
    let i=plan.slotOf(pick.id)
    let p=plan.pages[i]
    let start=plan.index.startAt(i)
    let origin=int(plan.index.locate(FilmFrame(start)).local)
    let limit=origin+(plan.index.startAt(i+1)-start)
    var a=origin
    var b=limit
    if pick.shot>0:
      if pick.shot>=p.cuts.len:raise newException(ValueError,"Unknown shot in " & pick.id)
      a=p.cuts[pick.shot-1]
      b=p.cuts[pick.shot]
    elif pick.past!=0:
      a=pick.first
      b=pick.past
    if a<origin or b>limit:raise newException(ValueError,"Outside selected scene " & pick.id)
    specs.add spec(p.id,p.id,frames(b-a),frame(a),frames(p.cuts[^1]))
    result.pages.add p
  result.index=buildIndex(specs)

proc editList*(plan:FilmPlan):JsonNode =
  ## Half-open windows. Round absolute frame boundaries once, even at rates
  ## where a frame contains a fractional number of samples.
  result= %*{"title":plan.title,"fps":plan.fps,"frames":plan.frameCount,
             "samples":tick(plan.frameCount,plan.fps),"scenes":[]}
  for i,p in plan.pages:
    let first=plan.index.startAt(i)
    let past=plan.index.startAt(i+1)
    let origin=int(plan.index.locate(FilmFrame(first)).local)
    let limit=origin+(past-first)
    var row= %*{"id":p.id,"act":p.act,"title":p.title,"place":p.place,
      "inside":p.inside,"time": $p.time,"action":p.action,"players":[],
      "first":first,"past":past,"localFirst":origin,"localPast":limit,
      "startSample":tick(first,plan.fps),"pastSample":tick(past,plan.fps),
      "sourceSample":tick(origin,plan.fps),"sourcePastSample":tick(limit,plan.fps),"shots":[]}
    for c in p.players:row["players"].add %*{"name":c.name,"style": $c.style}
    for j in 1..<p.cuts.len:
      let a=max(origin,p.cuts[j-1])
      let b=min(limit,p.cuts[j])
      if a<b:
        row["shots"].add %*{"number":j,"first":first+(a-origin),"past":first+(b-origin),
                            "localFirst":a,"localPast":b}
    result["scenes"].add row

proc verb(n:NimNode):string =
  if n.kind notin {nnkCall,nnkCommand} or n[0].kind notin {nnkIdent,nnkSym}:
    error("Expected a screenplay direction",n)
  n[0].strVal

proc visual(n,act,company:NimNode):NimNode =
  let body=n[^1]
  if body.len<3 or verb(body[0]) notin ["interior","exterior"]:
    error("Open with a location, then action and finish",n)
  let heading=body[0]
  heading.expectLen(3)
  let players=newNimNode(nnkBracket)
  var action,duration:NimNode
  for i in 1..<body.len:
    let d=body[i]
    case verb(d)
    of "featuring":
      for j in 1..<d.len:
        d[j].expectKind nnkIdent
        players.add newLit(d[j].strVal)
    of "action":
      d.expectLen(2)
      if not action.isNil:error("Give one action description per visual scene",d)
      action=d[1]
    of "finish":
      d.expectLen(2)
      if i!=body.len-1:error("Nothing may follow finish",d)
      duration=d[1]
    else:error("Expected featuring, action or finish",d)
  if action.isNil or duration.isNil:error("A visual scene needs action and finish",n)
  result=newCall(bindSym"passage",newLit(n[1].strVal),act,n[2],heading[1],
                 newLit(verb(heading)=="interior"),newDotExpr(bindSym"Daypart",heading[2]),
                 action,duration,players,company)
  result.copyLineInfo(n)

proc lowerFeatureScript(title,fps,body:NimNode):NimNode {.compileTime.} =
  let steps=newStmtList()
  let roster=newNimNode(nnkBracket)
  let pages=newNimNode(nnkBracket)
  let scenes=newNimNode(nnkTupleConstr)
  let rate=genSym(nskLet,"fps")
  steps.add newLetStmt(rate,fps)
  var keys,people:seq[NimNode]
  for i,section in body:
    case verb(section)
    of "company":
      if i!=0:error("Place one company before the first act",section)
      section.expectLen(2)
      section[1].expectKind nnkStmtList
      for entry in section[1]:
        if entry.kind!=nnkInfix or not entry[0].eqIdent("as"):error("Expected actor as style",entry)
        let name=entry[1]
        name.expectKind nnkIdent
        for old in people:
          if cmpIgnoreCase(old.strVal,name.strVal)==0:error("Duplicate cast member",name)
        people.add name
        roster.add newTree(nnkTupleConstr,newLit(name.strVal),newDotExpr(bindSym"RoleStyle",entry[2]))
    of "act":
      section.expectLen(3)
      section[2].expectKind nnkStmtList
      let act=genSym(nskLet,"act")
      steps.add newLetStmt(act,section[1])
      for n in section[2]:
        if verb(n)!="scene" or n.len<4:error("Expected a named scene",n)
        let key=n[1]
        key.expectKind nnkIdent
        for old in keys:
          if old.eqIdent(key):error("Duplicate scene. First declaration at " & old.lineInfo,key)
        keys.add key
        let local=genSym(nskLet,key.strVal)
        let nested=n[^1].kind==nnkStmtList
        if nested and n.len==4:
          steps.add newLetStmt(local,visual(n,act,roster))
          pages.add local
        else:
          var definition,take:NimNode
          if nested:
            n.expectLen(6)
            let page=n[5].copyNimTree
            # A returning cast can inherit the company in one line. The set
            # still checks the actor enum and requires every seat exactly once.
            if page.len>1 and page[1].kind in {nnkCall,nnkCommand} and
                page[1][0].eqIdent("featuring"):
              let players=newStmtList()
              for j in 1..<page[1].len:
                let who=page[1][j]
                let role=newTree(nnkInfix,ident"as",who,ident"natural")
                role.copyLineInfo(who)
                players.add role
              page[1]=newCall(ident"roles",players)
            let reading=genSym(nskConst,"reading")
            let call=newCall(bindSym"scene",n[2],n[3],page)
            call.copyLineInfo(n)
            steps.add newTree(nnkConstSection,newTree(nnkConstDef,reading,newEmptyNode(),call))
            definition=reading
            take=n[4]
          else:
            n.expectLen(4)
            definition=n[2]
            take=n[3]
          let call=newCall(bindSym"rehearse",newLit(key.strVal),act,definition,take,roster,rate)
          call.copyLineInfo(n)
          steps.add newLetStmt(local,call)
          pages.add newDotExpr(local,ident"page")
        scenes.add newTree(nnkExprColonExpr,key,local)
    else:error("Expected company or act",section)
  if keys.len==0:error("A screenplay needs scenes",body)
  let plan=newCall(bindSym"filmPlan",title,rate,pages)
  steps.add newTree(nnkTupleConstr,newTree(nnkExprColonExpr,ident"plan",plan),
                    newTree(nnkExprColonExpr,ident"scenes",scenes))
  result=newBlockStmt(steps)

macro featureScript*(title,fps,body:untyped):untyped =
  ## Unambiguous alias for multi-scene feature screenplays when importing
  ## `sculpt/feature` alongside `sculpt/screenplay`.
  lowerFeatureScript(title,fps,body)

macro screenplay*(title,fps,body:untyped):untyped =
  ## Produce a common film plan and a tuple of named, fully typed local scenes.
  ## Both inline pages and imported performances use the same scene compiler.
  lowerFeatureScript(title,fps,body)
