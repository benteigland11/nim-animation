## Make a Wish: what happens, for how long, in what light.
import sculpt/story

const plan* = story("Make a Wish",
  want = "blow out the candle so the wish counts",
  obstacle = "it is a trick candle",
  question = "Will the wish come true?",
  beats = [
    beat("candle", 3.0, "One lit candle on a small cake. A dark kitchen, blue window far behind.",
         mood = 0.1, tension = 0.1, size = insert, place = "kitchen", hold = 1.8,
         light = light("candle flame", side = 100, height = 10, ratio = 3.6, warmth = 0.85, level = 0.30),
         plants = @["trick"]),
    beat("lean", 3.2, "A face leans out of the dark into the light and looks at the flame.", so,
         mood = 0.2, tension = 0.2, size = medium, action = 2.0, hold = 1.0),
    beat("wish", 3.8, "The eyes close. The lips almost say it. A breath in.", so,
         mood = 0.4, tension = 0.4, size = close, action = 2.8, hold = 0.6),
    beat("blow", 1.7, "One soft breath. The flame bows flat, stretches and goes out.", so,
         mood = 0.3, tension = 0.6, size = medium, action = 1.0, hold = 0.5),
    beat("smoke", 3.0, "Smoke climbs from the wick through window light. The wick still glows.", so,
         mood = 0.3, tension = 0.3, size = insert, action = 1.6, hold = 1.2,
         allows = @["SWITCHED_SOURCE"], # The flame going out is the event.
         light = light("moonlit window", side = 125, height = 32, ratio = 3.4, warmth = -0.6, level = 0.17)),
    beat("smile", 2.0, "In the blue dark, a small private smile.", so,
         mood = 0.6, tension = 0.2, size = close, action = 1.0, hold = 0.8),
    beat("spark", 1.3, "The wick crackles. The flame pops back up.", but,
         mood = 0.0, tension = 0.8, size = insert, action = 0.6, hold = 0.5,
         allows = @["SWITCHED_SOURCE"], # So is the flame coming back.
         light = light("candle flame", side = 100, height = 10, ratio = 3.6, warmth = 0.85, level = 0.30),
         pays = @["trick"]),
    beat("stare", 2.6, "The smile is still there. The eyes go to the flame. The smile leaves.", so,
         mood = -0.4, tension = 0.7, size = close, action = 1.5, hold = 1.0),
    beat("again", 2.2, "A huge breath. This one is personal. Dark.", so,
         mood = -0.5, tension = 0.9, size = medium, action = 1.6, hold = 0.4),
    beat("pop", 1.8, "Stillness in the dark. Then the light pops back onto a face that has not moved.", but,
         mood = -0.6, tension = 0.95, size = close, action = 1.0, hold = 0.8),
    beat("give", 5.0, "A sigh up through the fringe lifts the hair. Then a helpless laugh.", so,
         mood = 0.9, tension = 0.2, size = close, cut = false, turn = true, action = 3.0, hold = 2.0)]).approved

when isMainModule: plan.report
