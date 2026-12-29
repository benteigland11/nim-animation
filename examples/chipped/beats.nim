## Chipped: what happens, for how long, in what light.
import sculpt/story

const plan* = story("Chipped",
  want = "be picked from the shelf",
  obstacle = "the chip it keeps hiding",
  question = "Will anyone take the last mug?",
  beats = [
    beat("shelf", 2.8, "Four mugs stand in morning sun. One has a chip in its rim.",
         mood = 0.1, tension = 0.1, size = wide, place = "kitchen", hold = 1.6,
         light = light("window sun", side = 72, height = 30, ratio = 2.4, warmth = 0.45, level = 0.62),
         plants = @["chip"]),
    beat("hide", 2.8, "The chipped mug scoots around until the chip faces the wall.", but,
         mood = 0.0, tension = 0.35, size = close, action = 1.9, hold = 0.5),
    beat("three", 1.6, "Next morning. Three mugs, and a clean ring in the dust.", but,
         mood = -0.2, tension = 0.45, size = wide,
         light = light("overcast window", side = 65, height = 38, ratio = 1.6, warmth = -0.2, level = 0.5)),
    beat("two", 1.2, "Another evening. Two mugs, two rings.", so,
         mood = -0.4, tension = 0.55, size = medium,
         light = light("low window sun", side = 74, height = 13, ratio = 3.2, warmth = 0.7, level = 0.45)),
    beat("alone", 2.4, "Blue dusk. The chipped mug stands alone, chip to the wall.", so,
         mood = -0.7, tension = 0.6, size = wide, hold = 1.4,
         light = light("window dusk", side = 80, height = 24, ratio = 2.6, warmth = -0.65, level = 0.3)),
    beat("storm", 1.8, "Night. Branch shadows thrash across the shelf.", but,
         mood = -0.8, tension = 0.75, size = medium,
         light = light("street lamp through branches", side = 60, height = 22, ratio = 3.6, warmth = -0.4, level = 0.17)),
    beat("lamp", 1.3, "A lamp clicks on in the next room. Its light reaches the mug.", but,
         mood = -0.5, tension = 0.9, size = medium, cut = false,
         allows = @["SWITCHED_SOURCE"], # The click is the event.
         light = light("lamp through the doorway", side = 72, height = 16, ratio = 3.4, warmth = 0.5, level = 0.46)),
    beat("turn", 4.0, "The mug scoots back around and leaves its chip in the light.", so,
         mood = 0.1, tension = 0.95, size = close, turn = true, action = 2.5, hold = 1.3),
    beat("sill", 4.4, "Dawn. The mug steams on the windowsill, full, chip in plain view.", so,
         mood = 0.9, tension = 0.1, size = medium, place = "windowsill", hold = 3.0,
         light = light("dawn sun", side = 122, height = 17, ratio = 2.4, warmth = 0.65, level = 0.66),
         pays = @["chip"])]).approved

when isMainModule: plan.report
