## Plan a scene as timed beats and get an editor's notes before anything is shot.
##
## A beat says what the audience sees, how it follows from the beat before, how
## the lead's fortune and the audience's tension change, how long it lasts and
## what the light is doing. `notes` checks that plan. Every threshold lives in
## `NoteRules`. They are starting points for a first cut, and a beat can `allow`
## a note that the scene breaks on purpose. All functions run at compile time.
import std/[algorithm, math, strutils]

type
  Link* = enum
    ## How a beat follows from the one before it.
    opening, but, so, meanwhile, andThen
  ShotSize* = enum
    extremeWide, wide, medium, close, insert
  Light* = object
    source*: string  ## What makes the light in the story: a window, a lamp, a phone.
    side*: float     ## Degrees of the key away from the lens. 0 is frontal, 180 is behind.
    height*: float   ## Degrees of the key above the subject.
    ratio*: float    ## Key over fill, in stops.
    warmth*: float   ## -1 is cold, 1 is warm.
    level*: float    ## 0 is a dark frame, 1 is a bright one.
  Line* = object
    who*, text*: string
  Beat* = object
    name*, see*, place*, read*: string
    link*: Link
    seconds*, action*, hold*: float
    mood*, tension*: float
    size*: ShotSize
    cut*, turn*: bool
    light*: Light
    lines*: seq[Line]
    plants*, pays*, allows*: seq[string]
  Story* = object
    title*, want*, obstacle*, question*: string
    beats*: seq[Beat]
  Shot* = object
    start*, seconds*: float
    size*: ShotSize
    first*, last*: int
  Severity* = enum suggestion, warning, problem
  Note* = object
    code*, beat*, message*, fix*: string
    severity*: Severity
  NoteRules* = object
    wordsPerSecond*: float     ## Conversational delivery.
    linePause*: float          ## Air after each line.
    charsPerSecond*: float     ## Reading speed for text in the picture.
    readSettle*: float         ## Time for the eye to find that text.
    orientSeconds*: float      ## First shot in a new place.
    turnHold*: float           ## Stillness after the turn.
    endHold*: float            ## Stillness on the last beat.
    minShots*: int             ## Rhythm needs at least this many shots to judge.
    rhythmVariation*: float    ## Standard deviation of shot length over its mean.
    tensionRange*: float
    moodChange*: float
    hookBy*, peakAfter*: float ## Fractions of the running time.
    lightChange*: float
    frontalSide*: float
    tenseAt*, tenseRatio*: float
    innerWords*, statedFeelings*: seq[string]

const defaultRules* = NoteRules(
  wordsPerSecond: 2.5, linePause: 0.35, charsPerSecond: 15, readSettle: 0.5,
  orientSeconds: 1.5, turnHold: 0.8, endHold: 1.0, minShots: 5,
  rhythmVariation: 0.22, tensionRange: 0.35, moodChange: 0.35,
  hookBy: 0.3, peakAfter: 0.45, lightChange: 0.15, frontalSide: 25,
  tenseAt: 0.6, tenseRatio: 1.5,
  innerWords: @["feels", "realizes", "realises", "remembers", "thinks", "knows",
    "wonders", "understands", "decides", "hopes", "regrets", "believes",
    "somehow", "symbolizes", "represents", "as if to say"],
  statedFeelings: @["i feel", "i'm so ", "i am so ", "i'm angry", "i'm sad",
    "i'm scared", "i'm lonely", "i'm happy", "makes me feel", "as you know",
    "i just want to be", "i've always been"])

func light*(source: string; side = 60.0, height = 30.0, ratio = 2.0,
            warmth = 0.0, level = 0.5): Light =
  if source.strip.len == 0: raise newException(ValueError, "Name what makes the light")
  if side notin 0.0..180.0 or height notin -90.0..90.0 or ratio < 0 or
      warmth notin -1.0..1.0 or level notin 0.0..1.0:
    raise newException(ValueError, "Light values out of range for " & source)
  Light(source: source, side: side, height: height, ratio: ratio, warmth: warmth, level: level)

func says*(who, text: string): Line = Line(who: who, text: text)

