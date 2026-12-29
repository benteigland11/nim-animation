import std/macros
import clip_frame_index_lib, reel_declarations_lib
export clip_frame_index_lib

type
  Profile* = tuple[samples, slices:int]
  Mark* = tuple[id:string, at:SourceFrame, span:string]
  Contact* = tuple[a,b:string, first,past:SourceFrame, tolerance:float64, span:string]
  Entry* = object
    clip*: ClipSpec
    span*: string
    settings*: Profile
    marks*: seq[Mark]
    contacts*: seq[Contact]
  Schedule* = object
    index*: ClipIndex
    fps*: int
    entries*: seq[Entry]

func profile*(samples,slices:int):Profile = (samples,slices)
func schedule*(fps:int, entries:openArray[Entry]):Schedule =
  if fps notin 1..240: raise newException(ValueError,"Invalid rate")
  var specs:seq[ClipSpec]
  for e in entries:
    let c = e.clip
    if e.settings.samples notin 1..1024 or e.settings.slices notin 1..64:
      raise newException(ValueError,"Invalid profile " & e.span)
    for mark in e.marks:
      if int(mark.at)<int(c.first) or int(mark.at)-int(c.first)>int(c.count):
        raise newException(ValueError,"Mark outside source range " & mark.span)
    for rule in e.contacts:
      if int(rule.first)>=int(rule.past) or rule.a.len==0 or rule.b.len==0 or
          rule.a==rule.b or not (rule.tolerance >= 0 and rule.tolerance < Inf):
        raise newException(ValueError,"Invalid contact " & rule.span)
    specs.add c
  Schedule(index:buildIndex(specs),fps:fps,entries: @entries)

proc markValue(c:ClipNode, key:NimNode):NimNode =
  for row in c.marks:
    if row[1].eqIdent(key): return row[2]
  error("Missing mark",key)

macro reel*(signature:typedesc, fps:untyped, body:untyped):untyped =
  ## The plan is evaluated by NimVM. Only the callback table is bound at run time.
  let clips = readClips(body)
  var rows = newNimNode(nnkBracket)
  for c in clips:
    let id = newLit(c.key.strVal)
    let source = newLit(c.callback.repr)
    let span = newLit(c.key.lineInfo)
    let cfg = c.settings
    var item = newCall(bindSym"spec",id,source,c.count)
    if c.origin != nil: item.add c.origin,c.available
    var marks = newNimNode(nnkBracket)
    for m in c.marks:
      marks.add newTree(nnkTupleConstr,newLit(m[1].strVal),m[2],newLit(m.lineInfo))
    var contacts = newNimNode(nnkBracket)
    for r in c.contacts:
      contacts.add newTree(nnkTupleConstr,r[1],r[2],markValue(c,r[3]),markValue(c,r[4]),
        newCall(bindSym"float64",r[5]),newLit(r.lineInfo))
    rows.add quote do:
      Entry(clip:`item`,span:`span`,settings:`cfg`,marks: @`marks`,contacts: @`contacts`)
  let bindings = typedCallbacks(clips,signature)
  result = quote do:
    block:
      const plan = schedule(`fps`,`rows`)
      (plan:plan,callbacks:`bindings`)
