## One table, one recording clock. The friends see it before he can say it.
import sculpt/feature
import ./you_quit_scene
from ./you_quit_film import cafe

proc youQuit*(voices:openArray[RecordedLine]):auto =
  screenplay("You Quit", 24):
    company:
      Corin as perceptive
      Tovin as guarded
      Vale as stern

    act "The missing badge":
      scene booth, "You Quit", cafe, voices:
        interior "Café", morning
        featuring Corin, Tovin, Vale

        establish table
        play Tovin, clearThroat, 0.48..0.67, 0.77..1.04
        atSecond 0.72:
          look Tovin, door
        Tovin "So, how's the coffee today? Feels like they changed the roast."
        meetEyes Tovin, Vale
        play Tovin, tease, onLine()..afterWord("today"), 0.48
        onWord "coffee":
          Tovin.looksAway()
        afterWord "today", offset=0.54:
          close Corin
          Tovin.looksAt Corin
        play Corin, tease, onWord("changed")..afterLine(1.3), 0.41

        Corin "Tovin. You only order a double espresso when you've already done something stupid."
        Vale.looksAt Corin
        play Corin, tease, onWord("only")..afterWord("espresso"), 0.72
        onWord "when":
          cutTo corinPair
        play Tovin, caught, onWord("espresso")..afterWord("done"), 0.64
        afterWord "when":
          look Tovin, door
        onWord "done":
          Tovin.looksAt Corin

        Tovin "I didn't do anything stupid! Can't a guy just want caffeine before nine?"
        play Tovin, press, onLine(-0.18)..afterWord("stupid", offset=0.34), 0.73
        onWord "want":
          cutTo valePair
          Tovin.looksAt Vale
          look Vale, badge

        frameOn Vale, x=0.74, y=0.36, mm=62, stop=3.2, arc=2
        Vale "You're not wearing your badge. And you've checked the door twice since you sat down."
        travel onWord("wearing"), afterWord("door"), slide=0.08, rise=0.018
        rackFocus Vale, Tovin, onWord("badge"), afterWord("badge", offset=0.58)
        Corin.looksAt Vale
        onWord "wearing":
          Vale.looksAt Tovin
        afterWord "badge":
          look Corin, badge
          Tovin.looksAway()
        play Tovin, caught, onWord("badge")..onWord("and"), 0.56
        onWord "and":
          Tovin.looksAt Vale
          Corin.looksAt Tovin
        onWord "twice":
          close Corin
        frameOn Corin, x=0.40, y=0.39, mm=60, stop=6.3, arc= -14
        travel onWord("twice"), afterWord("down"), advance=0.044, arc=2.0
        play Corin, caught, onWord("twice")..afterLine(0.55), 0.38

        Corin "You quit."
        eyesOn Corin
        silence 1.8
        afterLine 0.12:
          cutTo pastVale
        frameOn Tovin, x=0.52, y=0.39, mm=66, stop=5.6, support=Support.shoulder
        travel afterLine(0.35), afterLine(2.2), slide= -0.055, advance=0.038
        hold 5.0
        afterLine 0.51:
          Tovin.looksAway()
        play Tovin, hurt, afterLine(0.25)..afterLine(4.4), 0.63
        play Tovin, clearThroat, 29.60..29.87, 30.02..30.43

        Tovin "This morning. Twenty minutes ago."
        Vale.looksAt Tovin
        onWord "twenty":
          Tovin.looksAt Corin
        afterLine 0.34:
          close Vale

        Vale "Tovin, that was a senior post. Did something happen?"
        eyesOn Vale
        play Vale, caught, onLine(-0.3)..afterWord("post"), 0.43
        onWord "post":
          Tovin.looksAway()
          Vale.looksAt Corin
        onWord "did":
          Vale.looksAt Tovin
        onWord "happen":
          cutTo pastVale
          Tovin.looksAt Vale

        Tovin "Nothing happened! That's the whole problem!"
        Corin.listens()
        Vale.listens()
        Corin.looksAt Tovin
        play Tovin, press, onLine(-0.17)..afterLine(0.53), 0.88
        onWord "problem":
          Tovin.looksAt Corin
        continues "I'm thirty-eight, Vale."
        Tovin.feels nervous, 0.53
        onWord "thirty":
          Tovin.looksAt Vale

        continues "I spent six years sitting at a desk I hated because it looked sensible on paper."
        onWord "years":
          Tovin.looksAway()
        onWord "desk":
          close Corin
        play Corin, hurt, onWord("hated")..afterLine(2.4), 0.54
        onWord "sensible":
          Corin.looksAway()
        silence 2.0
        afterLine 1.06:
          Corin.looksAt Tovin
        afterLine 1.72:
          close Tovin
        hold 9.0

        continues "I woke up today and realized I couldn't walk through that lobby one more time without"
        Tovin.looksAt Vale
        push onWord("realized"), afterWord("without", offset=0.77), 0.12
        onWord "lobby":
          Tovin.looksAt Corin
        onWord "without":
          Tovin.looksAway()
        silence 1.2
        continues "disappearing."
        play Tovin, hurt, onLine(-0.88)..afterLine(2.92), 0.77
        afterLine 0.42:
          Vale.looksAway()

        Vale "Do you have a backup plan?"
        Vale.looksAt Tovin
        onWord "have":
          Tovin.looksAt Vale
        afterLine 0.40:
          cutTo valePair
          Tovin.looksAway()
        laugh Tovin, 66.61, 0.28, 0.76
        laugh Tovin, 67.52, 0.32, 0.54
        Tovin "Not even a bad one."
        Tovin.looksAt Vale
        play Tovin, smile, onLine(-1.4)..afterLine(1.12), 0.59
        afterLine 0.52:
          cutTo corinPair

        Corin "Good. Took you long enough."
        Tovin.looksAt Corin
        afterWord "good":
          Vale.looksAt Corin
        ramp Corin, smile, afterWord("good"), onWord("long"), 0.77
        ramp Tovin, smile, onWord("enough"), afterLine(1.31), 0.51
        afterLine 0.43:
          cutTo table
        laugh Vale, 73.51, 0.35, 0.63
        laugh Vale, 74.10, 0.15, 0.43

        Vale "Coffee's on me. Order something warm. You're unemployed."
        meetEyes Vale, Tovin
        Corin.looksAt Vale
        play Vale, smile, onLine(-1.65)..afterWord("me", offset=0.8), 0.71
        onWord "order":
          Vale.looksAway()
        afterWord "warm":
          Vale.looksAt Tovin
        onWord "you're":
          Corin.looksAt Tovin
          Tovin.looksAway()
        ramp Vale, smile, afterLine(), afterLine(1.65), 0.61
        ramp Tovin, smile, afterLine(0.22), afterLine(1.6), 0.41
        afterLine 1.16:
          Tovin.looksAt Corin
        finish 1983
