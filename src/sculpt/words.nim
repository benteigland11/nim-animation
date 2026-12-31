## Grow a scene language one proc at a time, and let the compiler teach it.
##
## A word is an ordinary proc with a doc comment and a few things people might call it:
##
##   proc strikes*(f: Fight, who: Player, at: Spot, hard = 1'f32) {.word: "hit punch jab".} =
##     ## Drive a fist through a point on somebody.
##
## `scene` reads sentences made of those words. Nothing is listed anywhere else: the
## grammar, the errors and the vocabulary all come from the procs that were compiled in.
## Write the word you wish existed. If something close exists the compiler names it and
## shows how to use it and which line to read. If not, it writes the first line of the
## proc for you. The source is the manual: open it, and make the word better.
##
## A stage of your own needs four names in scope: `Fight`, the state every word takes
## first; `Player`, somebody; `Operator`, the camera; `Spot`, a place on somebody. Also
## `open(f,title)`, `player(f,name)`, `begin(f,sentence,word)` and `close(f)`, which
## `scene` calls around the sentences.
import std/[macros,macrocache,strutils,algorithm]

const
  book = CacheSeq"sculpt.words"
  shelf = CacheSeq"sculpt.values"

type
  Slot = object
    name,kind,default:string
  Entry = object
    name,says,does,home:string
    slots:seq[Slot]    ## Without the stage, which every word takes first.
    actor:bool         ## Said of somebody: `gt strikes ...`, not `mood dread`.
    lens:bool          ## Said of the camera.
    part:bool          ## A place on somebody: `gt.knee`.

# ---- What a word is, read off its own proc ----------------------------------
proc docOf(def:NimNode):string =
  proc dig(n:NimNode):string =
    if n.kind==nnkCommentStmt:return n.strVal
    for c in n:
      if c.kind in {nnkCommentStmt,nnkStmtList}:
        result=dig(c)
        if result.len>0:return
  dig(def.body).splitLines.join(" ").strip

proc plain(n:NimNode):string =
  ## A default as an author would type it: 1.0, not 1'f32.
  if n.kind==nnkEmpty:"" else:n.repr.replace("'f32","").replace("'f64","")

proc entryOf(n:NimNode):Entry =
  result=Entry(name:n[0].strVal,says:n[1].strVal,does:n[2].strVal,home:n[3].strVal)
  for s in n[4]:result.slots.add Slot(name:s[0].strVal,kind:s[1].strVal,default:s[2].strVal)
  if result.slots[0].kind=="Player":result.part=true
  else:
    result.slots.delete 0
    if result.slots.len>0 and result.slots[0].kind=="Player" and result.slots[0].name=="who":
      result.actor=true
      result.slots.delete 0
    elif result.slots.len>0 and result.slots[0].kind=="Operator":
      result.lens=true
      result.slots.delete 0

proc entries():seq[Entry] =
  for n in book:result.add entryOf(n)

func sort(e:Entry):int=(if e.part:3 elif e.actor:0 elif e.lens:1 else:2)

# ---- Finding a word nobody remembers ----------------------------------------
proc stem(w:string):string =
  ## Enough English to see that punches, punching and punched are one word.
  result=w.toLowerAscii
  for tail in ["ing","ed","es","s"]:
    if result.len>tail.len+2 and result.endsWith(tail):
      result.setLen result.len-tail.len
      break
  if result.len>3 and result[^1]=='e':result.setLen result.len-1
  if result.len>3 and result[^1]==result[^2]:result.setLen result.len-1

proc stems(text:string):seq[string] =
  ## camelCase and snake_case are phrases.
  var w=""
  for c in text & " ":
    if c in {'a'..'z','A'..'Z'} and not (c in {'A'..'Z'} and w.len>0):w.add c
    else:
      if w.len>1:result.add stem(w)
      w=if c in {'A'..'Z'}: $c else:""

proc repoPath(file:string):string =
  ## Where to open it from the project folder.
  for top in ["/examples/","/src/","/cg/","/tests/","/world/"]:
    let i=file.rfind(top)
    if i>=0:return file[i+1..^1]
  file