func beat*(name: string; seconds: float; see: string; link = so; mood = 0.0,
           tension = 0.0; size = medium; cut = true; turn = false; place = "";
           action = 0.0, hold = 0.0; read = ""; light = Light();
           lines: seq[Line] = @[]; plants: seq[string] = @[]; pays: seq[string] = @[];
           allows: seq[string] = @[]): Beat =
  ## `action` is how long the visible business takes at a natural speed. `hold`
  ## is stillness after it. Leave `light` or `place` out to carry on from the
  ## last beat. `cut = false` continues the same shot.
  if name.strip.len == 0 or see.strip.len == 0:
    raise newException(ValueError, "A beat needs a name and something to see")
  if not (seconds > 0) or action < 0 or hold < 0:
    raise newException(ValueError, "Invalid timing in beat " & name)
  if mood notin -1.0..1.0 or tension notin 0.0..1.0:
    raise newException(ValueError, "Mood is -1..1 and tension is 0..1 in beat " & name)
  Beat(name: name, seconds: seconds, see: see, link: link, mood: mood,
       tension: tension, size: size, cut: cut, turn: turn, place: place,
       action: action, hold: hold, read: read, light: light, lines: lines,
       plants: plants, pays: pays, allows: allows)

func story*(title: string; want = "", obstacle = "", question = "";
            beats: openArray[Beat]): Story =
  if beats.len == 0: raise newException(ValueError, "A story needs beats")
  result = Story(title: title, want: want, obstacle: obstacle, question: question)
  for i, b in beats:
    for other in result.beats:
      if other.name == b.name: raise newException(ValueError, "Duplicate beat " & b.name)
    var x = b
    if i == 0:
      x.cut = true
      x.link = opening
    else:
      if x.light.source.len == 0: x.light = result.beats[^1].light
      if x.place.len == 0: x.place = result.beats[^1].place
    result.beats.add x

func duration*(s: Story): float =
  result = 0.0 # The compile-time evaluator needs an explicit float here.
  for b in s.beats: result += b.seconds

func find*(s: Story; name: string): int =
  for i, b in s.beats:
    if b.name == name: return i
  raise newException(ValueError, "No beat called " & name)

func start*(s: Story; name: string): float =
  result = 0.0
  for i in 0 ..< s.find(name): result += s.beats[i].seconds

func stop*(s: Story; name: string): float = s.start(name) + s.beats[s.find(name)].seconds

func beatAt*(s: Story; seconds: float): int =
  var t = 0.0
  for i, b in s.beats:
    t += b.seconds
    if seconds < t: return i
  s.beats.high

func shots*(s: Story): seq[Shot] =
  var t = 0.0
  for i, b in s.beats:
    if b.cut or result.len == 0:
      result.add Shot(start: t, size: b.size, first: i)
    result[^1].seconds += b.seconds
    result[^1].last = i
    t += b.seconds

func speechSeconds*(b: Beat; rules = defaultRules): float =
  result = 0.0
  for l in b.lines:
    result += l.text.splitWhitespace.len.float / rules.wordsPerSecond + rules.linePause

func readSeconds*(b: Beat; rules = defaultRules): float =
  if b.read.len > 0: rules.readSettle + b.read.len.float / rules.charsPerSecond else: 0.0

func needs*(b: Beat; rules = defaultRules): float =
  ## Speech can cover action. Reading and stillness cannot overlap either.
  max(b.action, b.speechSeconds(rules)) + b.readSeconds(rules) + b.hold

func tenths*(x: float): string =
  let n = int(round(x * 10))
  (if n < 0: "-" else: "") & $(abs(n) div 10) & "." & $(abs(n) mod 10)

func hasWord(text, word: string): bool =
  let t = text.toLowerAscii
  var i = t.find(word)
  while i >= 0:
    let after = i + word.len
    if (i == 0 or not t[i-1].isAlphaAscii) and
        (after >= t.len or not t[after].isAlphaAscii or word[^1] == ' '): return true
    i = t.find(word, i + 1)

