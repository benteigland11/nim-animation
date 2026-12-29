import folding_clearance_lib

let leaf = foldEnvelope(50, 30, 4, 35)
var edge = 0.0
var vertices: seq[array[3, float64]]
for i in 0..5:
  let centre = railCentre(leaf, i.float64*20, edge, 1)
  for x in [-leaf.halfX, leaf.halfX]:
    for y in [-leaf.halfY, leaf.halfY]:
      for z in [0.0, 2*leaf.halfZ]:
        vertices.add [x, centre+y, z]
  edge = centre+leaf.halfY
echo vertices.len, " envelope vertices, occupied length (mm) ", edge