macro word*(says:static string,def:untyped):untyped =
  ## Teach the scene language this proc. `says` holds other names for it, for whoever
  ## does not know the word yet.
  def.expectKind {nnkProcDef,nnkFuncDef}
  let does=docOf(def)
  if does.len==0:error("Say what `" & def.name.strVal & "` does in a ## comment. The compiler shows it to whoever needs this word",def)
  if says.strip.len==0:error("Give `" & def.name.strVal & "` a few other names people would look for",def)
  let slots=newNimNode(nnkStmtList)
  for i in 1..<def.params.len:
    let d=def.params[i]
    for k in 0..<d.len-2:
      slots.add nnkPar.newTree(newLit($d[k].basename),newLit(d[^2].repr),newLit(plain(d[^1])))
  if slots.len==0:error("A word takes the stage as its first parameter",def)
  let at=def.lineInfoObj
  let row=nnkPar.newTree(newLit($def.name.basename),newLit(says),newLit(does),
    newLit(repoPath(at.filename) & ":" & $at.line),slots)
  # One idea, one word. A second name for something belongs in the first one's list.
  let e=entryOf(row)
  for old in entries():
    if old.sort!=e.sort:continue
    if old.name.nimIdentNormalize==e.name.nimIdentNormalize:
      error("`" & e.name & "` is already a word, at " & old.home & ". Improve that one, or give it another option",def.name)
    if stem(e.name) in stems(old.says):
      error("`" & e.name & "` is another name for `" & old.name & "` (" & old.home & "): " & old.does &
        " Improve that one. If they really differ, take the name off its list first",def.name)
  book.add row
  def

macro values*(body:untyped):untyped =
  ## Named choices a word can take, declared as the plain consts they are:
  ##   values:
  ##     const dread* = Mood(light: 0.6)
  ## The errors list them, and a name that is not one of them is caught with the rest.
  result=body
  for section in body:
    section.expectKind nnkConstSection
    for d in section:
      if d[2].kind notin {nnkObjConstr,nnkCall}:error("Write the type out: Mood(light: 0.6)",d[2])
      shelf.add nnkPar.newTree(newLit(d[2][0].strVal),newLit($d[0].basename))

proc choices(kind:string):seq[string] =
  ## What can stand in for a type. Places and named values are the ones compiled in.
  if kind=="Spot":
    for e in entries():
      if e.part:result.add "somebody." & e.name
  for v in shelf:
    if v[0].strVal==kind:result.add v[1].strVal

proc sample(s:Slot):string =
  let known=choices(s.kind)
  if s.default.len>0:s.name & " = " & s.default
  elif s.kind=="Player":"somebody"
  elif known.len>0:known.join("|")
  else:s.name

proc usage(e:Entry):string =
  ## How to say it. Built from the signature, so it cannot go out of date.
  if e.part:return "somebody." & e.name
  result=(if e.actor:"somebody " elif e.lens:"camera " else:"") & e.name
  for i,s in e.slots:
    # An option straight after a verb needs its comma.
    result.add (if i>0 or (s.default.len>0 and (e.actor or e.lens)):", " else:" ") & sample(s)

proc apart(a,b:string):int =
  ## Edits between two spellings.
  var row=newSeq[int](b.len+1)
  for j in 0..b.len:row[j]=j
  for i in 1..a.len:
    var was=row[0]
    row[0]=i
    for j in 1..b.len:
      let keep=was+(if a[i-1]==b[j-1]:0 else:1)
      was=row[j]
      row[j]=min(keep,min(row[j],row[j-1])+1)
  row[b.len]

proc nearness(e:Entry,asked:string):int =
  let q=stems(asked)
  let names=stems(e.name)
  let says=stems(e.says)
  let does=stems(e.does)
  for w in q:
    if w in names:result+=12
    elif w in says:result+=9
    elif w in does:result+=2
  let gap=apart(asked.toLowerAscii,e.name.toLowerAscii)
  if gap<=max(1,asked.len div 4):result+=8-gap

proc nearest(all:seq[Entry],asked:string,keep:proc(e:Entry):bool,most=2):seq[Entry] =
  var ranked:seq[(int,int)]
  for i,e in all:
    if keep(e):
      let n=e.nearness(asked)
      if n>1:ranked.add (-n,i)
  ranked.sort
  for r in ranked:
    if result.len<most and r[0]*2<=ranked[0][0]:result.add all[r[1]]

proc list(names:seq[string]):string =
  for i,n in names:
    result.add (if i==0:"" elif i==names.high:" and " else:", ") & n

proc vocabulary(all:seq[Entry]):string =
  for (title,want) in [("Somebody does something",0),("Camera",1),("Anything else",2),("Places on somebody",3)]:
    var lines=""
    for e in all:
      if e.sort==want:lines.add "\n    " & e.usage & "\n        " & e.does.split(". ")[0].strip(chars={'.'}) & "  (" & e.home & ")"
    if lines.len>0:result.add "\n  " & title & lines

