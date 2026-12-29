import spatial_grammar_lib

let hull = originBox([1.2'f32, 0.8'f32, 0.9'f32], "chassis")
let sections = splitAxis(hull, axisY, [0.3'f32, 0.45'f32, 0.25'f32], gap = 0.012'f32)
let visorFrame = frameFace(sections[1], facePosZ, border = 0.06'f32, depth = 0.04'f32, inset = 0.01'f32)
let bolts = edgeFasteners(sections[1], facePosZ, insetFromEdge = 0.025'f32, pitch = 0.18'f32)
let (wingR, pivotR, axisR) = hingedAttachment(hull, facePosX, facePosY, [0.18'f32, 0.72'f32, 0.68'f32], gap = 0.012'f32, tag = "wing.R")

let parts = [
  RigPartInput(name: "chassis", center: hull.center, size: hull.size, mass: 0'f32),
  RigPartInput(name: "wing.R", center: wingR.center, size: wingR.size, mass: 14'f32)
]
let joints = [
  RigJointInput(support: "chassis", load: "wing.R", point: pivotR, axis: axisR)
]
let (envelopes, struts) = buildRigEnvelopes(parts, joints)
let hoses = buildRigHoses(parts, joints)
let mesh = buildBeveledBox(sections[1], bevel = 0.012'f32)
let cowling = buildTaperedHull(sections[2], facePosY, scaleU = 0.72'f32, scaleV = 0.78'f32, bevel = 0.01'f32)
let nacelle = buildLoftedHull(sections[0], facePosZ, armorStations(), sides = 16)
let louvres = buildLouvreBank(sections[1], faceNegZ, count = 4)

echo "sections=", sections.len, " rails=", visorFrame.rails.len,
     " fasteners=", bolts.len, " envelopes=", envelopes.len,
     " struts=", struts.len, " hoses=", hoses.len, " louvres=", louvres.len,
     " meshTris=", mesh.triangles.len, " cowlingTris=", cowling.triangles.len,
     " nacelleTris=", nacelle.triangles.len
