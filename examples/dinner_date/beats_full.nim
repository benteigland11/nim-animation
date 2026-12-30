## Table for Two (Full 90 s Short): what happens, for how long, in what light.
import sculpt/story

const plan* = story("Table for Two",
  want = "bluff their way into keeping the best candlelit corner table without getting caught",
  obstacle = "their warm Parisian waiter arrives with a complimentary anniversary tart and asks how many years",
  question = "Will Lucas's anniversary white lie blow up in front of Marcel or turn into their first shared inside joke?",
  beats = [
    beat("chemistry_setup", 24.0,
         "Candlelit medium two-shot cutting to alternating close-ups across the corner table. Lucas leans in grinning as he admits telling the host they are celebrating a milestone to snag the corner seat; Claire bursts out laughing and calls out his bluff across the flame.",
         mood = 0.36, tension = 0.25, size = medium, place = "bistro corner table",
         action = 22.2, hold = 1.8,
         lines = @[
           says("Lucas", "Okay, tiny confession. I may have told the host we were celebrating an anniversary to get this table."),
           says("Claire", "An anniversary? We met last Tuesday!"),
           says("Lucas", "Hey, look at the view. It worked, didn't it?")
         ],
         light = light("table taper candle", side = 58, height = 15, ratio = 2.6, warmth = 0.62, level = 0.34),
         plants = @["anniversary white lie", "Bordeaux glasses"]),
    beat("waiter_arrival", 20.0,
         "Medium two-shot widening slightly to a 3/4 angle as Marcel walks smoothly up from off-screen right carrying a complimentary chocolate berry tart on a cream porcelain plate, sets it cleanly onto the open center-upstage tabletop spot, and beams warmly down at both of them.",
         but, mood = -0.12, tension = 0.64, size = medium,
         action = 18.4, hold = 1.6,
         lines = @[
           says("Marcel", "Bonsoir, with the chef's compliments for your special evening. How many years tonight?")
         ],
         light = light("table taper candle and wall sconce", side = 68, height = 17, ratio = 3.2, warmth = 0.54, level = 0.30),
         plants = @["chocolate berry tart"]),
    beat("awkward_pause", 24.0,
         "Tight alternating over-the-shoulder close-ups across the candle. For 2.6 dead-quiet seconds Lucas and Claire freeze with wide eyes; Claire recovers first with a dry deadpan smile, Lucas backs her up straight-faced, and a genuinely charmed Marcel nods warmly before departing off-screen right.",
         but, mood = 0.48, tension = 0.90, size = close, turn = true,
         action = 21.4, hold = 2.6,
         lines = @[
           says("Claire", "Three wonderful years... though it still feels like we just met last week."),
           says("Lucas", "Best three years of my life. Every single Tuesday."),
           says("Marcel", "Magnifique. Enjoy your tart, mes amis.")
         ],
         light = light("table taper candle close-up", side = 76, height = 12, ratio = 3.8, warmth = 0.48, level = 0.25),
         pays = @["anniversary white lie"]),
    beat("payoff_toast", 22.0,
         "Tight OTS holding straight-faced until Marcel's footsteps fade clear of earshot, cutting back to the warm candlelit two-shot as both break into overlapping laughter, glance down at the stolen chocolate berry tart, lift their Bordeaux glasses to an exact crystal kiss over the flickering flame, and hold warmly.",
         so, mood = 0.95, tension = 0.12, size = medium,
         action = 18.0, hold = 4.0,
         lines = @[
           says("Claire", "Three years? We are terrible people."),
           says("Lucas", "Terrible people with free chocolate tart. Happy anniversary, Claire."),
           says("Claire", "Happy anniversary, Lucas.")
         ],
         light = light("table taper candle glow", side = 46, height = 13, ratio = 2.0, warmth = 0.86, level = 0.48),
         pays = @["chocolate berry tart", "Bordeaux glasses"])
  ]).approved

when isMainModule: plan.report
