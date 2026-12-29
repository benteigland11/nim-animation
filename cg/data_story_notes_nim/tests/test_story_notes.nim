import std/[unittest, sequtils, strutils]
import ../src/story_notes_lib

const
  morning = light("window", side = 80, ratio = 2.5, warmth = 0.2, level = 0.6)
  lamp = light("lamp", side = 110, ratio = 4, warmth = 0.8, level = 0.3)

func sound(turnHold = 1.0): Story =
  story("The key", want = "open the box", obstacle = "the wrong key",
    question = "What is inside?", beats = [
      beat("room", 2.4, "A box waits on a table.", tension = 0.1, size = wide,
           place = "study", light = morning, plants = @["hairpin"]),
      beat("try", 1.4, "A key turns halfway and stops.", but, mood = -0.2,
           tension = 0.4, size = insert, action = 1.0),
      beat("again", 0.8, "The key bends.", so, mood = -0.5, tension = 0.7, size = insert),
      beat("pin", 3.6, "A hairpin slides into the lock.", so, mood = 0.3, tension = 0.9,
           size = close, turn = true, action = 1.8, hold = turnHold,
           light = lamp, pays = @["hairpin"]),
      beat("open", 3.0, "The lid lifts. The box is empty.", but, mood = -0.6,
           tension = 0.3, action = 1.2, hold = 1.4)])

func codes(s: Story): seq[string] = s.notes.mapIt(it.code)

suite "planning":
  test "a sound plan needs no notes and compiles":
    const plan = sound()
    const found = plan.notes
    check found.len == 0
    const at = plan.start("pin")
    check abs(at - 4.6) < 1e-9 and abs(plan.duration - 11.2) < 1e-9
  test "light and place carry forward":
    let s = sound()
    check s.beats[2].light.source == "window" and s.beats[4].place == "study"
  test "beats in one shot share its length":
    let s = story("x", beats = [beat("a", 1, "One."), beat("b", 2, "Two.", cut = false), beat("c", 1, "Three.")])
    check s.shots.len == 2 and s.shots[0].seconds == 3 and s.shots[1].first == 2
    check s.beatAt(2.9) == 1 and s.beatAt(99) == 2
  test "bad input is refused":
    expect ValueError: discard beat("", 1, "x")
    expect ValueError: discard beat("a", 0, "x")
    expect ValueError: discard beat("a", 1, "x", tension = 2)
    expect ValueError: discard light("")
    expect ValueError: discard story("x", beats = [beat("a", 1, "x"), beat("a", 1, "y")])
    expect ValueError: discard sound().start("missing")

suite "notes":
  test "each fault earns its own note":
    var s = sound(turnHold = 0.1)
    check "NO_HOLD" in s.codes
    s = sound(); s.want = ""; check s.codes == @["NO_WANT"]
    s = sound(); s.beats[3].turn = false; check "NO_TURN" in s.codes
    s = sound(); s.beats[0].plants = @[]; check "NOT_PLANTED" in s.codes
    s = sound(); s.beats[3].pays = @[]; check "NO_PAYOFF" in s.codes
    s = sound(); s.beats[2].see = "She realizes it is hopeless."; check "UNFILMABLE" in s.codes
    s = sound(); s.beats[3].lines = @[says("Ann", "I feel so lost")]; check "ON_THE_NOSE" in s.codes
    s = sound(); s.beats[1].action = 4; check "RUSHED" in s.codes
    s = sound(); s.beats[4].hold = 0; check "CLIPPED_END" in s.codes
    s = sound(); s.beats[3].light.side = 5; check "FRONTAL" in s.codes
    s = sound(); s.beats[2].link = andThen; s.beats[1].link = andThen; check "AND_THEN" in s.codes
  test "an even cutting rhythm is called out":
    var s = sound()
    for b in s.beats.mitems: b.seconds = 3.6
    check "METRONOME" in s.codes
  test "light that ignores the story is called out":
    var s = sound()
    s.beats[3].light = morning; s.beats[4].light = morning
    check "STATIC_LIGHT" in s.codes
  test "a word inside another word is not a match":
    var s = sound(); s.beats[2].see = "The knowsley sign swings."
    check "UNFILMABLE" notin s.codes
  test "a beat can break a rule on purpose":
    var s = sound(turnHold = 0.1)
    s.beats[3].allows = @["NO_HOLD"]
    check "NO_HOLD" notin s.codes
  test "limits belong to the caller":
    var rules = defaultRules; rules.turnHold = 2
    check sound().notes(rules).anyIt(it.code == "NO_HOLD")
  test "speech and reading take time":
    let b = beat("a", 2, "A sign.", read = "CLOSED UNTIL SPRING", lines = @[says("Ann", "one two three four five")])
    check abs(b.speechSeconds - 2.35) < 1e-9 and b.needs > 4
    check tenths(-0.25).startsWith("-0.")
