import std/json
import sculpt/[feature,actorplan,subtext]
from ../../examples/cafe/you_quit_scene import boothScript
from ../../examples/cafe/you_quit_story import youQuit

# Two independently typed sets. Juno returns under the same recording identity.
type
  Pair = enum Juno, Max
  CabMark = enum left, right, road
  CabView = enum wide, driver, passenger
  CabAction = enum smile
  Crew = enum pilot="Juno"
  BayMark = enum glass, panel
  BayView = enum console
  BayAction = enum flinch
const
  cab = filmSet(Pair,CabAction,road,[
    Juno:coverage(left,right,driver),Max:coverage(right,road,passenger)])
  bay = filmSet(Crew,BayAction,glass,[pilot:coverage(panel,glass,console)])
  answer = scene("Answer",bay):
    interior "Flight deck", night
    roles:
      pilot as natural
    establish console
    pilot "Ready.", flinch
    atSecond 0.4:
      look pilot, panel
    finish 48

func firstTake(pause:int):seq[RecordedLine] =
  @[RecordedLine(role:"Juno",text:"Wait. Wait.",start:0,samples:72000+pause,
      windows: @[(0,1,0,12000),(1,2,48000+pause,60000+pause)])]
func finalTake():seq[RecordedLine] =
  @[RecordedLine(role:"Juno",text:"Ready.",start:0,samples:48000,
      windows: @[(0,1,12000,36000)])]

proc trip(pause:int):auto =
  screenplay("Going home",24):
    company:
      Juno as guarded
      Max as stern
    act "On the road":
      scene outward, "Wait", cab, firstTake(pause):
        interior "Cab", evening
        roles:
          Max as natural
          Juno as antsy
        establish wide
        Juno "Wait. Wait.", smile
        Juno.feels nervous
        onWord "wait", 2:
          close Max
          Max.looksAt Juno
      scene bridge, "The river":
        exterior "Bridge", evening
        action "The last car crosses."
        finish 12
    act "Above the clouds":
      scene home, answer, finalTake()

let a=trip(0)
let b=trip(24000)
let pickup=screenplay("Pickup",24):
  company:
    Juno as guarded
  act "Return":
    scene deck, "Back on board", bay, finalTake():
      interior "Flight deck", night
      featuring pilot
      establish console
      pilot "Ready."
