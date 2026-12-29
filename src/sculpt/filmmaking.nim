## A director's script lowers to a recordedScene. Only the resulting tracks
## and the role choices are needed by the player.
import std/[macros,strutils]
import ./[screenplay,actorplan]
export screenplay, RoleStyle, Emotion

type
  Daypart* {.pure.} = enum dawn, morning, afternoon, evening, night
  Coverage*[M:enum;V:enum] = object
    eyes,opening:M
    closeup:V
    turn,lag:float32
  FilmSet*[A:enum;M:enum;V:enum;E:enum] = object
    people:array[A,Coverage[M,V]]
    away:M
  FilmScene*[A:enum;M:enum;V:enum;E:enum] = object
    title*,place*:string
    time*:Daypart
    inside*:bool
    styles*:array[A,RoleStyle]
    shotLines*:seq[int]       ## source line for each cut, in camera order
    script*:ScriptBook[A,M,V,E]

func coverage*[M,V](eyes,opening:M,closeup:V,turn=0.45'f32,lag=0.08'f32):Coverage[M,V] =
  Coverage[M,V](eyes:eyes,opening:opening,closeup:closeup,turn:turn,lag:lag)

func filmSet*[A,M,V,E](actors:typedesc[A],actions:typedesc[E],away:M,people:array[A,Coverage[M,V]]):FilmSet[A,M,V,E] =
  ## Resolve the set's eye marks and camera positions once for all its scenes.
  for actor in A:
    for other in A:
      if actor!=other and people[actor].eyes==people[other].eyes:
        raise newException(ValueError,"Each actor needs a distinct eye mark")
  FilmSet[A,M,V,E](people:people,away:away)

func direction*[A,M,V,E](film:FilmScene[A,M,V,E],who:A,base:ActorProfile):ActorProfile =
  base.actingAs(film.styles[who])

func compose[A,M,V,E](stage:FilmSet[A,M,V,E],title,place:string,time:Daypart,inside:bool,
                      roles:openArray[(A,RoleStyle)],shotLines:seq[int],
                      script:ScriptBook[A,M,V,E]):FilmScene[A,M,V,E] =
  if title.strip.len==0 or place.strip.len==0:
    raise newException(ValueError,"Missing scene title or location")
  result=FilmScene[A,M,V,E](title:title,place:place,time:time,inside:inside,script:script,shotLines:shotLines)
  for (actor,style) in roles:result.styles[actor]=style

template score[A,M,V,E](stage:FilmSet[A,M,V,E],body:untyped):untyped =
  recordedScene(A,M,V,E,body)

# Bind field access here so the expanded scene needs no imports for internals.
func member[A,M,V,E](stage:FilmSet[A,M,V,E],actor:A):Coverage[M,V] = stage.people[actor]
func eye(c:Coverage):auto = c.eyes
func first(c:Coverage):auto = c.opening
func single(c:Coverage):auto = c.closeup
func turnTime(c:Coverage):float32 = c.turn
func delay(c:Coverage):float32 = c.lag
func aside(stage:FilmSet):auto = stage.away

