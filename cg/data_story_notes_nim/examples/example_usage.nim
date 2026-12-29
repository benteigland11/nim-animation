import story_notes_lib

const plan = story("The last seat", want = "sit down", obstacle = "a bag on the seat", beats = [
  beat("aisle", 2.2, "A traveller stops beside the only free seat.", size = wide, tension = 0.1,
       place = "train", light = light("window", side = 75, level = 0.6), plants = @["torn ticket"]),
  beat("bag", 1.2, "A bag fills the seat.", but, mood = -0.3, tension = 0.5, size = insert),
  beat("look", 2.8, "The owner lifts the bag onto their lap.", so, mood = 0.5, tension = 0.6,
       size = close, turn = true, action = 1.6, hold = 1.0),
  beat("ticket", 3.0, "Two torn halves of one ticket.", but, mood = 0.8, tension = 0.2,
       size = insert, action = 0.8, hold = 1.6, pays = @["torn ticket"],
       light = light("tunnel lamps", side = 120, ratio = 3, warmth = 0.6, level = 0.35))])

for shot in plan.shots: echo tenths(shot.start), " s  ", plan.beats[shot.first].name
for note in plan.notes: echo note.code, ": ", note.message, " ", note.fix