doAssert pickup.scenes.deck.direction.styles[pilot]==RoleStyle.guarded
doAssert pickup.scenes.deck.page.players[0].name=="Juno"
doAssert a.plan.frameCount==96 and b.plan.frameCount==108
doAssert a.scenes.outward.tracks.angles == @[wide,passenger]
doAssert a.scenes.outward.tracks.states[Juno].len==1
doAssert a.scenes.outward.direction.styles[Juno]==RoleStyle.antsy
doAssert a.scenes.outward.direction.styles[Max]==RoleStyle.stern
doAssert a.scenes.home.direction.styles[pilot]==RoleStyle.guarded
doAssert answer.styles[pilot]==RoleStyle.natural
doAssert a.scenes.home.tracks.states[pilot].len==0
doAssert a.scenes.home.tracks==b.scenes.home.tracks
doAssert a.scenes.home.tracks.reactionsAt(pilot,0.45)[flinch]==1
doAssert a.scenes.home.tracks.looks[pilot]==sightTrack(glass,[(0.4'f32,panel)])
doAssert a.plan.positionAt(23).shot==1 and a.plan.positionAt(24).shot==2
doAssert b.plan.positionAt(24).shot==1
doAssert a.plan.positionAt(35).id=="outward" and a.plan.positionAt(36).id=="bridge"
doAssert a.plan.filmFrameAt("home",0)==48 and b.plan.filmFrameAt("home",0)==60
doAssert a.plan.positionAt(48).act=="Above the clouds"
doAssert b.plan.positionAt(60).filmTick==120000 and b.plan.positionAt(60).localTick==0
doAssert a.plan.positionAt(95).local==47

let edit=a.plan.reviewCut([onlyShot("outward",2),excerpt("home",5,36)])
doAssert edit.frameCount==43 and edit.positionAt(0).local==24
doAssert edit.positionAt(12).local==5 and edit.positionAt(12).inShot==5
doAssert edit.positionAt(11).shot==2 and edit.positionAt(11).inShot==11
doAssert edit.reviewCut([whole("home")]).positionAt(0).local==5
for f in countdown(edit.frameCount-1,0):
  let pos=edit.positionAt(f)
  doAssert edit.filmFrameAt(pos.id,pos.local)==f
  doAssert pos.localTick==pos.local*2000 and pos.filmTick==f*2000

let manifest=edit.editList()
doAssert manifest["scenes"][0]["shots"][0]["number"].getInt==2
doAssert manifest["scenes"][1]["startSample"].getInt==24000
doAssert manifest["scenes"][1]["sourceSample"].getInt==10000
doAssert manifest["scenes"][1]["pastSample"].getInt==86000
let oddRate=filmPlan("Clock",29,a.plan.pages).editList()
doAssert oddRate["scenes"][1]["pastSample"]==oddRate["scenes"][2]["startSample"]

template rejected(body:untyped) =
  block:
    var failed=false
    try:discard body
    except ValueError:failed=true
    doAssert failed
rejected edit.positionAt(-1)
rejected edit.positionAt(43)
rejected edit.filmFrameAt("home",4)
rejected edit.filmFrameAt("bad",0)
rejected edit.reviewCut([excerpt("home",0,5)])
rejected a.plan.reviewCut([onlyShot("home",2)])
rejected a.plan.reviewCut([whole("home"),whole("home")])
rejected a.plan.reviewCut([])
rejected rehearse("home","Act",answer,finalTake(),[],24)
rejected rehearse("home","Act",answer,firstTake(0),[("Juno",RoleStyle.guarded)],24)
static:
  doAssert not compiles(block:
    let dup=screenplay("Duplicate",24):
      act "I":
        scene here, "Gate":
          exterior "Gate", dawn
          action "A door closes."
          finish 5
      act "II":
        scene here, "Again":
          exterior "Gate", night
          action "A door opens."
          finish 5)
echo "PASS acts, two typed sets, returning roles, retakes, scene and shot clocks, trims and random access"

block cafeRetake:
  # Guide recording in frames at 24 fps. Each phrase has its exclusive end.
  # Keep the gaps used for the verdict and the two breaks in the monologue.
  var voices:seq[RecordedLine]
  proc phrase(i:int,frames:openArray[int]) =
    let line=boothScript.lines[i]
    if voices.len==i:
      voices.add RecordedLine(role: $line.speaker,text:line.text,start:frames[0]*2000)
    for j in 1..<frames.len:
      let n=voices[i].windows.len
      voices[i].windows.add (n,n+1,frames[j-1]*2000-voices[i].start,frames[j]*2000-voices[i].start)
    voices[i].samples=frames[^1]*2000-voices[i].start
  phrase(0,[48,72,89,99,111,125])
  phrase(0,[151,163,169,173,182,186,199])
  phrase(1,[225,239])
  phrase(1,[261,266,279,293,299,307,323,340,351,370,380,389,403])
  phrase(2,[407,411,417,419,426,443,452,455,457,461,469,480,488,498])
  phrase(3,[509,512,517,525,529,543])
  phrase(3,[583,594,606,612,617,622,632,641,644,649,657])
  phrase(4,[669,673,686])
  phrase(5,[737,745,759])
  phrase(5,[787,795,802,813])
  phrase(6,[830,843])
  phrase(6,[872,886,891,896,906,923])
  phrase(6,[952,961,967,980])
  phrase(7,[989,997,1022])
  phrase(7,[1034,1040,1043,1047,1064])
  phrase(7,[1081,1093,1102,1115,1123])
  phrase(7,[1138,1142,1147,1156,1167,1175,1178,1180,1186,1191,1202,1215,1218,1223,1235,1241,1252])
  phrase(7,[1312,1315,1318,1323,1330,1335,1344,1351,1357,1362,1368,1371,1378,1387,1393,1402,1413])
  phrase(7,[1445,1461])
  phrase(8,[1509,1514,1519,1530,1545,1556,1568])
  phrase(9,[1634,1638,1643,1647,1652,1660])
  phrase(10,[1691,1702])
  phrase(10,[1725,1729,1733,1738,1749])
  phrase(11,[1800,1809,1812,1816])
  phrase(11,[1842,1847,1854,1865])
  phrase(11,[1886,1889,1903])

  let first=youQuit(voices)
  let tracks=first.scenes.booth.tracks
  doAssert tracks.lines==boothScript.lines
  doAssert first.plan.frameCount==1983 and tracks.cuts.len==14
  doAssert tracks.cuts[5]==689 and first.plan.positionAt(688).shot==5
  doAssert first.plan.positionAt(689).shot==6
  doAssert first.plan.positionAt(1445).shot==10
  doAssert tracks.pushAt(9,1335)==0 and tracks.pushAt(9,1431)==0.12'f32

  # The phrase starts at the same time. A slower last word holds on Corin.
  voices[4].windows[^1].release+=8000
  voices[4].samples+=8000
  let later=youQuit(voices)
  doAssert later.scenes.booth.tracks.cuts[5]==693
  doAssert later.scenes.booth.tracks.cuts[6..^1]==tracks.cuts[6..^1]
  doAssert later.plan.positionAt(689).shot==5
  voices[4].windows[^1].release+=16000
  voices[4].samples+=16000
  rejected youQuit(voices)
  echo "PASS You Quit, word-led reverse, silence, uninterrupted close-up and retake"
