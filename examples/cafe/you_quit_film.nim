## The director's reading. All twelve recordings share the original mix.
import sculpt/filmmaking
import ./you_quit_scene

const cafe* = filmSet(Seat, Action, coffee, [
  Corin: coverage(atCorin, atTovin, onCorin),
  Tovin: coverage(atTovin, atCorin, onTovin, turn=0.54, lag=0.084),
  Vale:  coverage(atVale, coffee, onVale, turn=0.51)])

const directorsReading* = scene("You Quit", cafe):
  interior "Café", morning
  roles:
    Corin as perceptive
    Tovin as guarded
    Vale as stern

  establish table
  play Tovin, clearThroat, 0.48..0.67, 0.77..1.04
  atSecond 0.72:
    look Tovin, door

  Tovin "So, how's the coffee today? Feels like they changed the roast.", tease
  meetEyes Tovin, Vale
  onWord "coffee":
    Tovin.looksAway()
  afterWord "today":
    Tovin.looksAt Corin
    close Corin

  Corin "Tovin. You only order a double espresso when you've already done something stupid.", tease
  Vale.looksAt Corin
  onWord "espresso":
    Tovin.plays caught, 2.8
  onWord "when":
    cutTo corinPair
  atSecond 14.10:
    look Tovin, door
  onWord "already":
    Vale.looksAt Tovin
  onWord "done":
    Tovin.looksAt Corin

  Tovin "I didn't do anything stupid! Can't a guy just want caffeine before nine?", press
  onWord "want":
    Tovin.looksAt Vale
  onWord "caffeine":
    cutTo valePair
    look Vale, badge

  Vale "You're not wearing your badge. And you've checked the door twice since you sat down.", tease
  Vale.looksAt Tovin
  Corin.looksAt Vale
  onWord "badge":
    look Corin, badge
    Tovin.looksAway()
    Tovin.plays caught, 2.2
  onWord "and":
    Tovin.looksAt Vale
    Corin.looksAt Tovin
  onWord "twice":
    cutTo corinPair

  Corin "You quit."
  eyesOn Corin
  silence 1.2
  afterLine 0.65:
    Tovin.looksAway()
    Tovin.plays hurt, 5.2
  play Tovin, clearThroat, 29.60..29.87, 30.02..30.43

  Tovin "This morning. Twenty minutes ago."
  Vale.looksAt Tovin
  Corin.plays caught
  onWord "twenty":
    Tovin.looksAt Corin

  close Vale
  Vale "Tovin, that was a senior post. Did something happen?"
  eyesOn Vale
  onWord "post":
    Tovin.looksAway()
    Vale.looksAt Corin
  onWord "did":
    Vale.looksAt Tovin
    Vale.plays caught, 2.1

  atFrame 969:
    cutTo pastVale
  Tovin "Nothing happened! That's the whole problem!", press
  Corin.listens()
  Vale.listens()
  Corin.looksAt Tovin
  Tovin.looksAt Vale
  onWord "problem":
    Tovin.looksAt Corin

  continues "I'm thirty-eight, Vale."
  Tovin.feels nervous, 0.6
  Tovin.looksAt Vale

  continues "I spent six years sitting at a desk I hated because it looked sensible on paper."
  onWord "years":
    Tovin.looksAway()
  onWord "hated":
    close Corin
    Corin.plays caught, 5.4
  hold 0.8
  onWord "sensible":
    Corin.looksAway()
  afterLine 1.0:
    Corin.looksAt Tovin

  close Tovin
  continues "I woke up today and realized I couldn't walk through that lobby one more time without"
  Tovin.looksAt Vale
  push 1332, 1404, 0.12
  onWord "without":
    Tovin.looksAway()
  silence 1.2
  continues "disappearing."
  play Tovin, hurt, onLine(-0.6)..afterLine(2.0)
  afterLine 0.4:
    Vale.looksAway()

  cutTo valePair
  Vale "Do you have a backup plan?"
  Vale.looksAt Tovin
  eyesOn Vale
  afterLine 0.35:
    Corin.looksAt Tovin
    Tovin.looksAway()

  laugh Tovin, 66.61, 0.28, 0.76
  laugh Tovin, 67.52, 0.32, 0.54
  Tovin "Not even a bad one.", smile
  Tovin.looksAt Vale

  cutTo corinPair
  Corin "Good. Took you long enough.", tease
  eyesOn Corin
  ramp Corin, smile, onLine(), onWord("took")
  ramp Tovin, smile, onWord("long"), afterLine(0.6), 0.54

  atFrame 1758:
    cutTo table
  laugh Vale, 73.51, 0.35, 0.63
  laugh Vale, 74.10, 0.15, 0.43
  Vale "Coffee's on me. Order something warm. You're unemployed.", tease
  eyesOn Vale
  onWord "order":
    Vale.looksAway()
  onWord "you're":
    eyesOn Tovin
    Tovin.looksAway()
  ramp Tovin, smile, onWord("unemployed"), afterLine(1.4), 0.46
  afterLine 1.0:
    eyesOn Corin

  finish 1983
