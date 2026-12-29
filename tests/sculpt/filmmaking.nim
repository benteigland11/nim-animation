import sculpt/[filmmaking,actorplan,laughter]
import ../../examples/cafe/[you_quit_film,you_quit_scene]

type
  Person = enum Juno, Max
  Mark = enum left, right, road
  Angle = enum both, driver, passenger
  Gesture = enum wince, grin
const cab = filmSet(Person, Gesture, road, [
  Juno: coverage(left, right, driver),
  Max: coverage(right, road, passenger)])

const ride = scene("Last ride", cab):
  exterior "Bridge", night
  roles:
    Max as stern
    Juno as guarded
  establish both
  Juno "Wait. Wait.", wince
  Max.listens()
  Max.feels nervous, 0.5
  onWord "wait", 2:
    close Max
    eyesOn Juno
    Max.plays grin, 0.5
  hold 0.8
  silence 0.5
  close Juno
  continues "I'm sorry."
  onWord "sorry":
    Juno.looksAway()
  atFrame 96:
    cutTo both
  Max "I know."
  atSecond 4.25:
    meetEyes Juno, Max
  afterLine 0.1:
    laugh Max, 0.2, 0.5

func take(pause=0):seq[RecordedLine] =
  @[RecordedLine(role:"Juno",text:"Wait. Wait. I'm sorry.",start:0,samples:192000,
      windows: @[(0,1,0,12000),(1,2,48000+pause,60000+pause),
                 (2,3,96000+pause,108000+pause),(3,4,108000+pause,144000+pause)]),
    RecordedLine(role:"Max",text:"I know.",start:192000,samples:72000,
      windows: @[(0,1,0,24000),(1,2,24000,48000)])]

let a=ride.script.perform(take())
let b=ride.script.perform(take(24000))
doAssert not ride.inside and ride.place=="Bridge" and ride.time==Daypart.night
doAssert ride.shotLines.len==4 and ride.shotLines[1]>ride.shotLines[0]
doAssert a.cuts == @[0,24,48,96,132] and b.cuts == @[0,36,60,96,132]
doAssert a.angles == @[both,passenger,driver,both]
doAssert a.looks[Juno]==sightTrack(right,[(2.25'f32,road),(4.25'f32,right)])
doAssert b.looks[Juno]==sightTrack(right,[(2.75'f32,road),(4.25'f32,right)])
doAssert b.looks[Max]==sightTrack(road,[(1.5'f32,left),(4.25'f32,left)])
doAssert a.reactionsAt(Juno,0.5)[wince]==1
doAssert a.reactionsAt(Max,1.2)[grin]==1 and b.reactionsAt(Max,1.2)[grin]==0
doAssert a.states[Max].len==1 and b.states[Max]!=a.states[Max]
doAssert a.notes[Max] == @[hearOut(1)]
doAssert a.laughs[Max]==chuckle([(5.1'f32,0.2'f32,0.5'f32)])
let original=actorProfile(23)
doAssert ride.direction(Max,original)==original.withTemperament(Temperament.stern)
doAssert ride.direction(Juno,original)==actorProfile(23,mobility=0.66,expressivity=0.82)
doAssert original==actorProfile(23)

template rejected(body:untyped) =
  block:
    var failed=false
    try:discard body
    except ValueError:failed=true
    doAssert failed

var rushed=take()
rushed[0].windows[1].release=84000
rejected ride.script.perform(rushed) # a quarter second of silence
rushed=take()
rushed[0].windows[1]=(1,2,64800,66000)
rejected ride.script.perform(rushed) # too short a shot, enough silence
rushed=take()
rushed[1].start=65000
rejected ride.script.perform(rushed) # a second voice intrudes
rejected filmSet(Person, Gesture, road, [
  Juno: coverage(left, right, driver), Max: coverage(left, road, passenger)])

static:
  doAssert not compiles(block:
    const invalid=scene("Typo",cab):
      exterior "Bridge", night
      roles:
        Juno as guarded
        Max as stern
      establish both
      Juno "Wait."
      onWord "gone":
        close Max)
  doAssert not compiles(block:
    const invalid=scene("Unknown mark",cab):
      exterior "Bridge", night
      roles:
        Juno as guarded
        Max as stern
      establish both
      Juno "Wait."
      Juno.looksAt road)

doAssert directorsReading.script.lines==boothScript.lines
doAssert directorsReading.script.angles==boothScript.angles
doAssert directorsReading.styles[Vale]==RoleStyle.stern
doAssert directorsReading.shotLines.len==12
echo "PASS script order, roles, word cuts, hold, silence, retakes, exact overrides and café continuity"
