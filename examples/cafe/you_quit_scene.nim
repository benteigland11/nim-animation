## YOU QUIT  •  Interior, morning café
## Tovin sits between Corin and Vale. His badge is missing.
## Shots start on frames. Directions follow speech or use absolute seconds.
## Read the two ranges in a play direction as rise and release.

import sculpt/screenplay

type
  Seat* = enum Corin = "corin", Tovin = "tovin", Vale = "vale"
  Mark* = enum atCorin, atTovin, atVale, coffee, door, badge
  Angle* = enum table, onCorin = "her", onVale = "him", onTovin = "guest",
                corinPair, valePair, pastVale
  Action* = enum tease, caught, press, hurt, smile, clearThroat

when defined(quitTell) and defined(holdLook):
  const glance = atCorin
else:
  const glance = door

const boothScript* = recordedScene(Seat, Mark, Angle, Action):
  actor Corin, atTovin
  actor Tovin, atCorin, turn=0.54, lag=0.084
  actor Vale, coffee, turn=0.51

  shot 0, table:
    play Tovin, clearThroat, 0.48..0.67, 0.77..1.04
    Tovin "So, how's the coffee today? Feels like they changed the roast."
    look Tovin, door, 0.72
    look Tovin, atVale, onLine(-0.16)
    look Vale, atTovin, onLine(-0.15)
    play Tovin, tease, 1.88..2.74, 4.48..5.88
    look Tovin, coffee, onWord("coffee") - 0.73
    look Tovin, atCorin, afterWord("today") + 0.51

  shot 138, onCorin:
    play Tovin, tease, 6.20..6.80, 8..9.75
    look Corin, atVale, 6.80
    look Corin, atTovin, afterLine(0.04)
    play Corin, tease, 8.40..9.50, 12.40..13.70
    Corin "Tovin. You only order a double espresso when you've already done something stupid."
    look Vale, atCorin, onLine(0.32)
    look Corin, coffee, onWord("order") - 0.04
    look Corin, atTovin, onWord("double") - 0.11
    play Tovin, caught, 12.40..13.60, 14.80..16.10

  shot 318, corinPair:
    # Vale catches the second glance at the door.
    play Corin, smile, 13.80..15, 16.80..18.20, 0.37
    look Tovin, glance, onWord("you've") - 0.06
    play Corin, tease, 14.30..15.70, 16.80..18.10
    play Vale, smile, 14.50..15.80, 17.40..19, 0.35
    look Vale, atTovin, 14.54
    look Tovin, atCorin, afterWord("already") + 0.03
    play Tovin, caught, 16.45..16.94, 17.85..18.40
    Tovin "I didn't do anything stupid! Can't a guy just want caffeine before nine?"
    play Tovin, press, 16.95..18.50, 19.92..21.50
    look Tovin, atVale, onWord("want") + 0.09

  shot 468, valePair:
    look Vale, badge, afterLine(-0.88)
    play Vale, tease, 20.40..21.90, 22.80..23.70
    Vale "You're not wearing your badge. And you've checked the door twice since you sat down."
    look Corin, atVale, 21.45
    look Vale, atTovin, 21.67
    play Tovin, caught, 22..22.80, 23.50..24.60
    look Tovin, coffee, 22.64
    look Corin, badge, 22.70
    look Corin, atTovin, 23.80
    look Tovin, atVale, 24.26
    play Vale, tease, 24.50..25.70, 27.30..28.60
    look Corin, atVale, 25.20
    play Tovin, caught, 26.45..28.15, 28.95..30.60
    look Corin, atTovin, 26.58

  shot 639, corinPair:
    play Corin, tease, 27.10..27.96, 28.52..29.80
    look Tovin, atCorin, 27.83
    Corin "You quit."
    look Vale, atCorin, 27.94
    play Tovin, hurt, 28.80..30.20, 33.10..34.50
    look Tovin, coffee, 29.27
    play Tovin, clearThroat, 29.60..29.87, 30.02..30.43
    Tovin "This morning. Twenty minutes ago."
    look Vale, atTovin, 30.45
    play Vale, caught, 30.70..31.90, 36..37.60
    play Corin, caught, 31..32, 34..36
    look Tovin, atCorin, 32.43

  shot 822, onVale:
    Vale "Tovin, that was a senior post. Did something happen?"
    look Tovin, atVale, 34.91
    look Corin, atVale, 35.40
    look Tovin, coffee, 37.86
    look Vale, atCorin, 37.95
    play Vale, caught, 39..40.30, 41.80..43.20
    look Vale, atTovin, 39.38
    play Tovin, caught, 39.70..41.42, 42.70..44.20

  shot 969, pastVale:
    look Corin, atTovin, 40.50
    look Tovin, atVale, 40.50
    play Tovin, press, 40.90..42.80, 44.10..45.70
    Tovin "Nothing happened! That's the whole problem!"
    hearOut Corin
    hearOut Vale
    look Tovin, atCorin, 43.54
    play Tovin, hurt, 45..46.50, 47.90..49.10
    look Tovin, atVale, 45.41
    continueLine Tovin, "I'm thirty-eight, Vale."
    play Tovin, press, 47.70..48.90, 50.30..52.40
    continueLine Tovin, "I spent six years sitting at a desk I hated because it looked sensible on paper."
    look Tovin, coffee, 48.50
    play Corin, caught, 48.90..50.80, 54.10..55.80

  shot 1191, onCorin:
    # Stay with her as he finishes the thought.
    look Tovin, atCorin, 50.05
    look Corin, coffee, 51.50
    play Tovin, hurt, 51.80..53.90, 58.30..59.40
    look Tovin, coffee, 52.50
    look Corin, atTovin, 53.22
    look Vale, coffee, 53.80

  shot 1293, onTovin:
    look Tovin, atVale, 54.50
    continueLine Tovin, "I woke up today and realized I couldn't walk through that lobby one more time without"
    push 1332, 1404, 0.12
    look Vale, atTovin, 55.80
    play Corin, caught, 58.30..60, 62.50..64.70
    look Tovin, coffee, 58.55
    play Tovin, hurt, 59.52..60.40, 62.90..65.80
    continueLine Tovin, "disappearing."
    play Vale, caught, 60.20..61.20, 64.80..66.80
    look Vale, coffee, 61.26

  shot 1497, valePair:
    Vale "Do you have a backup plan?"
    look Vale, atTovin, 62.83
    look Corin, atVale, 63.30
    look Tovin, atVale, 63.46
    look Corin, atTovin, 65.68
    look Tovin, coffee, 66.23
    play Tovin, smile, 66.40..66.88, 68.44..70.18, 0.64
    Tovin "Not even a bad one."
    laugh Tovin, 66.61, 0.28, 0.76
    laugh Tovin, 67.52, 0.32, 0.54
    look Tovin, atVale, 67.84
    ramp Corin, smile, 68, 69.40, 0.23

  shot 1677, corinPair:
    play Tovin, caught, 69.95..70.75, 71.14..72.60
    play Corin, tease, 70..70.44, 72.70..74.30
    Corin "Good. Took you long enough."
    look Tovin, atCorin, 70.57
    ramp Corin, smile, 70.80, 72.60, 0.77
    look Vale, atCorin, 70.89
    ramp Tovin, smile, 72.14, 73.42, 0.54
    ramp Vale, smile, 72.60, 73.80

  shot 1758, table:
    Vale "Coffee's on me. Order something warm. You're unemployed."
    laugh Vale, 73.51, 0.35, 0.63
    play Vale, tease, 74..75.20, 79.40..81.40
    laugh Vale, 74.10, 0.15, 0.43
    look Vale, atTovin, 74.21
    look Tovin, atVale, 74.32
    look Corin, atVale, 74.40
    look Vale, coffee, 76.14
    play Vale, smile, 76..76.85, 78.90..80.30, -0.57
    look Vale, atTovin, 77.13
    look Corin, atTovin, 78.80
    ramp Tovin, smile, 78.97, 80.70, 0.46
    look Tovin, coffee, 79.22
    look Tovin, atCorin, 80.27
    look Vale, atCorin, 80.32

  finish 1983