# ---- Sentences --------------------------------------------------------------
proc flat(n:NimNode):seq[NimNode] =
  ## `gt strikes bw.knee, hard = 2` nests to the right. Undo that.
  if n.kind in {nnkCommand,nnkCall}:
    for i,c in n:
      if i>0 and c.kind==nnkCommand:result.add flat(c)
      else:result.add c
  else:result.add n

proc guessed(n:NimNode,cast0:seq[string]):string =
  case n.kind
  of nnkIntLit..nnkFloat64Lit,nnkPrefix:"float32"
  of nnkStrLit:"string"
  of nnkDotExpr:"Spot"
  of nnkIdent:(if n.strVal in cast0:"Player" else:"auto")
  else:"auto"

macro scene*(name:untyped,rest:varargs[untyped]):untyped =
  ## `scene lastPunch, breakwater, gt:` and then sentences, in the order things happen.
  ## Every mistake in the scene is reported at once.
  let body=rest[^1]
  let all=entries()
  var cast0:seq[string]
  for i in 0..<rest.len-1:cast0.add rest[i].strVal
  var wrong:seq[string]
  var first:NimNode
  proc complain(n:NimNode,text:string) =
    if first==nil:first=n
    wrong.add "line " & $n.lineInfoObj.line & ": " & text
  let stage=genSym(nskParam,"stage")
  let steps=newStmtList()
  var said=0

  proc checkPlace(n:NimNode) =
    ## A dot on somebody has to name a place words know.
    if n.kind==nnkDotExpr and n[0].kind==nnkIdent and n[1].kind==nnkIdent:
      if n[0].strVal notin cast0:
        complain(n,"Nobody called `" & n[0].strVal & "` is in this scene. It has " & list(cast0) & ".")
        return
      var places:seq[string]
      for e in all:
        if e.part:
          if n[1].eqIdent(e.name):return
          places.add e.name
      let near=all.nearest(n[1].strVal,proc(e:Entry):bool=e.part,1)
      complain(n,"No place `" & n[1].strVal & "` on anybody. " &
        (if near.len>0:"You may want `" & near[0].name & "`. " else:"") & "There are " & list(places) & ".")

  proc unknown(at:NimNode,verb:string,whole:seq[NimNode],actor,lens:bool) =
    let near=all.nearest(verb,proc(e:Entry):bool=not e.part)
    var text="No word `" & verb & "`."
    if near.len>0 and near[0].nearness(verb)>=6 and near[0].actor==actor and near[0].lens==lens:
      text.add " Say `" & near[0].name & "`:\n    " & near[0].usage & "\n        " & near[0].does & "\n        Source: " & near[0].home
      complain(at,text)
      return
    if near.len>0:
      text.add " Nearest:"
      for e in near:text.add "\n    " & e.usage & "\n        " & e.does & "\n        Source: " & e.home
    else:
      text.add " Nothing here is close to it. These are:"
      for e in all:
        if not e.part and e.actor==actor and e.lens==lens:text.add "\n    " & e.usage
    var sig="proc " & verb & "*(f: Fight" & (if actor:", who: Player" elif lens:", camera: Operator" else:"")
    var n=0
    for a in whole:
      if a.kind==nnkExprEqExpr:sig.add ", " & a[0].repr & " = " & a[1].repr
      else:
        inc n
        let kind=guessed(a,cast0)
        sig.add ", " & (case kind
          of "Player":"whom"
          of "Spot":"at"
          else:"amount") & (if n>1: $n else:"") & ": " & kind
    for e in all:
      if e.actor==actor and e.lens==lens and not e.part:
        text.add "\n  Read how the others are built, from " & e.home & ", and what they stand on beside it."
        break
    text.add "\n  Then teach it there:\n    " & sig & ") {.word: \"other names for it\".} =\n      ## What we see."
    complain(at,text)

  for line in body:
    if line.kind in {nnkCommentStmt,nnkDiscardStmt}:continue
    inc said
    var w=flat(line)
    if w.len>1 and w[1].kind==nnkExprEqExpr and w[1][0].kind==nnkCommand:
      # `camera watches near = 9`, without the comma, is just as clear.
      let (verb,option)=(w[1][0][0],w[1][0][1])
      w=w[0..0] & @[verb,nnkExprEqExpr.newTree(option,w[1][1])] & w[2..^1]
    let head=w[0]
    if head.kind!=nnkIdent:
      complain(line,"A sentence starts with somebody, `camera`, or a word like `mood`.")
      continue
    var actor,lens=false
    var verb=head
    var args:seq[NimNode]
    if head.strVal in cast0 or head.eqIdent"camera":
      actor=not head.eqIdent"camera"
      lens=not actor
      if w.len<2 or w[1].kind!=nnkIdent:
        complain(line,"What does `" & head.strVal & "` do? Follow it with a word.")
        continue
      verb=w[1]
      args=w[2..^1]
    else:args=w[1..^1]
    var found= -1
    var elsewhere= -1
    for i,e in all:
      if not e.part and verb.eqIdent(e.name):
        if e.actor==actor and e.lens==lens:found=i else:elsewhere=i
    if found<0:
      if elsewhere>=0:
        complain(verb,"`" & all[elsewhere].name & "` is said like this: " & all[elsewhere].usage & "\n        Source: " & all[elsewhere].home)
      elif not actor and not lens and args.len>0 and args[0].kind==nnkIdent and
          all.nearest(head.strVal,proc(e:Entry):bool=e.sort==2).len==0:
        complain(head,"Nobody called `" & head.strVal & "` is in this scene. It has " & list(cast0) & ".")
      else:
        unknown(verb,verb.strVal,args,actor,lens)
        for a in args:checkPlace(if a.kind==nnkExprEqExpr:a[1] else:a)
      continue
    let e=all[found]
    let call=newCall(ident(e.name),stage)
    call.copyLineInfo(line)
    if actor:call.add head
    elif lens:call.add newCall(ident"Operator")
    var given=0
    proc checkValue(a:NimNode,s:Slot) =
      ## A bare name where only a few names will do.
      let known=choices(s.kind)
      if s.kind!="Spot" and known.len>0 and a.kind==nnkIdent and a.strVal notin known and a.strVal!=s.name:
        var near=""
        for k in known:
          if apart(a.strVal.toLowerAscii,k.toLowerAscii)<=3 or stem(a.strVal) in stems(k):near=k
        complain(a,"There is no " & s.kind.toLowerAscii & " `" & a.strVal & "`. " &
          (if near.len>0:"You may mean `" & near & "`. " else:"") & "There are " & list(known) & ".")
      elif s.kind=="Spot" and a.kind==nnkIdent and a.strVal in cast0:
        complain(a,"Where on " & a.strVal & "? " & known.join(", ").replace("somebody",a.strVal) & ".")
    for a in args:
      if a.kind==nnkExprEqExpr:
        var known=false
        for s in e.slots:
          if a[0].eqIdent(s.name):
            known=true
            checkValue(a[1],s)
        if not known:
          var near=""
          for s in e.slots:
            if apart(a[0].strVal.toLowerAscii,s.name.toLowerAscii)<=2:near=s.name
          var choices:seq[string]
          for s in e.slots:choices.add "`" & s.sample & "`"
          complain(a,"`" & e.name & "` has no `" & a[0].strVal & "`. " &
            (if near.len>0:"You may mean `" & near & "`. " else:"") &
            (if choices.len>0:"It takes " & list(choices) & "." else:"It takes nothing.") & "\n        Source: " & e.home)
        checkPlace(a[1])
      else:
        if given<e.slots.len:checkValue(a,e.slots[given])
        inc given
        checkPlace(a)
      call.add a
    for i,s in e.slots:
      if s.default.len==0 and i>=given:
        var named=false
        for a in args:
          if a.kind==nnkExprEqExpr and a[0].eqIdent(s.name):named=true
        if not named:complain(line,"`" & e.name & "` needs `" & s.name & "`: " & e.usage & "\n        Source: " & e.home)
    steps.add newCall(ident"begin",stage,newLit(line.repr.strip),newLit(e.name))
    steps.add call
  if said==0:
    first=name
    wrong.add "An empty scene. The words are:" & vocabulary(all)
  if wrong.len>0:
    error((if wrong.len==1:"" else: $wrong.len & " things to fix.\n") & wrong.join("\n"),first)
  let who=newStmtList()
  for c in cast0:who.add newLetStmt(ident(c),newCall(ident"player",stage,newLit(c)))
  let label=newLit(name.strVal)
  let stageKind=ident"Fight"
  let run=newStmtList(newCall(ident"open",stage,label),who,steps,newCall(ident"close",stage))
  result=quote do:
    proc `name`*(`stage`:`stageKind`)=`run`