func notes*(s: Story; rules = defaultRules): seq[Note] =
  ## Most serious first, then in story order.
  var found: seq[tuple[at: int, note: Note]]
  template say(at: int, level: Severity, id, what, how: string) =
    let here = clamp(at, 0, s.beats.high)
    if id notin s.beats[here].allows:
      found.add (here, Note(code: id, beat: (if at < 0: "" else: s.beats[here].name),
                            message: what, fix: how, severity: level))
  let total = s.duration

  # What the scene is about
  if s.want.len == 0:
    say -1, problem, "NO_WANT", "Nobody wants anything yet.",
      "Name one thing the lead is trying to get in this scene. It must be possible to see them fail."
  if s.obstacle.len == 0:
    say -1, problem, "NO_OBSTACLE", "Nothing stands in the way.",
      "Name the person, object or habit that makes the want hard."
  var turns: seq[int]
  for i, b in s.beats:
    if b.turn: turns.add i
  if turns.len == 0:
    say -1, problem, "NO_TURN", "No beat is marked as the turn.",
      "Mark the beat where the lead chooses, learns or loses something and cannot go back."
  for i in turns:
    let before = if i > 0: s.beats[i-1].mood else: s.beats[i].mood
    var swing = abs(s.beats[i].mood - before)
    if i < s.beats.high: swing = max(swing, abs(s.beats[i+1].mood - before))
    if swing < rules.moodChange:
      say i, warning, "SMALL_TURN", "Fortune barely moves at the turn.",
        "Make the outcome cost or give more, or move the turn to the beat that really changes things."
    if s.beats[i].hold < rules.turnHold:
      say i, warning, "NO_HOLD", "The turn has " & s.beats[i].hold.tenths & " s of stillness.",
        "Hold for about " & rules.turnHold.tenths & " s after the action so the audience can catch up."
    if s.beats[i].size < medium:
      say i, suggestion, "TURN_FAR", "The turn plays in a wide shot.",
        "Move closer, or cut to the object that changes. Keep the wide if distance is the point."

  # Cause, change and what can be photographed
  for i, b in s.beats:
    if i > 1 and b.link == andThen and s.beats[i-1].link == andThen:
      say i, warning, "AND_THEN", "Two beats in a row just happen next.",
        "Join them with 'but' or 'so'. If neither fits, cut the beat."
    if i > 0:
      let p = s.beats[i-1]
      if abs(b.mood - p.mood) < 0.05 and abs(b.tension - p.tension) < 0.05 and
          b.plants.len == 0 and b.pays.len == 0 and b.lines.len == 0:
        say i, warning, "NO_CHANGE", "Nothing changes from '" & p.name & "'.",
          "Change the stakes, reveal something, or fold this into its neighbour."
    for w in rules.innerWords:
      if b.see.hasWord(w):
        say i, warning, "UNFILMABLE", "A camera cannot see '" & w & "'.",
          "Write the action that shows it: a hand stops, a chair stays empty, a light goes off."
        break
    for l in b.lines:
      for phrase in rules.statedFeelings:
        if l.text.hasWord(phrase):
          say i, warning, "ON_THE_NOSE", l.who & " explains the feeling aloud.",
            "Let them talk about something practical while the action gives them away."
          break

  # Setups and payoffs
  for i, b in s.beats:
    for x in b.pays:
      var planted = -1
      for j in 0 ..< i:
        if x in s.beats[j].plants: planted = j
      if planted < 0:
        say i, problem, "NOT_PLANTED", "'" & x & "' pays off without a setup.",
          "Show it earlier while the audience is watching something else."
      elif planted == i - 1:
        say i, suggestion, "QUICK_PAYOFF", "'" & x & "' pays off straight after its setup.",
          "Put a beat between them so the audience can forget it."
    for x in b.plants:
      var paid = false
      for j in i+1 .. s.beats.high:
        if x in s.beats[j].pays: paid = true
      if not paid:
        say i, warning, "NO_PAYOFF", "'" & x & "' is set up and never used.",
          "Pay it off or take it out."

  # Time to act, speak, read and look
  for i, b in s.beats:
    let want = b.needs(rules)
    if want > b.seconds + 0.05:
      say i, problem, "RUSHED", "Needs about " & want.tenths & " s and has " & b.seconds.tenths & " s.",
        "Lengthen the beat, trim the action or cut words."
    elif want > 0 and b.seconds > want * 2.2 + 1.0:
      say i, suggestion, "SLACK", "Uses about " & want.tenths & " s of " & b.seconds.tenths & " s.",
        "Shorten it, or add a hold if the stillness is deliberate."
  let cuts = s.shots
  for k, shot in cuts:
    let place = s.beats[shot.first].place
    let fresh = k == 0 or place != s.beats[cuts[k-1].last].place
    if fresh and shot.seconds < rules.orientSeconds:
      say shot.first, warning, "NO_BEARINGS", "A new place gets " & shot.seconds.tenths & " s.",
        "Give the first look about " & rules.orientSeconds.tenths & " s, or open on one clear object."
  if s.beats[^1].hold < rules.endHold:
    say s.beats.high, warning, "CLIPPED_END", "The last image holds for " & s.beats[^1].hold.tenths & " s.",
      "Leave about " & rules.endHold.tenths & " s after the last action."

  # Shape of the whole scene
  if cuts.len >= rules.minShots:
    var mean, spread = 0.0
    for c in cuts: mean += c.seconds / cuts.len.float
    for c in cuts: spread += (c.seconds - mean) ^ 2 / cuts.len.float
    if sqrt(spread) / mean < rules.rhythmVariation:
      say -1, warning, "METRONOME", "Shots all last about " & mean.tenths & " s.",
        "Let shots shorten as pressure rises, then make the turn noticeably longer."
    var same = true
    for c in cuts: same = same and c.size == cuts[0].size
    if same:
      say -1, suggestion, "ONE_SIZE", "Every shot is the same size.",
        "Save the closest shot for the beat that matters most."
  var low = 1.0
  var high = 0.0
  var peak = 0
  for i, b in s.beats:
    low = min(low, b.tension)
    if b.tension > high:
      high = b.tension
      peak = i
  if high - low < rules.tensionRange:
    say -1, warning, "FLAT", "Tension stays within " & (high - low).tenths & " of itself.",
      "Give the audience a calmer beat before the hardest one."
  elif s.start(s.beats[peak].name) + s.beats[peak].seconds < total * rules.peakAfter:
    say peak, warning, "EARLY_PEAK", "Tension peaks before the middle.",
      "Move the hardest beat later, or raise the cost again after it."
  var hooked = false
  var t = 0.0
  for i, b in s.beats:
    if i > 0 and t <= total * rules.hookBy and
        (b.link == but or abs(b.tension - s.beats[0].tension) >= 0.15): hooked = true
    t += b.seconds
  if s.beats.len > 2 and not hooked:
    say 0, warning, "LATE_HOOK", "Nothing goes wrong in the first " & (total * rules.hookBy).tenths & " s.",
      "Bring the first 'but' forward."

  # Light that belongs to the story
  var moods = 0.0
  var lights = 0.0
  for i, b in s.beats:
    if b.light.source.len == 0:
      say i, warning, "NO_SOURCE", "The light has no source in the story.",
        "Name the window, lamp, screen or fire that makes it."
      continue
    if b.tension >= rules.tenseAt and b.light.side < rules.frontalSide:
      say i, warning, "FRONTAL", "A tense beat is lit from beside the lens.",
        "Move the key toward 60 to 130 degrees so the subject has a shadow side."
    if b.tension >= rules.tenseAt and b.light.ratio < rules.tenseRatio:
      say i, suggestion, "SOFT_CONTRAST", "A tense beat has only " & b.light.ratio.tenths & " stops between key and fill.",
        "Take fill away before adding more key."
    if i > 0:
      let p = s.beats[i-1]
      moods = max(moods, abs(b.mood - s.beats[0].mood))
      let a = s.beats[0].light
      lights = max(lights, max([abs(b.light.level - a.level), abs(b.light.warmth - a.warmth) / 2,
                                abs(b.light.side - a.side) / 180, abs(b.light.ratio - a.ratio) / 4]))
      if b.place == p.place and not b.cut and b.light.source != p.light.source:
        say i, suggestion, "SWITCHED_SOURCE", "The light changes from " & p.light.source & " to " &
          b.light.source & " within one shot.", "Show what turns it on or blocks it."
  if moods >= rules.moodChange and lights < rules.lightChange:
    say -1, warning, "STATIC_LIGHT", "Fortune changes and the light does not.",
      "Let a cloud pass, a lamp go out or the subject step into the beam near the turn."

  found.sort(func(a, b: tuple[at: int, note: Note]): int =
    result = cmp(b.note.severity, a.note.severity)
    if result == 0: result = cmp(a.at, b.at))
  for f in found: result.add f.note
