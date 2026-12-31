## The words of a scene come from its procs, and the compiler teaches them.
import std/[os,osproc,strutils]
import sculpt/words

type
  Player = ref object
    name:string
  Spot = object
    who:Player
    part:string
  Operator = object
  Mood = object
    light:float32
  Fight = ref object
    said:seq[string]
    cast0:array[2,Player]
proc open(f:Fight,title:string)=
  f.said.add "open " & title
  f.cast0=[Player(name:"ann"),Player(name:"bob")]
proc player(f:Fight,name:string):Player=(for p in f.cast0:(if p.name==name:return p))
proc begin(f:Fight,text,word:string)=f.said.add text
proc close(f:Fight)=f.said.add "close"

proc knee(who:Player):Spot {.word:"leg shin".} =
  ## The front of the knee.
  Spot(who:who,part:"knee")
proc strikes(f:Fight,who:Player,at:Spot,hard=1'f32) {.word:"hit punch jab".} =
  ## Drive a fist through a place on somebody.
  f.said.add who.name & ">" & at.who.name & "." & at.part & " " & $hard
proc holds(f:Fight,seconds=1'f32) {.word:"pause wait".} =
  ## Nobody does anything.
  f.said.add "hold " & $seconds
proc circles(f:Fight,camera:Operator,whom:Player,near=9'f32) {.word:"orbit around".} =
  ## Walk round somebody.
  f.said.add "round " & whom.name

values:
  const
    dread = Mood(light:0.6)
    triumph = Mood(light:1.4)
proc mood(f:Fight,feeling:Mood) {.word:"tone".} =
  ## How it should feel.
  f.said.add "mood " & $feeling.light

when defined(bad):
  scene wrong, ann, bob:
    ann punches bob.leg, hard = 2
    ann strikes bob.knee, power = 2
    ann strikez bob.knee
    ann juggles bob, count = 3
    mia waves
    camera orbiting bob
    ann holds
    mood triumphant
    ann strikes bob
elif defined(empty):
  scene nothing, ann, bob:
    discard
elif defined(twin):
  proc punches(f:Fight,who:Player) {.word:"thump".} =
    ## The same thing again.
    discard
elif defined(again):
  proc strikes(f:Fight,who:Player,twice:bool) {.word:"thump".} =
    ## The same name again.
    discard
elif defined(mute):
  proc waves(f:Fight,who:Player) {.word:"greet".} = discard
else:
  scene good, ann, bob:
    camera circles bob
    ann strikes bob.knee, hard = 2
    holds 0.5
    mood dread
    camera circles whom = ann
  let f=Fight()
  f.good
  doAssert f.said== @["open good","camera circles bob","round bob","ann strikes bob.knee, hard = 2","ann>bob.knee 2.0","holds 0.5","hold 0.5","mood dread","mood 0.6","camera circles whom = ann","round ann","close"],$f.said

  let root=currentSourcePath.parentDir.parentDir.parentDir
  proc told(flag:string):string =
    let (text,code)=execCmdEx("nim check --hints:off --warnings:off --path:" & quoteShell(root/"src") & " -d:" & flag & " " & quoteShell(currentSourcePath))
    doAssert code!=0,flag & " compiled"
    text
  proc expects(text:string,parts:varargs[string]) =
    for p in parts:doAssert p in text,"Expected `" & p & "` in\n" & text
  # Every mistake at once, each with the way out of it.
  told("bad").expects("10 things to fix","No word `punches`. Say `strikes`","Source: tests/sculpt/scene_words.nim:","No place `leg` on anybody. You may want `knee`",
    "`strikes` has no `power`. It takes `somebody.knee` and `hard = 1.0`","No word `strikez`. Say `strikes`",
    "Read how the others are built, from tests/sculpt/scene_words.nim:","proc juggles*(f: Fight, who: Player, whom: Player, count = 3)","Nobody called `mia`","No word `orbiting`. Say `circles`",
    "`holds` is said like this: holds seconds = 1.0",
    "There is no mood `triumphant`. You may mean `triumph`. There are dread and triumph.","Where on bob? bob.knee.")
  told("empty").expects("The words are","somebody strikes somebody.knee, hard = 1.0","camera circles somebody, near = 9.0","somebody.knee","mood dread|triumph")
  # The language does not collect two words for one idea.
  told("twin").expects("`punches` is another name for `strikes`")
  told("again").expects("`strikes` is already a word")
  told("mute").expects("Say what `waves` does")
  echo "scene words: grammar, teaching errors and one word per idea"
