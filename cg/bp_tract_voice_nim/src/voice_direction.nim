## Source-level direction shared by pronunciation compilers.
import std/macros
type
  Pronunciation* = tuple[word,phones,span:string]
  LineDirection* = object
    id*,text*,focus*,span*,focusSpan*:string
    occurrence*:int
    overrides*:seq[Pronunciation]

macro dialogue*(speaker,body:untyped):untyped =
  ## Resolve the application-supplied compileLine overload in the caller.
  var name,words,target,style,occ:NimNode
  var span,focusSpan:NimNode
  var overrides=newNimNode(nnkBracket)
  for row in body:
    if row.kind notin {nnkCall,nnkCommand} or row.len<2:
      error("expected a line, pronunciation, focus or delivery",row)
    if row[0].eqIdent("line"):
      if row.len!=3 or row[1].kind!=nnkIdent or name!=nil:
        error("expected one named line",row)
      name=row[1]
      words=row[2]
      span=newLit(row.lineInfo)
    elif row[0].eqIdent("pronounce"):
      if row.len!=3: error("expected word and phonemes",row)
      let word=row[1]
      let phones=row[2]
      let source=newLit(row.lineInfo)
      overrides.add quote do: (word:`word`,phones:`phones`,span:`source`)
    elif row[0].eqIdent("focus"):
      if name==nil or row.len notin 3..4 or not name.eqIdent(row[1]) or target!=nil:
        error("expected one focus on the named line",row)
      target=row[2]
      occ=if row.len==4:row[3] else:newLit(0)
      focusSpan=newLit(row.lineInfo)
    elif row[0].eqIdent("delivery"):
      if row.len!=2 or style!=nil: error("expected one delivery",row)
      style=row[1]
    else: error("unknown dialogue instruction",row)
  if name==nil or style==nil: error("line and delivery required",body)
  if target==nil:
    target=newLit("")
    occ=newLit(0)
    focusSpan=span
  let id=newLit(name.strVal)
  let compiler=ident("compileLine")
  result=quote do:
    block:
      const lowered=`compiler`(`speaker`,`style`,LineDirection(id:`id`,text:`words`,
        span:`span`,focusSpan:`focusSpan`,focus:`target`,occurrence:`occ`,overrides: @`overrides`))
      lowered
