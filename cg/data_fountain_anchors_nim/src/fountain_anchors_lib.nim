import std/strutils
type
  Scene* = object
    act*, heading*: string
    first*, last*: int
    notes*: seq[tuple[line:int,text:string]]
  Script* = object
    lines*: seq[string]
    scenes*: seq[Scene]
  Anchor* = object
    id*, act*, heading*, excerpt*: string
  Binding* = tuple[scene,line:int]

func indexScript*(text:string):Script =
  ## Unnumbered INT./EXT. headings, # sections and single-line bracket notes.
  result.lines = text.splitLines()
  var act = ""
  var active = false
  for i,line in result.lines:
    let heading = line.startsWith("INT. ") or line.startsWith("EXT. ")
    if heading or line.startsWith("# "):
      if active: result.scenes[^1].last = i
      active = heading
      if heading:
        result.scenes.add Scene(act:act,heading:line,first:i+1,last:result.lines.len)
      else: act = line[2..^1]
    elif line.startsWith("[["):
      if not active or not line.endsWith("]]"):
        raise newException(ValueError,"Invalid note at line " & $(i+1))
      result.scenes[^1].notes.add (i+1,line)

func resolve*(s:Script,a:Anchor):Binding =
  if a.id.len==0 or a.excerpt.len==0: raise newException(ValueError,"Empty anchor")
  for i,sc in s.scenes:
    if sc.act!=a.act or sc.heading!=a.heading: continue
    for k in sc.first..sc.last:
      if a.excerpt in s.lines[k-1]:
        if result.line!=0:
          raise newException(ValueError,"Ambiguous " & a.id & " lines " & $result.line & " and " & $k)
        result = (i+1,k)
  if result.line==0: raise newException(ValueError,"Missing or edited passage " & a.id)
