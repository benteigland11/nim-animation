## Table for Two: what happens, for how long, in what light.
import sculpt/story

const plan* = story("Table for Two",
  want = "win her over across a candlelit dinner table he bluffed his way into",
  obstacle = "she immediately catches on to his white lie about their anniversary",
  question = "Will his cheeky bluff charm her or backfire?",
  beats = [
    beat("setup", 3.45,
         "Candlelit two-shot across the corner table. Lucas leans in smiling proudly, chuckling as he admits he told the host they were celebrating to snag the best seat.",
         mood = 0.28, tension = 0.26, size = medium, place = "bistro corner table",
         action = 2.65, hold = 0.80,
         allows = @["LATE_HOOK"], # 3.45 s opening two-shot establishes the candlelit table and Lucas's cheeky confession before the L-cut to Claire.
         light = light("table candle", side = 68, height = 16, ratio = 3.3, warmth = 0.56, level = 0.29),
         plants = @["candlelit corner table", "wine glasses"]),
    beat("call_out", 6.90,
         "L-cut to tight over-the-shoulder on Claire. She listens with amused disbelief, chuckles, calls out his anniversary fib about meeting last Tuesday, and breaks into a radiant laugh.",
         but, mood = 0.58, tension = 0.72, size = close, turn = true,
         action = 5.40, hold = 1.50,
         light = light("table candle close-up", side = 42, height = 11, ratio = 2.3, warmth = 0.80, level = 0.43)),
    beat("caught", 3.10,
         "L-cut to tight over-the-shoulder on Lucas. Caught red-handed, he laughs warmly back with crinkled eyes locked on hers: 'Hey, it worked, didn't it?'",
         so, mood = 0.78, tension = 0.42, size = close,
         action = 2.35, hold = 0.75,
         light = light("table candle close-up", side = 56, height = 12, ratio = 2.6, warmth = 0.76, level = 0.39)),
    beat("toast", 2.425,
         "J-cut back to the warm candlelit two-shot. Claire chuckles, conceding it is the best table in the room as they share warm eye contact and raise their crystal wine glasses into a gentle clink over the flame.",
         so, mood = 0.94, tension = 0.12, size = medium,
         action = 1.40, hold = 1.025,
         light = light("table candle glow", side = 48, height = 13, ratio = 2.0, warmth = 0.86, level = 0.48),
         pays = @["candlelit corner table", "wine glasses"])
  ]).approved

when isMainModule: plan.report
