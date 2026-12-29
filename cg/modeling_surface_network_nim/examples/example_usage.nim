## Example usage of Surface Network & Mount Geometry (Nim).
##
## Builds two compound-curved panels sharing a common seam curve with a 4 mm shutline gap,
## 15 mm inward return flanges, a UV-bounded recessed pocket, and orthonormal mount frames.

import surface_network_lib

let centerLine = bezierCurve(
  vec3f(0.0, 0.30, 2.25),
  vec3f(0.0, 0.56, 1.85),
  vec3f(0.0, 0.72, 1.30),
  vec3f(0.0, 0.76, 0.72),
)
let seamCurve = bezierCurve(
  vec3f(0.76, 0.34, 2.12),
  vec3f(0.86, 0.64, 1.75),
  vec3f(0.88, 0.74, 1.25),
  vec3f(0.86, 0.78, 0.72),
)
let outerEdge = bezierCurve(
  vec3f(0.94, 0.24, 2.02),
  vec3f(1.02, 0.48, 1.68),
  vec3f(1.02, 0.56, 1.22),
  vec3f(0.98, 0.60, 0.72),
)
let frontTop = bezierCurve(
  vec3f(0.0, 0.30, 2.25),
  vec3f(0.32, 0.31, 2.23),
  vec3f(0.58, 0.33, 2.18),
  vec3f(0.76, 0.34, 2.12),
)
let rearTop = bezierCurve(
  vec3f(0.0, 0.76, 0.72),
  vec3f(0.30, 0.77, 0.72),
  vec3f(0.60, 0.77, 0.72),
  vec3f(0.86, 0.78, 0.72),
)
let frontSide = bezierCurve(
  vec3f(0.76, 0.34, 2.12),
  vec3f(0.84, 0.32, 2.10),
  vec3f(0.90, 0.28, 2.06),
  vec3f(0.94, 0.24, 2.02),
)
let rearSide = bezierCurve(
  vec3f(0.86, 0.78, 0.72),
  vec3f(0.91, 0.74, 0.72),
  vec3f(0.95, 0.68, 0.72),
  vec3f(0.98, 0.60, 0.72),
)

let topPatch = makeCoonsPatch(centerLine, seamCurve, frontTop, rearTop)
let sidePatch = makeCoonsPatch(seamCurve, outerEdge, frontSide, rearSide)

var topPanel = buildPanelCage(
  topPatch, gridU = 8, gridV = 8, gapM = 0.004'f32, flangeDepthM = 0.015'f32,
  extraUKnots = [0.25'f32, 0.75'f32], extraVKnots = [0.35'f32, 0.65'f32],
  skipMidlineX = true,
)
let pocketFrame = recessRegion(topPanel, 0.25'f32, 0.75'f32, 0.35'f32, 0.65'f32, depthM = 0.045'f32)
topPanel = mirrorPanelCageX(topPanel)
fitCageToSubdivision(topPanel, levels = 2)

var sidePanel = buildPanelCage(sidePatch, gridU = 6, gridV = 8, gapM = 0.004'f32, flangeDepthM = 0.015'f32)
fitCageToSubdivision(sidePanel, levels = 2)

let topSub = subdividePure(topPanel, levels = 2)
let sideSub = subdividePure(sidePanel, levels = 2)
let seamStats = measureSeamGap(topSub, sideSub, seamCurve)
let mountFrame = surfaceFrame(topPatch, 0.5'f32, 0.2'f32, offsetM = 0.005'f32)

echo "Top panel subdivided quads: ", topSub.faces.len
echo "Side panel subdivided quads: ", sideSub.faces.len
echo "Mean seam gap (mm): ", seamStats.meanGapM * 1000'f32
echo "Pocket floor frame origin: ", pocketFrame.pos
echo "Surface mount frame origin: ", mountFrame.pos
