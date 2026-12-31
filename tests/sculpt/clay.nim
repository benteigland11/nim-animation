## Clay shows where things are and hides what they are made of.
import std/[math, os, osproc, strutils]
import sculpt/[compose, clay, forms]

let cube = blockMesh(vec3(2, 2, 2))
let round0 = ball(1, 40, 60)
proc standing(at: Vec3; mesh = cube; dye = vec3(0.6, 0.05, 0.05)): Sculpture =
  result.put(root(), "it", mesh, enamel(dye, 0, 0.5), moveBy(at[0], at[1], at[2]))
let lens: ClayLens = (vec3(0, 3, 12), vec3(0, 1, 0), 35'f32)
let b = bench(320, 134)
proc dot(x, y: int): int = int(b.picture[y * b.wide + x])

b.draw((lens, @[]))
let (bare, sky) = (b.picture, dot(160, 3))
b.draw((lens, @[clay(standing(vec3(0, 1, 0)), 0.9)]))
let pale = dot(160, 70)
let red = b.picture
b.draw((lens, @[clay(standing(vec3(0, 1, 0), dye = vec3(0, 0, 1)), 0.9)]))
doAssert b.picture == red, "Colour does not show"
b.draw((lens, @[clay(standing(vec3(0, 1, 0)), 0.3)]))
doAssert dot(160, 70) < pale - 50, "Its own shade does"
doAssert dot(160, 3) == sky

# The nearer one is in front, whichever is drawn first.
for order in 0..1:
  let two = [clay(standing(vec3(0, 1, 0)), 0.9), clay(standing(vec3(0, 1, -5)), 0.2)]
  b.draw((lens, @[two[order], two[1 - order]]))
  doAssert dot(160, 70) == pale

# What flies leaves its shadow on the road, and the road can be left out.
b.draw((lens, @[clay(standing(vec3(0, 9, 0)))]))
var dark = 0
for i in 0..<b.picture.len: dark += ord(b.picture[i].int < bare[i].int * 7 div 10)
doAssert dark > 100, $dark
b.draw((lens, @[]), road = false)
doAssert dot(160, 130) > 150

# Fine shapes are melted, but stay where they were.
b.draw((lens, @[clay(standing(vec3(0, 1, 0), round0), 0.9)]))
let (mid, edge) = (dot(160, 70), dot(100, 70))
let c = bench(320, 134)
c.draw((lens, @[])) # Too late to be melted now.
c.draw((lens, @[clay(standing(vec3(0, 1, 0), round0), 0.9)]))
doAssert abs(mid - int(c.picture[70 * 320 + 160])) < 40 and edge == int(c.picture[70 * 320 + 100])

# A wall that runs past the lens is still there.
b.draw((lens, @[clay(standing(vec3(0, 1, 11.5)), 0.2)]), road = false)
b.draw(((vec3(0, 1, 0), vec3(0, 1, -5), 24'f32), @[clay(standing(vec3(0, -0.5, -1)), 0.2)]), road = false)
doAssert dot(160, 130) < 120

doAssertRaises(ValueError): discard bench(321, 134)
let path = getTempDir() / "sculpt_clay_test.mp4"
let film = proc(i: int): ClayFrame = (lens, @[clay(standing(vec3(i.float32 * 0.1'f32, 1, 0)))])
film.renderClay(path, 12, 60, 320, 134)
let (said, code) = execCmdEx("ffprobe -v error -count_frames -show_entries stream=nb_read_frames -of csv=p=0 " & quoteShell(path))
doAssert code == 0 and said.strip.startsWith("48"), said
doAssertRaises(ValueError): film.renderClay(path, 5, 5)
removeFile path
echo "PASS clay"