macro scene*(title,stage,body:untyped):untyped =
  ## A flat page of dialogue, cuts and beats. No scene-specific vocabulary
  ## is needed here. Actor, angle, mark and action types come from the set.
  let page=newStmtList()
  let styles=newNimNode(nnkBracket)
  let stageNode=stage
  var sources:seq[int]
  var castNames:seq[NimNode]
  var location,period,inside,shot,speaker,ending:NimNode
  proc command(n:NimNode):string =
    if n.kind notin {nnkCall,nnkCommand} or n[0].kind notin {nnkIdent,nnkSym}:
      error("Expected a line, camera change or direction",n)
    n[0].strVal
  proc actor(who:NimNode):NimNode = newCall(bindSym"member",stageNode,who)
  proc send(n:NimNode) =
    if shot.isNil:error("Establish the first shot before dialogue or directions",n)
    shot.add n
  proc emit(n:NimNode,name:string,args:varargs[NimNode]) =
    let call=newCall(ident(name))
    call.copyLineInfo(n)
    for a in args:call.add a
    send(call)
  proc camera(n,at:NimNode) =
    n.expectLen(2)
    let op=command(n)
    if op=="establish" and not shot.isNil:error("Establish once at the opening",n)
    let view=if op=="close":newCall(bindSym"single",actor(n[1])) else:n[1]
    let blockNode=newCall(ident"shot")
    blockNode.copyLineInfo(n)
    sources.add n.lineInfoObj.line
    if not at.isNil:blockNode.add at
    blockNode.add view
    shot=newStmtList()
    blockNode.add shot
    page.add blockNode
  proc direction(n:NimNode,at:NimNode=nil,frame=false) =
    if n.kind notin {nnkCall,nnkCommand}:error("Expected a direction",n)
    let methodCall=n[0].kind==nnkDotExpr
    let op=if methodCall:n[0][1].strVal else:command(n)
    if not methodCall and op in ["establish","cutTo","close"]:
      camera(n,at)
      return
    if frame:error("Use atFrame for cuts and atSecond for acting",n)
    proc watch(who,target:NimNode) =
      if at.isNil:emit(n,"look",who,target)
      else:emit(n,"look",who,target,at)
    if not methodCall and op=="meetEyes":
      n.expectLen(3)
      if n[1].eqIdent(n[2]):error("Choose two different actors",n)
      watch(n[1],newCall(bindSym"eye",actor(n[2])))
      watch(n[2],newCall(bindSym"eye",actor(n[1])))
    elif not methodCall and op=="eyesOn":
      n.expectLen(2)
      for who in castNames:
        if not who.eqIdent(n[1]):watch(who,newCall(bindSym"eye",actor(n[1])))
    elif methodCall:
      let who=n[0][0]
      case op
      of "looksAway","looksAt":
        var target:NimNode
        if op=="looksAway":
          n.expectLen(1)
          target=newCall(bindSym"aside",stageNode)
        else:
          n.expectLen(2)
          target=newCall(bindSym"eye",actor(n[1]))
        watch(who,target)
      of "plays":
        if at.isNil:
          n.expectLen(2)
          emit(n,"play",who,n[1])
        else:
          n.expectLen(3)
          let stop=newTree(nnkInfix,ident"+",at,n[2])
          emit(n,"play",who,n[1],newTree(nnkInfix,ident"..",at,stop))
      of "listens":
        n.expectLen(1)
        if not at.isNil:error("Listening applies to the entire recording",n)
        emit(n,"hearOut",who)
      of "feels":
        if not at.isNil or n.len notin [2,3]:error("Use actor.feels emotion[, strength] after a phrase",n)
        let mood=newDotExpr(bindSym"Emotion",n[1])
        if n.len==2:emit(n,"feel",who,mood)
        else:emit(n,"feel",who,mood,n[2])
      else:error("Unknown actor direction " & op,n)
    elif not at.isNil:
      case op
      of "look":
        n.expectLen(3)
        emit(n,"look",n[1],n[2],at)
      of "laugh":
        n.expectLen(4)
        emit(n,"laugh",n[1],at,n[2],n[3])
      else:error("A timed beat can cut, change gaze, play an action or laugh",n)
    elif op=="continues":
      n.expectLen(2)
      if speaker.isNil:error("No recording to continue",n)
      emit(n,"continueLine",speaker,n[1])
    elif op in ["play","look","feel","ramp","push","frameOn","travel","rackFocus","laugh","hearOut","silence","hold"]:
      send(n)
    elif op in ["say","continueLine"]:
      n.expectLen(3)
      speaker=n[1]
      send(n)
    else:
      if n.len notin [2,3] or n[1].kind notin {nnkStrLit,nnkTripleStrLit}:
        error("Expected actor \"dialogue\"[, action]",n)
      speaker=n[0]
      emit(n,"say",speaker,n[1])
      if n.len==3:emit(n,"play",speaker,n[2])
  for i,n in body:
    if n.kind in {nnkCall,nnkCommand} and n[0].kind==nnkDotExpr:
      direction(n)
      continue
    let op=command(n)
    case op
    of "interior","exterior":
      if i!=0:error("Open with one location and time of day",n)
      n.expectLen(3)
      location=n[1]
      period=newDotExpr(bindSym"Daypart",n[2])
      inside=newLit(op=="interior")
    of "roles":
      if i!=1 or location.isNil:error("Put roles immediately after the location",n)
      n.expectLen(2)
      n[1].expectKind nnkStmtList
      for entry in n[1]:
        if entry.kind!=nnkInfix or not entry[0].eqIdent("as"):error("Use actor as style",entry)
        let who=entry[1]
        who.expectKind nnkIdent
        castNames.add who
        styles.add newTree(nnkTupleConstr,who,newDotExpr(bindSym"RoleStyle",entry[2]))
        let c=actor(who)
        let intro=newCall(ident"actor",who,newCall(bindSym"first",c),
                          newCall(bindSym"turnTime",c),newCall(bindSym"delay",c))
        intro.copyLineInfo(entry)
        page.add intro
    of "onWord","afterWord","onLine","afterLine","atFrame","atSecond":
      n[^1].expectKind nnkStmtList
      var at:NimNode
      if op in ["atFrame","atSecond"]:
        n.expectLen(3)
        at=n[1]
      else:
        let timing=case op
          of "onWord":bindSym"onWord"
          of "afterWord":bindSym"afterWord"
          of "onLine":bindSym"onLine"
          else:bindSym"afterLine"
        at=newCall(timing)
        at.copyLineInfo(n)
        for j in 1..<(n.len-1):at.add n[j]
      for d in n[^1]:
        if op=="atSecond" and d.kind in {nnkCall,nnkCommand} and
            d[0].kind==nnkIdent and d[0].strVal in ["close","cutTo","establish"]:
          error("Lock camera cuts with atFrame",d)
        direction(d,at,op=="atFrame")
    of "finish":
      if i!=body.len-1:error("Nothing may follow finish",n)
      ending=n
    else:direction(n)
  if location.isNil or styles.len==0:error("Expected a location followed by roles",body)
  page.add(if ending.isNil:newCall(ident"finish") else:ending)
  result=newCall(bindSym"compose",stage,title,location,period,inside,styles,newLit(sources),
                 newCall(bindSym"score",stage,page))
