## Airbus H145 (BK117 D-3) Alpine Search-and-Rescue Helicopter (`examples/alpine_helipad/rescue_heli.nim`).
##
## Blueprint-faithful, photorealistic Swiss Rega / Air-Glaciers Alpine SAR helicopter built
## under the 6-Principle Craft Philosophy:
## - Local frame: nose `+Z` (`+3.95 m`), tail fin tip `-Z` (`-7.65 m`), up `+Y`, starboard `+X`,
##   with landing skids resting strictly at `y = 0.000 m`.
## - Single mathematical contract (`fuselagePt(s, phi)`) powering the entire painted teardrop nose,
##   flat-sided rescue cabin, upswept rear clamshell doors, AND all 10 flush curved tinted windows
##   via `bodySkin` + `trimmedOpeningPatch` (2 panoramic windscreen panes, 2 chin observation windows,
##   2 pilot door windows, 2 wide aft sliding medical door windows, 2 rear quarter windows).
## - Detailed dark cockpit & medical cabin interior visible behind `tintedGlass(0.58)` (glareshield,
##   3 Helionix MFD screens, center pedestal, dual pilot seats with bolsters/headrests, cyclic/collective
##   controls, cabin bulkhead & stretcher rail).
## - Sculpted twin-turbine upper cowling (`bodySkin`) with recessed forward louvre intakes, twin
##   angled heat-blued titanium exhaust nozzles (`revolve`), and detailed 5-blade bearingless main
##   rotor head (`layeredStack`, swashplates, hydraulic servo rams, 5 pitch links, elastomeric cuffs,
##   5 coned NACA-23012 swept airfoil blades with yellow tip bands + aerodynamic motion-blur disc).
## - Slender tapered tailboom with mid-boom horizontal stabilizer + sculpted endplate winglets,
##   signature Airbus H145 Fenestron shrouded tail rotor (`revolve` duct + `circularArchFlank`
##   fairings + swept airfoil vertical fin + 10 asymmetrically-spaced inner fan blades + tail skid).
## - High-clearance tubular skids (`minY == 0.000 m`), aerodynamic cross-tubes with live landing flex,
##   rear alpine snow bearpaws (`assemblyPlate` + bolt clamps), upper/lower wire-strike cutters,
##   gimbaled under-nose FLIR thermal turret (`opticalLensGlass`), belly searchlight, and starboard
##   external rescue hoist winch (`layeredStack` + `hydraulicRam` + steel cable & yellow-black bumper hook).
## - Genuine 4-phase aerodynamic approach -> +13.5 deg nose-up flare -> ground-effect cushion descent ->
##   rear-heel-first skid touchdown & damped flex settle -> idle on pad (`heliLandingPoseAt`).

import std/[math, os, strformat, strutils, json]
import sculpt/[compose, surface_network, mech_kit, preflight]

# ---------------------------------------------------------------------------
# 1. Public Exported Flight & Landing Kinematics Types & Constants
# ---------------------------------------------------------------------------

const
  HeliSkidTrackHalfX* = 1.18'f32     # Track width = 2.36 m (`x = +/-1.18 m`)
  HeliSkidTubeRadius* = 0.048'f32    # Bottom strictly at `y = 0.000 m`
  HeliSkidRearZ* = -1.45'f32
  HeliSkidFrontFlatZ* = 1.72'f32
  HeliSkidFrontTipZ* = 2.35'f32
  HeliRotorHubZ* = 0.15'f32
  HeliRotorHubY* = 3.38'f32
  HeliRotorRadius* = 5.40'f32        # 10.8 m diameter 5-blade main rotor
  HeliFenestronZ* = -6.75'f32
  HeliFenestronY* = 1.88'f32
  HeliFenestronInnerR* = 0.48'f32
  HeliFenestronOuterR* = 0.62'f32
  HeliFinTipZ* = -7.65'f32
  HeliFinTipY* = 3.25'f32

type
  HeliPose* = object
    pos*: Vec3                  ## Exact skid-bottom datum in world metres (`y == 0.0` at rest/touchdown)
    pitchDeg*: float32          ## Nose-up pitch in degrees (`+13.5` = nose-up flare, `0` = level)
    yawDeg*: float32            ## Heading in degrees (`+yaw` rotates nose `+Z` toward `+X`)
    rollDeg*: float32           ## Right-wing-down bank angle in degrees
    rotorAngleDeg*: float32     ## Main 5-blade rotor azimuth in degrees
    tailRotorAngleDeg*: float32 ## Fenestron 10-blade fan azimuth in degrees
    bladeConeDeg*: float32      ## Upward aerodynamic blade coning angle in degrees (`1.6..5.5`)
    rotorBlur*: float32         ## Motion-blur disc intensity (`0..1`)
    skidFlexM*: float32         ## Damped tubular-skid landing compression in metres (`0..0.032`)
    searchlightPower*: float32  ## Belly searchlight intensity (`0..1`)
    beaconPulse*: float32       ## Anti-collision red strobe pulse (`0..1`)
    downwashPower*: float32     ## Rotor ground-effect downwash intensity (`0..1`)
    skidTouchIntensity*: float32 ## Touchdown contact impulse (`0..1`) for audio/VFX cues
    tipVortexPower*: float32    ## High-G flare aerodynamic blade-tip condensation intensity (`0..1`)

# ---------------------------------------------------------------------------
# 2. Math & Interpolation Helpers
# ---------------------------------------------------------------------------

func clamp01(x: float32): float32 {.inline.} =
  clamp(x, 0.0'f32, 1.0'f32)

func smootherstep(e0, e1, x: float32): float32 {.inline.} =
  let d = e1 - e0
  if abs(d) < 1e-6'f32:
    return (if x >= e1: 1.0'f32 else: 0.0'f32)
  let t = clamp01((x - e0) / d)
  t * t * t * (t * (t * 6.0'f32 - 15.0'f32) + 10.0'f32)

func hermite1(p0, p1, m0, m1, t: float32): float32 {.inline.} =
  let u = clamp01(t)
  let u2 = u * u
  let u3 = u2 * u
  (2'f32 * u3 - 3'f32 * u2 + 1'f32) * p0 +
  (u3 - 2'f32 * u2 + u) * m0 +
  (-2'f32 * u3 + 3'f32 * u2) * p1 +
  (u3 - u2) * m1

func degRadF(d: float32): float32 {.inline.} =
  d * float32(PI / 180.0)

func stampVarying(mesh: Mesh, toHeli: Pose = identityPose()): Mesh =
  ## Lock `mesh.varying` to exact helicopter rest-space `(x, y, z)` coordinates so
  ## `h145LiveryDual` paints razor-sharp, zero-z-fighting Swiss Rega stripes across every mesh.
  mesh.varying = newSeq[Vec3](mesh.vertices.len)
  for i, v in mesh.vertices:
    mesh.varying[i] = apply(toHeli, v).rawVec3
  mesh.validate()
  mesh

func skidLowestLocalY(pitchDeg, rollDeg: float32): float32 =
  ## Exact minimum Y of the tubular skids in local helicopter space after applying
  ## `pitchDeg(-pitchDeg) * rollDeg(rollDeg)`. Ensures `pose.pos[1]` is the EXACT
  ## ground clearance of the lowest skid point (rear heel when pitched nose-up!).
  let rot = pitchDeg(-pitchDeg) * rollDeg(rollDeg)
  var minY = Inf.float32
  for sx in [-HeliSkidTrackHalfX, HeliSkidTrackHalfX]:
    for k in 0 .. 16:
      let frac = float32(k) / 16.0'f32
      let z = lerp(HeliSkidRearZ, HeliSkidFrontFlatZ, frac)
      let p = apply(rot, localPoint(sx, HeliSkidTubeRadius, z)).rawVec3
      # Account for the circular tube cross-section radius below the centerline
      let lowY = p[1] - HeliSkidTubeRadius
      if lowY < minY:
        minY = lowY
    # Also check upturned front bow samples
    for k in 1 .. 8:
      let u = float32(k) / 8.0'f32
      let z = lerp(HeliSkidFrontFlatZ, HeliSkidFrontTipZ, u)
      let y = HeliSkidTubeRadius + 0.29'f32 * u * u
      let p = apply(rot, localPoint(sx, y, z)).rawVec3
      let lowY = p[1] - HeliSkidTubeRadius
      if lowY < minY:
        minY = lowY
  minY

func heliWorldPose(pose: HeliPose): Pose =
  ## World rigid transform placing the helicopter's lowest skid point at exact `pose.pos[1]`.
  let liftY = -skidLowestLocalY(pose.pitchDeg, pose.rollDeg)
  moveBy(pose.pos[0], pose.pos[1] + liftY, pose.pos[2]) *
    yawDeg(pose.yawDeg) *
    pitchDeg(-pose.pitchDeg) *
    rollDeg(pose.rollDeg)

# ---------------------------------------------------------------------------
# 3. Physically-Calibrated Swiss Rega / Air-Glaciers Dual-Surface Shaders
# ---------------------------------------------------------------------------

dualSurface h145LiveryDual:
  # Rest-space helicopter coordinates (`varyingX/Y/Z`):
  # +Z = nose (+3.95 m), -Z = tail (-7.65 m), +Y = up (0..3.4 m), +/-X = sides
  let hx = varyingX
  let hy = varyingY
  let hz = varyingZ
  let ax = abs(hx)

  # Subtle metallic automotive clearcoat micro-flake & aircraft aluminum skin oil-canning
  let flake = noise(280.0 * hx, 280.0 * hy, 280.0 * hz)
  let skinMicro = noise(14.0 * hx, 14.0 * hy, 14.0 * hz)
  let grime = ease(-0.2, 0.75, noise(3.5 * hx, 4.5 * hy, 3.5 * hz))

  # 1. Calibrated Linear RGB Base Colors (strictly <= 0.61 linear for highlights!)
  #    International Rescue Red #B21B18 -> linear (0.445, 0.011, 0.009)
  #    Crisp Alpine White       #CCC8BE -> linear (0.585, 0.562, 0.506)
  #    Slate-Carbon             #242830 -> linear (0.018, 0.021, 0.029)
  let redR = 0.425 * (0.95 + 0.06 * flake + 0.02 * skinMicro)
  let redG = 0.012 * (0.95 + 0.06 * flake)
  let redB = 0.010 * (0.95 + 0.06 * flake)

  let whtR = 0.565 * (0.97 + 0.03 * flake)
  let whtG = 0.545 * (0.97 + 0.03 * flake)
  let whtB = 0.495 * (0.97 + 0.03 * flake)

  let carbR = 0.019 * (0.92 + 0.10 * flake)
  let carbG = 0.022 * (0.92 + 0.10 * flake)
  let carbB = 0.030 * (0.92 + 0.10 * flake)

  # 2. Crisp Alpine White Livery Zones:
  #    (a) Sculpted Alpine White upper doghouse crown & twin-engine deck hood (curves smoothly with cowling!)
  let dogCrownY = 2.24 + 0.12 * ease(0.65, 1.35, hz) - 0.14 * ease(-2.35, -1.25, hz)
  let roofWhite = ease(dogCrownY, dogCrownY + 0.028, hy) *
                  ease(-2.38, -2.22, hz) * (1.0 - ease(1.18, 1.32, hz)) *
                  (1.0 - ease(0.56, 0.62, ax))
  #    (b) Classic sweeping diagonal Swiss SAR fuselage cheatline + crisp lower pinstripe
  #        Starts low at nose cheek (z=+3.35, y=1.08), rises smoothly along cabin beltline,
  #        sweeps crisply back along the slender tailboom!
  let stripeCenterY = 1.14 + 0.16 * ease(3.40, 1.50, hz) + 0.58 * ease(-0.85, -2.60, hz)
  let stripeHalfH = 0.088 * (1.0 - 0.52 * ease(-1.60, -6.10, hz))
  let inMainBand = (1.0 - ease(stripeHalfH - 0.004, stripeHalfH + 0.004, abs(hy - stripeCenterY))) *
                   ease(-6.22, -6.10, hz) * (1.0 - ease(3.38, 3.50, hz))
  #        Thin parallel accent pinstripe below the main white cheatline
  let pinCenterY = stripeCenterY - stripeHalfH - 0.034
  let inPinBand = (1.0 - ease(0.012, 0.017, abs(hy - pinCenterY))) *
                  ease(-5.80, -5.65, hz) * (1.0 - ease(2.85, 2.98, hz))

  #    (c) Iconic Bold Swiss Alpine Rescue Cross on the Swept Vertical Fin (`z ~ -6.92, y ~ 2.78`)
  let finCrossH = (1.0 - ease(0.185, 0.195, abs(hz + 6.95))) *
                  (1.0 - ease(0.056, 0.064, abs(hy - 2.76)))
  let finCrossV = (1.0 - ease(0.056, 0.064, abs(hz + 6.95))) *
                  (1.0 - ease(0.185, 0.195, abs(hy - 2.76)))
  let finCross = clamp(finCrossH + finCrossV, 0.0, 1.0) * ease(0.02, 0.04, ax)

  #    (d) Swiss Rescue Cross on Aft Clamshell / Rear Cabin Flank (`z ~ -1.35, y ~ 1.46`)
  let sideCrossH = (1.0 - ease(0.20, 0.21, abs(hz + 1.38))) *
                   (1.0 - ease(0.060, 0.068, abs(hy - 1.48)))
  let sideCrossV = (1.0 - ease(0.060, 0.068, abs(hz + 1.38))) *
                   (1.0 - ease(0.20, 0.21, abs(hy - 1.48)))
  let sideCross = clamp(sideCrossH + sideCrossV, 0.0, 1.0) * ease(0.55, 0.65, ax)

  #    (e) White High-Visibility Fin Leading-Edge Cap & Horizontal Stabilizer Endplate Accent
  let whiteMask = clamp(roofWhite + inMainBand + inPinBand + finCross + sideCross, 0.0, 1.0)

  # 3. Slate-Carbon Anti-Glare Nose Brow, Lower Belly Stone-Guard & Exhaust Heat-Shield Zones:
  #    (a) Matte anti-glare black nose deck directly ahead of panoramic windscreen
  let antiGlare = ease(2.74, 2.82, hz) * (1.0 - ease(3.54, 3.64, hz)) *
                  ease(1.36, 1.42, hy) * (1.0 - ease(0.42, 0.50, ax))
  #    (b) Dark charcoal belly apron along cabin floor underside (`y < 0.86`, `z in [-1.05..+2.80]`)
  let bellyGuard = (1.0 - ease(0.84, 0.87, hy)) * ease(-1.15, -1.00, hz) * (1.0 - ease(2.85, 3.05, hz))
  #    (c) Dark weather-radar radome nose cap (`z > 3.68`)
  let radomeCap = ease(3.66, 3.69, hz)
  #    (d) Dark turbine exhaust soot / heat-shield apron behind engine cowling (`z in [-2.35..-1.40], y > 2.24`)
  let exhaustDeck = ease(2.22, 2.28, hy) * ease(-2.45, -2.25, hz) * (1.0 - ease(-1.42, -1.30, hz)) *
                    (1.0 - ease(0.48, 0.56, ax))
  #    (e) Fenestron inner duct throat dark acoustic composite liner (`z ~ -6.75, y ~ 1.88`)
  let fdZ = hz + 6.75
  let fdY = hy - 1.88
  let fDist = sqrt(fdZ * fdZ + fdY * fdY)
  let ductInner = (1.0 - ease(0.495, 0.525, fDist)) * (1.0 - ease(0.145, 0.162, ax))

  let carbonMask = clamp(antiGlare + bellyGuard + radomeCap + exhaustDeck + ductInner, 0.0, 1.0)

  # Subtle realistic turbine exhaust soot trail along upper aft tailboom behind exhaust pipes
  let sootTrail = ease(2.00, 2.14, hy) * ease(-4.20, -2.05, hz) * (1.0 - ease(-1.60, -1.45, hz)) *
                  (1.0 - ease(0.12, 0.36, ax)) * (0.20 + 0.14 * grime)

  # Combine Red -> White -> Carbon layers cleanly
  let baseR = redR * (1.0 - whiteMask) + whtR * whiteMask
  let baseG = redG * (1.0 - whiteMask) + whtG * whiteMask
  let baseB = redB * (1.0 - whiteMask) + whtB * whiteMask

  let finalR = (baseR * (1.0 - carbonMask) + carbR * carbonMask) * (1.0 - 0.55 * sootTrail)
  let finalG = (baseG * (1.0 - carbonMask) + carbG * carbonMask) * (1.0 - 0.55 * sootTrail)
  let finalB = (baseB * (1.0 - carbonMask) + carbB * carbonMask) * (1.0 - 0.52 * sootTrail)

  red = clamp(finalR, 0.008, 0.62)
  green = clamp(finalG, 0.008, 0.60)
  blue = clamp(finalB, 0.008, 0.58)
  metal = (0.14 * (1.0 - whiteMask) + 0.04 * whiteMask) * (1.0 - carbonMask) + 0.08 * carbonMask
  roughness = clamp(0.17 + 0.02 * flake + 0.36 * carbonMask + 0.22 * sootTrail, 0.12, 0.68)
  coat = clamp((0.96 - 0.86 * antiGlare - 0.78 * ductInner - 0.65 * bellyGuard) * (1.0 - 0.7 * sootTrail), 0.06, 0.96)
  coatRoughness = clamp(0.028 + 0.008 * skinMicro + 0.18 * carbonMask, 0.018, 0.28)

dualSurface rotorBladeDual:
  # Local blade coordinates: varyingX = radial span r (0.50..5.40 m), varyingZ = chord (-0.155..+0.155 m)
  let r = varyingX
  let c = varyingZ
  let weave = noise(140.0 * r, 40.0 * varyingY, 140.0 * c)
  # Stainless nickel-cobalt leading-edge rain/ice erosion strip (leading edge at c > +0.085 m)
  let leadingStrip = ease(0.082, 0.094, c)
  # High-visibility twin yellow tip warning stripes near outer blade tip (`r = 4.78..5.00` & `5.10..5.24`)
  let band1 = ease(4.78, 4.80, r) * (1.0 - ease(5.00, 5.02, r))
  let band2 = ease(5.10, 5.12, r) * (1.0 - ease(5.24, 5.26, r))
  let yellowBand = clamp(band1 + band2, 0.0, 1.0) * (1.0 - 0.85 * leadingStrip)

  # Dark matte-satin carbon composite blade body
  let bR = 0.022 * (0.94 + 0.08 * weave)
  let bG = 0.025 * (0.94 + 0.08 * weave)
  let bB = 0.032 * (0.94 + 0.08 * weave)
  # Safety Yellow #D4A518 -> linear (0.655, 0.376, 0.009) clamped gently to (0.58, 0.34, 0.012)
  let yR = 0.58
  let yG = 0.34
  let yB = 0.012
  # Nickel leading-edge metallic strip
  let mR = 0.44
  let mG = 0.46
  let mB = 0.48

  let r1 = bR * (1.0 - yellowBand) + yR * yellowBand
  let g1 = bG * (1.0 - yellowBand) + yG * yellowBand
  let bl1 = bB * (1.0 - yellowBand) + yB * yellowBand

  red = r1 * (1.0 - leadingStrip) + mR * leadingStrip
  green = g1 * (1.0 - leadingStrip) + mG * leadingStrip
  blue = bl1 * (1.0 - leadingStrip) + mB * leadingStrip
  metal = 0.06 * (1.0 - leadingStrip) + 0.92 * leadingStrip
  roughness = clamp(0.36 - 0.14 * leadingStrip - 0.06 * yellowBand + 0.04 * weave, 0.16, 0.48)
  coat = clamp(0.24 + 0.40 * yellowBand, 0.12, 0.65)
  coatRoughness = 0.12

dualSurface rotorBlurArcDual:
  # Motion-blurred swept blade sector: varyingX = radial span r (0.55..5.40 m),
  # varyingY = normalized trail fraction u in [0..1] (0 = at blade, 1 = trailing edge),
  # varyingZ = normalized radial fraction (0..1)
  let r = varyingX
  let uTrail = clamp(varyingY, 0.0, 1.0)
  let band1 = ease(4.78, 4.81, r) * (1.0 - ease(5.00, 5.03, r))
  let band2 = ease(5.10, 5.13, r) * (1.0 - ease(5.24, 5.27, r))
  let yellowArc = clamp(band1 + band2, 0.0, 1.0)
  let rootFade = ease(0.58, 1.15, r)
  let streak = 0.85 + 0.15 * sin(r * 14.0 + uTrail * 5.0)
  let bR = 0.024 * streak
  let bG = 0.027 * streak
  let bB = 0.034 * streak
  let yR = 0.56
  let yG = 0.33
  let yB = 0.015
  red = clamp((bR * (1.0 - yellowArc) + yR * yellowArc) * (0.45 + 0.55 * rootFade), 0.015, 0.58)
  green = clamp((bG * (1.0 - yellowArc) + yG * yellowArc) * (0.45 + 0.55 * rootFade), 0.015, 0.36)
  blue = clamp((bB * (1.0 - yellowArc) + yB * yellowArc) * (0.45 + 0.55 * rootFade), 0.015, 0.05)
  metal = 0.18 * (1.0 - yellowArc)
  roughness = clamp(0.28 + 0.16 * uTrail, 0.22, 0.48)
  coat = clamp(0.32 * (1.0 - 0.5 * uTrail), 0.08, 0.36)
  coatRoughness = 0.18

dualSurface heatBluedExhaustDual:
  # Heat-blued Inconel/titanium jet turbine exhaust pipe (`varyingY` = axial distance 0..0.62 m)
  let t = clamp(varyingY / 0.62, 0.0, 1.0)
  let grain = noise(80.0 * varyingX, 24.0 * varyingY, 80.0 * varyingZ)
  let straw = ease(0.15, 0.48, t) * (1.0 - ease(0.58, 0.85, t))
  let violet = ease(0.45, 0.78, t) * (1.0 - ease(0.85, 1.0, t))
  let soot = ease(0.76, 0.98, t)
  red = clamp((0.28 + 0.16 * straw - 0.12 * violet) * (1.0 - 0.65 * soot) * (0.94 + 0.08 * grain), 0.03, 0.52)
  green = clamp((0.27 + 0.06 * straw - 0.14 * violet) * (1.0 - 0.65 * soot) * (0.94 + 0.08 * grain), 0.03, 0.48)
  blue = clamp((0.30 - 0.08 * straw + 0.14 * violet) * (1.0 - 0.58 * soot) * (0.94 + 0.08 * grain), 0.04, 0.54)
  metal = clamp(0.92 - 0.55 * soot, 0.25, 0.95)
  roughness = clamp(0.22 + 0.32 * soot + 0.04 * grain, 0.16, 0.62)

# ---------------------------------------------------------------------------
# 4. Calibrated Material Palette for Airbus H145
# ---------------------------------------------------------------------------

type
  HeliMaterials = object
    fuselageLivery: Finish
    rescueRed: Finish
    alpineWhite: Finish
    slateCarbon: Finish
    matteCockpit: Finish
    seatFabric: Finish
    harnessRed: Finish
    rubberSeal: Finish
    cockpitGlass: Finish
    opticGlass: Finish
    titanium: Finish
    machinedSteel: Finish
    chrome: Finish
    brass: Finish
    bladeFinish: Finish
    bladeBlurDisc: Finish
    bladeBlurNear: Finish
    bladeBlurMid: Finish
    bladeBlurFar: Finish
    tipVortexWisp: Finish
    tailBlurDisc: Finish
    tailBlurStreak: Finish
    exhaustFinish: Finish
    safetyYellow: Finish
    mfdGlow: Finish
    strobeGlow: Finish
    searchlightGlow: Finish
    navRedGlow: Finish
    navGreenGlow: Finish

proc buildHeliMaterials(pose: HeliPose): HeliMaterials =
  let pulse = clamp01(pose.beaconPulse)
  let slPow = clamp01(pose.searchlightPower)
  let blurBase = clamp01(pose.rotorBlur)
  let blurA = clamp(0.085'f32 * blurBase, 0.0'f32, 0.11'f32)
  let blurNearA = clamp(0.36'f32 * blurBase, 0.0'f32, 0.40'f32)
  let blurMidA = clamp(0.22'f32 * blurBase, 0.0'f32, 0.26'f32)
  let blurFarA = clamp(0.115'f32 * blurBase, 0.0'f32, 0.14'f32)
  let tailBlurA = clamp(0.20'f32 * blurBase, 0.0'f32, 0.24'f32)
  let tailStreakA = clamp(0.32'f32 * blurBase, 0.0'f32, 0.38'f32)
  let vortexA = clamp(0.16'f32 * clamp01(pose.tipVortexPower), 0.0'f32, 0.20'f32)

  result = HeliMaterials(
    fuselageLivery: enamelHex("#B21B18", roughness = 0.17'f32, metallic = 0.14'f32,
                              coat = 0.96'f32, coatRoughness = 0.028'f32).withSurface(h145LiveryDual),
    rescueRed: enamelHex("#B21B18", roughness = 0.18'f32, metallic = 0.14'f32,
                         coat = 0.94'f32, coatRoughness = 0.032'f32),
    alpineWhite: enamelHex("#CCC8BE", roughness = 0.20'f32, metallic = 0.04'f32,
                           coat = 0.88'f32, coatRoughness = 0.040'f32),
    slateCarbon: enamelHex("#242830", roughness = 0.42'f32, metallic = 0.14'f32,
                           coat = 0.22'f32, coatRoughness = 0.18'f32),
    matteCockpit: enamelHex("#1A1D22", roughness = 0.78'f32, metallic = 0.04'f32),
    seatFabric: enamelHex("#282C34", roughness = 0.82'f32, sheen = 0.18'f32),
    harnessRed: enamelHex("#9C201B", roughness = 0.72'f32),
    rubberSeal: rubberTire(),
    cockpitGlass: tintedGlass(opacity = 0.64'f32),
    opticGlass: opticalLensGlass(opacity = 0.34'f32),
    titanium: enamelHex("#6E747C", roughness = 0.24'f32, metallic = 0.92'f32).brushedStock,
    machinedSteel: machinedSteel(),
    chrome: chromeTrim(),
    brass: agedBrass(),
    bladeFinish: enamelHex("#242830", roughness = 0.34'f32, metallic = 0.08'f32).withSurface(rotorBladeDual),
    bladeBlurDisc: enamel(vec3(0.032'f32, 0.035'f32, 0.040'f32), roughness = 0.28'f32,
                          coat = 0.30'f32, coatRoughness = 0.20'f32).coated(opacity = blurA),
    bladeBlurNear: enamel(vec3(0.035'f32, 0.038'f32, 0.042'f32), roughness = 0.28'f32,
                          coat = 0.32'f32, coatRoughness = 0.18'f32).withSurface(rotorBlurArcDual).coated(opacity = blurNearA),
    bladeBlurMid: enamel(vec3(0.035'f32, 0.038'f32, 0.042'f32), roughness = 0.32'f32,
                         coat = 0.24'f32, coatRoughness = 0.22'f32).withSurface(rotorBlurArcDual).coated(opacity = blurMidA),
    bladeBlurFar: enamel(vec3(0.035'f32, 0.038'f32, 0.042'f32), roughness = 0.38'f32,
                         coat = 0.16'f32, coatRoughness = 0.26'f32).withSurface(rotorBlurArcDual).coated(opacity = blurFarA),
    tipVortexWisp: enamel(vec3(0.58'f32, 0.61'f32, 0.66'f32), roughness = 0.55'f32,
                          coat = 0.08'f32).coated(opacity = vortexA),
    tailBlurDisc: enamel(vec3(0.042'f32, 0.046'f32, 0.052'f32), roughness = 0.30'f32,
                         coat = 0.28'f32).coated(opacity = tailBlurA),
    tailBlurStreak: enamel(vec3(0.24'f32, 0.26'f32, 0.29'f32), metal = 0.68'f32, roughness = 0.24'f32,
                           coat = 0.22'f32).coated(opacity = tailStreakA),
    exhaustFinish: enamelHex("#5A606A", roughness = 0.24'f32, metallic = 0.92'f32).withSurface(heatBluedExhaustDual),
    safetyYellow: enamelHex("#D4A518", roughness = 0.28'f32, coat = 0.75'f32, coatRoughness = 0.08'f32),
    mfdGlow: enamel(vec3(0.04'f32, 0.16'f32, 0.18'f32), roughness = 0.15'f32,
                    glow = vec3(0.10'f32, 0.42'f32, 0.46'f32)),
    strobeGlow: enamel(vec3(0.35'f32, 0.04'f32, 0.03'f32), roughness = 0.20'f32,
                       glow = vec3(5.4'f32, 0.32'f32, 0.10'f32) * (0.18'f32 + 0.82'f32 * pulse)),
    searchlightGlow: enamel(vec3(0.85'f32, 0.84'f32, 0.80'f32), roughness = 0.12'f32,
                            glow = vec3(4.8'f32, 4.6'f32, 4.1'f32) * slPow),
    navRedGlow: enamel(vec3(0.40'f32, 0.04'f32, 0.03'f32), roughness = 0.20'f32,
                       glow = vec3(2.8'f32, 0.18'f32, 0.06'f32)),
    navGreenGlow: enamel(vec3(0.04'f32, 0.38'f32, 0.12'f32), roughness = 0.20'f32,
                         glow = vec3(0.16'f32, 2.6'f32, 0.55'f32)),
  )

# ---------------------------------------------------------------------------
# 5. Single-Contract Analytic Fuselage Surface (`fuselagePt`)
# ---------------------------------------------------------------------------
# Blueprint-exact Airbus H145 (BK117 D-3) longitudinal station table:
# Nose tip z = +3.95 m -> windshield base z = +2.68 m -> cabin roof z = +1.25..-1.45 m
# -> upswept rear clamshell doors -> tailboom root z = -2.35 m.
# Cabin width = 1.84 m (`halfW = 0.92 m`), cabin belly y = 0.72 m, cabin roof y = 2.15 m.

type
  FuselageStation = object
    s: float32
    z: float32
    yBot: float32
    yTop: float32
    halfW: float32
    pTop: float32
    pBot: float32
    yMidFrac: float32

const FuselageStations = [
  FuselageStation(s: 0.000'f32, z:  3.95'f32, yBot: 1.150'f32, yTop: 1.190'f32, halfW: 0.012'f32, pTop: 2.00'f32, pBot: 2.00'f32, yMidFrac: 0.50'f32),
  FuselageStation(s: 0.035'f32, z:  3.78'f32, yBot: 0.990'f32, yTop: 1.325'f32, halfW: 0.320'f32, pTop: 2.08'f32, pBot: 2.15'f32, yMidFrac: 0.48'f32),
  FuselageStation(s: 0.080'f32, z:  3.54'f32, yBot: 0.862'f32, yTop: 1.435'f32, halfW: 0.555'f32, pTop: 2.24'f32, pBot: 2.42'f32, yMidFrac: 0.46'f32),
  FuselageStation(s: 0.145'f32, z:  3.18'f32, yBot: 0.766'f32, yTop: 1.525'f32, halfW: 0.745'f32, pTop: 2.45'f32, pBot: 2.88'f32, yMidFrac: 0.45'f32),
  FuselageStation(s: 0.215'f32, z:  2.82'f32, yBot: 0.725'f32, yTop: 1.575'f32, halfW: 0.848'f32, pTop: 2.72'f32, pBot: 3.32'f32, yMidFrac: 0.44'f32),
  FuselageStation(s: 0.315'f32, z:  2.12'f32, yBot: 0.720'f32, yTop: 1.885'f32, halfW: 0.908'f32, pTop: 3.00'f32, pBot: 3.65'f32, yMidFrac: 0.44'f32),
  FuselageStation(s: 0.435'f32, z:  1.22'f32, yBot: 0.720'f32, yTop: 2.148'f32, halfW: 0.920'f32, pTop: 3.40'f32, pBot: 3.85'f32, yMidFrac: 0.44'f32),
  FuselageStation(s: 0.610'f32, z:  0.14'f32, yBot: 0.720'f32, yTop: 2.150'f32, halfW: 0.920'f32, pTop: 3.48'f32, pBot: 3.90'f32, yMidFrac: 0.44'f32),
  FuselageStation(s: 0.785'f32, z: -0.98'f32, yBot: 0.722'f32, yTop: 2.150'f32, halfW: 0.912'f32, pTop: 3.30'f32, pBot: 3.70'f32, yMidFrac: 0.44'f32),
  FuselageStation(s: 0.865'f32, z: -1.48'f32, yBot: 0.895'f32, yTop: 2.142'f32, halfW: 0.790'f32, pTop: 2.85'f32, pBot: 2.95'f32, yMidFrac: 0.47'f32),
  FuselageStation(s: 0.935'f32, z: -1.92'f32, yBot: 1.245'f32, yTop: 2.132'f32, halfW: 0.575'f32, pTop: 2.40'f32, pBot: 2.40'f32, yMidFrac: 0.49'f32),
  FuselageStation(s: 1.000'f32, z: -2.34'f32, yBot: 1.580'f32, yTop: 2.120'f32, halfW: 0.360'f32, pTop: 2.10'f32, pBot: 2.10'f32, yMidFrac: 0.50'f32),
]

func catmull1D(v0, v1, v2, v3, t: float32): float32 {.inline.} =
  let t2 = t * t
  let t3 = t2 * t
  0.5'f32 * ((2'f32 * v1) +
             (-v0 + v2) * t +
             (2'f32 * v0 - 5'f32 * v1 + 4'f32 * v2 - v3) * t2 +
             (-v0 + 3'f32 * v1 - 3'f32 * v2 + v3) * t3)

func sampleFuselageStation(sIn: float32): FuselageStation =
  let s = clamp01(sIn)
  let n = FuselageStations.len
  var i = 0
  while i < n - 2 and FuselageStations[i + 1].s < s:
    inc i
  let s0 = FuselageStations[i].s
  let s1 = FuselageStations[i + 1].s
  let t = clamp01((s - s0) / max(1e-6'f32, s1 - s0))
  let i0 = max(0, i - 1)
  let i1 = i
  let i2 = min(n - 1, i + 1)
  let i3 = min(n - 1, i + 2)
  template interp(field: untyped): float32 =
    catmull1D(FuselageStations[i0].field, FuselageStations[i1].field,
              FuselageStations[i2].field, FuselageStations[i3].field, t)
  # Smooth monotonic Z + Catmull-Rom smooth profile curves (clamped to prevent overshoot near nose)
  result = FuselageStation(
    s: s,
    z: lerp(FuselageStations[i1].z, FuselageStations[i2].z, t),
    yBot: max(0.718'f32, interp(yBot)),
    yTop: min(2.155'f32, interp(yTop)),
    halfW: max(0.008'f32, interp(halfW)),
    pTop: clamp(interp(pTop), 2.0'f32, 4.0'f32),
    pBot: clamp(interp(pBot), 2.0'f32, 4.0'f32),
    yMidFrac: clamp(interp(yMidFrac), 0.40'f32, 0.55'f32),
  )

func fuselagePt*(s, phi: float32): Vec3 =
  ## Single-contract Airbus H145 fuselage surface:
  ## - `s in [0, 1]`: longitudinal station from nose apex (`z = +3.95 m`) to tailboom root (`z = -2.34 m`)
  ## - `phi in [-pi, +pi]`: cross-section angle (`0 = top`, `+pi/2 = right/+X`, `-pi/2 = left/-X`, `+/-pi = bottom`)
  let st = sampleFuselageStation(s)
  let yMid = st.yBot + st.yMidFrac * (st.yTop - st.yBot)
  let ryUp = max(0.008'f32, st.yTop - yMid)
  let ryDn = max(0.008'f32, yMid - st.yBot)
  let cx = sin(phi)
  let cy = cos(phi)
  let p = if cy >= 0.0'f32: st.pTop else: st.pBot
  let ax = max(abs(cx), 1e-6'f32)
  let ay = max(abs(cy), 1e-6'f32)
  let denom = pow(pow(ax, p) + pow(ay, p), 1.0'f32 / p)
  let sx = cx / denom
  let sy = cy / denom
  let x = sx * st.halfW
  let y = yMid + (if sy >= 0.0'f32: sy * ryUp else: sy * ryDn)
  vec3(x, y, st.z)

func fuselageNormal(s, phi: float32): Vec3 =
  let epsS = 1.5e-3'f32
  let epsP = 3.0e-3'f32
  let pU1 = fuselagePt(s, phi + epsP)
  let pU0 = fuselagePt(s, phi - epsP)
  let pV1 = fuselagePt(min(1.0'f32, s + epsS), phi)
  let pV0 = fuselagePt(max(0.0'f32, s - epsS), phi)
  let n = cross(pU1 - pU0, pV1 - pV0)
  if length(n) > 1e-9'f32: unit(n) else: vec3(0'f32, 1'f32, 0'f32)

proc fuselageRegionSkin(s0, s1, phi0, phi1: float32, nu, nv: int): Mesh =
  ## Exact tiled patch of `fuselagePt(s, phi)` with guaranteed outward normals (`u = phi`, `v = s`).
  bodySkin(nu, nv, proc(u, v: float32): Vec3 =
    let phi = lerp(phi0, phi1, u)
    let s = lerp(s0, s1, v)
    fuselagePt(s, phi)
  )

proc squareOuterLoop(t: float32): tuple[u, v: float32] =
  ## Perimeter of `[0, 1]^2` traversed CCW (`q=0` bottom, `q=1` right, `q=2` top, `q=3` left).
  let q = clamp(int(floor(t * 4.0'f32)), 0, 3)
  let f = clamp01(t * 4.0'f32 - float32(q))
  case q
  of 0: (f, 0.0'f32)
  of 1: (1.0'f32, f)
  of 2: (1.0'f32 - f, 1.0'f32)
  else: (0.0'f32, 1.0'f32 - f)

proc roundedRectApertureLoop(u0, u1, v0, v1, cornerR: float32): proc(t: float32): tuple[u, v: float32] =
  ## Smooth rounded-rectangle opening inside `[u0, u1] x [v0, v1]` aligned with `squareOuterLoop`
  ## quarters (`q = 0, 1, 2, 3`) so `trimmedOpeningPatch` skin strips stay untwisted and sleek.
  let uc = 0.5'f32 * (u0 + u1)
  let vc = 0.5'f32 * (v0 + v1)
  let hu = max(0.02'f32, 0.5'f32 * (u1 - u0))
  let hv = max(0.02'f32, 0.5'f32 * (v1 - v0))
  let pExp = clamp(2.0'f32 + 5.5'f32 * (1.0'f32 - clamp(cornerR, 0.05'f32, 0.95'f32)), 2.2'f32, 7.2'f32)
  result = proc(t: float32): tuple[u, v: float32] =
    # Map quarter perimeter t in [0, 1] to angle starting at bottom-left (-3*pi/4) going CCW!
    let ang = -0.75'f32 * float32(PI) + Turn * t
    let ca = cos(ang)
    let sa = sin(ang)
    let den = pow(pow(max(abs(ca), 1e-6'f32), pExp) + pow(max(abs(sa), 1e-6'f32), pExp), 1.0'f32 / pExp)
    (uc + hu * (ca / den), vc + hv * (sa / den))

proc fuselageWindowAperture(
    s0, s1, phi0, phi1: float32,
    uPad0, uPad1, vPad0, vPad1: float32,
    cornerR = 0.24'f32,
    depthM = 0.045'f32,
    domeM = 0.0018'f32,
    gasketRadiusM = 0.0085'f32,
    segsU = 10,
    segsV = 5,
): ApertureResult =
  ## Cut an exact single-contract flush window out of `fuselagePt(s, phi)` on `[s0..s1] x [phi0..phi1]`.
  let surf = proc(u, v: float32): Vec3 =
    fuselagePt(lerp(s0, s1, v), lerp(phi0, phi1, u))
  trimmedOpeningPatch(
    surface = surf,
    outerBound = squareOuterLoop,
    apertureBound = roundedRectApertureLoop(uPad0, 1.0'f32 - uPad1, vPad0, 1.0'f32 - vPad1, cornerR),
    depthM = depthM,
    domeM = domeM,
    gasketRadiusM = gasketRadiusM,
    segsU = segsU,
    segsV = segsV,
    flipNormal = false,
  )

# ---------------------------------------------------------------------------
# 6. Analytic Cowling, Tailboom, Fenestron & Airfoil Geometry Builders
# ---------------------------------------------------------------------------

proc buildDoghouseCowling(): Mesh =
  ## Sculpted twin-turbine upper engine cowling ("doghouse") rising organically out of the
  ## cabin roof (`y = 2.02 m`, wide `halfW = 0.72 m`) up to `y = 2.66 m`, tapering smoothly
  ## into the tailboom dorsal spine with integrated forward turbine cheek bulges.
  const nz = 28
  const nphi = 26
  bodySkin(nphi, nz, proc(u, v: float32): Vec3 =
    let z = lerp(1.42'f32, -2.58'f32, v)
    let frontRise = smootherstep(1.42'f32, 0.58'f32, z)
    let aftTaper = 1.0'f32 - smootherstep(-1.05'f32, -2.58'f32, z)
    let hProfile = frontRise * (0.20'f32 + 0.80'f32 * aftTaper)
    let halfW = (0.28'f32 + 0.44'f32 * smootherstep(1.42'f32, 0.62'f32, z)) *
                (0.32'f32 + 0.68'f32 * (1.0'f32 - smootherstep(-0.98'f32, -2.58'f32, z)))
    let yBase = lerp(2.02'f32, 1.96'f32, smootherstep(-1.15'f32, -2.58'f32, z))
    let yCrest = yBase + 0.64'f32 * hProfile
    let ang = lerp(-0.5'f32 * float32(PI), 0.5'f32 * float32(PI), u)
    let sx = sin(ang)
    let sy = max(0.0'f32, cos(ang))
    let p = 2.85'f32
    let den = pow(pow(max(abs(sx), 1e-6'f32), p) + pow(max(sy, 1e-6'f32), p), 1.0'f32 / p)
    let nx = sx / den
    let ny = sy / den
    # Smooth twin-Arriel-2E turbine cheek shoulders (no detached pods!)
    let cheekBulge = 0.042'f32 * exp(-pow((abs(nx) - 0.64'f32) / 0.28'f32, 2.0'f32)) *
                     smootherstep(1.25'f32, 0.68'f32, z) * aftTaper
    vec3(nx * halfW, yBase + ny * (yCrest - yBase) + cheekBulge, z)
  )

proc buildDoghouseCap(isFront: bool): Mesh =
  ## Closes the front/rear tips of the doghouse cleanly inside the roof silhouette.
  let zPos = if isFront: 1.42'f32 else: -2.58'f32
  let halfW = if isFront: 0.28'f32 else: 0.23'f32
  let yBase = if isFront: 2.02'f32 else: 1.96'f32
  let yTop = if isFront: 2.09'f32 else: 2.11'f32
  bodySkin(12, 4, proc(u, v: float32): Vec3 =
    let ang = lerp(-0.5'f32 * float32(PI), 0.5'f32 * float32(PI), u)
    let r = lerp(1.0'f32, 0.06'f32, v)
    vec3(sin(ang) * halfW * r, yBase + max(0.0'f32, cos(ang)) * (yTop - yBase) * r,
         zPos + (if isFront: 0.025'f32 * v else: -0.035'f32 * v)),
    reverse = not isFront
  )

proc buildTailboomSkin(): Mesh =
  ## Slender tapered oval Airbus H145 tailboom running from rear fuselage root (`z = -2.26 m`)
  ## seamlessly deep into the Fenestron forward fairing (`z = -6.36 m`).
  bodySkin(24, 26, proc(u, v: float32): Vec3 =
    let phi = lerp(-float32(PI), float32(PI), u)
    let z = lerp(-2.26'f32, -6.36'f32, v)
    let rx = lerp(0.365'f32, 0.148'f32, pow(v, 0.86'f32))
    let ry = lerp(0.275'f32, 0.215'f32, pow(v, 0.82'f32))
    let yC = lerp(1.855'f32, 1.880'f32, v)
    let sx = sin(phi)
    let sy = cos(phi)
    # Subtle dorsal drive-shaft cover ridge along top of tailboom
    let dorsalRidge = 0.038'f32 * exp(-pow(phi / 0.36'f32, 2.0'f32)) * (1.0'f32 - 0.35'f32 * v)
    vec3(sx * rx, yC + sy * ry + dorsalRidge, z)
  )

proc buildMainRotorBlade(): Mesh =
  ## Authentic Airbus H145 Blue-Edge 5-blade composite airfoil rotor blade:
  ## spans local `+X` from root `r = 0.52 m` to tip `r = 5.40 m`, leading edge toward `+Z`,
  ## parabolic outer tip sweep (`r = 4.88..5.40 m`), NACA-23012 cambered profile + 7 deg washout twist.
  const spanSegs = 28
  const chordSegs = 20
  result = bodySkin(chordSegs, spanSegs, proc(u, v: float32): Vec3 =
    let r = lerp(0.52'f32, HeliRotorRadius, v)
    let isUpper = u <= 0.5'f32
    let xc = clamp01(if isUpper: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    # Chord tapers gently at root cuff & narrows slightly at parabolic swept Blue-Edge tip
    let tipMask = smootherstep(4.82'f32, HeliRotorRadius, r)
    let rootMask = smootherstep(0.52'f32, 0.88'f32, r)
    let chord = (0.21'f32 + 0.130'f32 * rootMask) * (1.0'f32 - 0.28'f32 * tipMask)
    let sweepBack = -0.14'f32 * tipMask * tipMask
    let halfThick = chord * 0.062'f32 * (1.0'f32 - 0.18'f32 * tipMask)
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    # Subtle aerodynamic camber (NACA 23012 feel)
    let camber = 0.016'f32 * chord * sin(float32(PI) * xc)
    # Leading edge at xc=0 -> z = +0.28*chord; trailing edge at xc=1 -> z = -0.72*chord
    let zLocal = (0.28'f32 - xc) * chord + sweepBack
    let yLocal = camber + (if isUpper: 1.0'f32 else: -1.0'f32) * yt * halfThick * 2.0'f32
    # Realistic collective + linear aerodynamic twist (root +10 deg -> tip +3 deg)
    let twistRad = degRadF(lerp(10.0'f32, 3.0'f32, v))
    let ct = cos(twistRad)
    let st = sin(twistRad)
    let yRot = yLocal * ct + zLocal * st
    let zRot = -yLocal * st + zLocal * ct
    vec3(r, yRot, zRot),
    reverse = true
  )
  # Seal blade tip cleanly with `varying` locked to local blade coords `(r, y, z)`
  result = stampVarying(result)

proc buildFenestronDuctRing(): Mesh =
  ## Revolved aerodynamic Airbus H145 Fenestron circular shroud duct ring:
  ## Inner throat radius = 0.48 m, outer fairing radius = 0.62 m, width along axis = 0.32 m.
  ## Profile revolves around local Y, then mounted with `rollDeg(-90)` so axis aligns with X.
  const rIn = HeliFenestronInnerR
  const rOut = HeliFenestronOuterR
  const hw = 0.160'f32 # total axial width 0.32 m
  # Closed smooth airfoil-lip duct profile: outer wall UP (+Y) -> top rounded bellmouth ->
  # inner throat DOWN (-Y) -> bottom rounded exit lip -> close!
  let prof: seq[Profile] = @[
    (rOut - 0.012'f32, -hw + 0.008'f32),
    (rOut,             -hw * 0.68'f32),
    (rOut + 0.004'f32,  0.000'f32),
    (rOut,              hw * 0.68'f32),
    (rOut - 0.014'f32,  hw - 0.006'f32),
    (rIn + 0.075'f32,   hw),
    (rIn + 0.032'f32,   hw - 0.008'f32),
    (rIn + 0.008'f32,   hw * 0.68'f32),
    (rIn,               hw * 0.36'f32),
    (rIn,              -hw * 0.36'f32),
    (rIn + 0.008'f32,  -hw * 0.68'f32),
    (rIn + 0.034'f32,  -hw + 0.006'f32),
    (rIn + 0.078'f32,  -hw),
    (rOut - 0.012'f32, -hw + 0.008'f32),
  ]
  revolve(prof, sides = 44)

proc buildFenestronVerticalFin(): Mesh =
  ## Thick airfoil-profiled swept Airbus H145 vertical stabilizer fin rising organically from
  ## the upper arc of the Fenestron shroud (`y = 2.24, z = -6.30..-7.26`) to tip (`z = -7.65, y = 3.25`).
  const spanSegs = 14
  const chordSegs = 22
  result = bodySkin(chordSegs, spanSegs, proc(u, v: float32): Vec3 =
    let isRight = u <= 0.5'f32
    let xc = clamp01(if isRight: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    let y = lerp(2.24'f32, HeliFinTipY, v)
    let zLE = lerp(-6.28'f32, -7.04'f32, v)
    let zTE = lerp(-7.26'f32, HeliFinTipZ, v)
    let z = lerp(zLE, zTE, xc)
    let maxHalfT = lerp(0.156'f32, 0.052'f32, pow(v, 0.82'f32))
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    let xHalf = maxHalfT * (yt / 0.60'f32)
    let x = if isRight: xHalf else: -xHalf
    vec3(x, y, z)
  )
  result = stampVarying(result)

proc buildFenestronFinCap(): Mesh =
  ## Rounded aerodynamic upper tip cap closing the swept vertical fin at `y = 3.25 m`.
  result = bodySkin(20, 4, proc(u, v: float32): Vec3 =
    let isRight = u <= 0.5'f32
    let xc = clamp01(if isRight: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    let z = lerp(-7.04'f32, HeliFinTipZ, xc)
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    let xFull = 0.052'f32 * (yt / 0.60'f32)
    let ang = v * 0.48'f32 * float32(PI)
    let x = (if isRight: 1.0'f32 else: -1.0'f32) * xFull * cos(ang)
    let y = HeliFinTipY + 0.028'f32 * sin(ang)
    vec3(x, y, z)
  )
  result = stampVarying(result)

proc buildFenestronVentralStub(): Mesh =
  ## Sleek lower ventral fin fairing beneath the Fenestron shroud supporting the tail-skid bumper.
  result = bodySkin(16, 6, proc(u, v: float32): Vec3 =
    let isRight = u <= 0.5'f32
    let xc = clamp01(if isRight: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    let y = lerp(1.48'f32, 1.18'f32, v)
    let zLE = lerp(-6.34'f32, -6.58'f32, v)
    let zTE = lerp(-7.14'f32, -7.22'f32, v)
    let z = lerp(zLE, zTE, xc)
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    let xHalf = lerp(0.132'f32, 0.032'f32, v) * (yt / 0.60'f32)
    vec3(if isRight: xHalf else: -xHalf, y, z),
    reverse = true
  )
  result = stampVarying(result)

proc buildHorizStabilizer(): Mesh =
  ## Mid-tailboom airfoil horizontal stabilizer (`z = -4.65 m, y = 1.90 m, span = 2.44 m`).
  result = bodySkin(18, 16, proc(u, v: float32): Vec3 =
    let isUpper = u <= 0.5'f32
    let xc = clamp01(if isUpper: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    let x = lerp(-1.24'f32, 1.24'f32, v)
    let ax = abs(x) / 1.24'f32
    let zLE = -4.40'f32 - 0.10'f32 * ax
    let zTE = -4.90'f32 + 0.04'f32 * ax
    let z = lerp(zLE, zTE, xc)
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    let halfT = lerp(0.050'f32, 0.032'f32, ax) * (yt / 0.60'f32)
    let y = 1.90'f32 + (if isUpper: halfT else: -halfT)
    vec3(x, y, z)
  )
  result = stampVarying(result)

proc buildStabilizerEndplate(side: float32): Mesh =
  ## Sculpted Airbus H145 vertical stabilizer endplate winglet at `x = +/-1.24 m`.
  result = bodySkin(16, 10, proc(u, v: float32): Vec3 =
    let isOut = u <= 0.5'f32
    let xc = clamp01(if isOut: 1.0'f32 - 2.0'f32 * u else: 2.0'f32 * u - 1.0'f32)
    let y = lerp(1.56'f32, 2.22'f32, v)
    let dy = y - 1.90'f32
    # Classic H145 swept tapered winglet outline, canted slightly inward at top
    let zLE = -4.42'f32 - 0.18'f32 * v
    let zTE = -4.92'f32 - 0.06'f32 * v
    let z = lerp(zLE, zTE, xc)
    let yt = 5.0'f32 * (0.2969'f32 * sqrt(max(xc, 1e-5'f32)) -
                        0.1260'f32 * xc - 0.3516'f32 * xc * xc +
                        0.2843'f32 * xc * xc * xc - 0.1015'f32 * xc * xc * xc * xc)
    let xCenter = side * (1.24'f32 - 0.045'f32 * max(0.0'f32, dy))
    let halfT = 0.024'f32 * (yt / 0.60'f32) * (1.0'f32 - 0.35'f32 * abs(2.0'f32 * v - 1.0'f32))
    let xOff = (if isOut: side else: -side) * halfT
    vec3(xCenter + xOff, y, z),
    reverse = (side < 0.0'f32)
  )
  result = stampVarying(result)

proc buildSkidTubeMesh(side: float32): Mesh =
  ## High-clearance tubular steel landing skid with upturned curved front bow.
  ## Built with `sweep` at exact radius `HeliSkidTubeRadius = 0.048 m` so bottom rests
  ## strictly at `y = 0.0000 m` with zero oversized collar overhang!
  let sx = side * HeliSkidTrackHalfX
  let path: Curve = proc(t: float32): Point[Local] =
    if t <= 0.80'f32:
      let u = t / 0.80'f32
      let z = lerp(HeliSkidRearZ, HeliSkidFrontFlatZ, u)
      localPoint(sx, HeliSkidTubeRadius, z)
    else:
      let u = (t - 0.80'f32) / 0.20'f32
      let z = lerp(HeliSkidFrontFlatZ, HeliSkidFrontTipZ, u)
      # Smooth C1 quadratic-cubic upward bow curve
      let y = HeliSkidTubeRadius + 0.29'f32 * (u * u)
      localPoint(sx, y, z)
  sweep(path, HeliSkidTubeRadius, steps = 42, sides = 16)

proc buildExhaustPipeMesh(): Mesh =
  ## Flared twin-turbine jet exhaust nozzle revolved around local `+Y` (`0..0.62 m`).
  let prof: seq[Profile] = @[
    (0.000'f32, 0.000'f32),
    (0.112'f32, 0.000'f32),
    (0.116'f32, 0.160'f32),
    (0.108'f32, 0.440'f32),
    (0.118'f32, 0.600'f32),
    (0.114'f32, 0.620'f32),
    (0.098'f32, 0.618'f32),
    (0.092'f32, 0.380'f32),
    (0.000'f32, 0.360'f32),
  ]
  result = revolve(prof, sides = 24)
  result = stampVarying(result)

proc buildAnnularBlurDisc(rIn, rOut, coneDeg: float32): Mesh =
  ## Thin coned annular motion-blur disc representing spinning 385 RPM rotor blades.
  let coneRad = degRadF(coneDeg)
  let sCone = sin(coneRad)
  let cCone = cos(coneRad)
  bodySkin(48, 4, proc(u, v: float32): Vec3 =
    let ang = Turn * u
    let r = lerp(rIn, rOut, v)
    let dr = max(0.0'f32, r - 0.45'f32)
    vec3(cos(ang) * r * cCone, dr * sCone, -sin(ang) * r * cCone)
  )

proc buildSweptBladeBlurArc(angStartDeg, angEndDeg, rIn, rOut, yLift: float32): Mesh =
  ## Curved motion-blur fan sector trailing behind one main rotor blade across
  ## `[angStartDeg..angEndDeg]` (negative angles trail behind `+X` spinning toward `-Z`).
  ## `varying` stores `(r, uTrail, radialFrac)` for `rotorBlurArcDual` yellow tip-band streaks!
  const angSegs = 8
  const radSegs = 12
  let a0 = degRadF(angStartDeg)
  let a1 = degRadF(angEndDeg)
  result = bodySkin(angSegs, radSegs, proc(u, v: float32): Vec3 =
    let ang = lerp(a0, a1, u)
    let r = lerp(rIn, rOut, v)
    # Slight realistic downward wash trail on far edge of shutter sweep
    let y = yLift - 0.012'f32 * u * v
    vec3(cos(ang) * r, y, -sin(ang) * r)
  )
  result.varying = newSeq[Vec3](result.vertices.len)
  for idx, pt in result.vertices:
    let p = pt.rawVec3
    let r = hypot(p[0], p[2])
    let ang = arctan2(-p[2], p[0])
    let uTrail = clamp01((ang - a0) / (if abs(a1 - a0) > 1e-5'f32: a1 - a0 else: 1.0'f32))
    let rFrac = clamp01((r - rIn) / max(0.01'f32, rOut - rIn))
    result.varying[idx] = vec3(r, uTrail, rFrac)
  result.validate()

proc buildTipVortexWisp(rTip, arcDeg: float32): Mesh =
  ## Delicate helical aerodynamic condensation ribbon trailing off a high-load blade tip
  ## during the steep +13.5 deg flare (spirals slightly downward & outward in rotor wake).
  const steps = 14
  let aEnd = degRadF(-arcDeg)
  let path: Curve = proc(t: float32): Point[Local] =
    let ang = aEnd * t
    let r = rTip + 0.045'f32 * t
    let dropY = -0.14'f32 * t * t + 0.015'f32 * sin(t * 7.5'f32)
    localPoint(cos(ang) * r, dropY, -sin(ang) * r)
  sweep(path, 0.016'f32, steps = steps, sides = 6)

proc buildFenestronBlurStreak(): Mesh =
  ## Swept translucent fan-blade blur arc inside the Fenestron shroud (spinning at 2200 RPM).
  bodySkin(6, 5, proc(u, v: float32): Vec3 =
    let ang = lerp(0.0'f32, degRadF(-34.0'f32), u)
    let r = lerp(0.15'f32, HeliFenestronInnerR - 0.018'f32, v)
    vec3(0.004'f32 * sin(u * float32(PI)), cos(ang) * r, sin(ang) * r)
  )

# ---------------------------------------------------------------------------
# 7. Cached Static Helicopter Geometry (`HeliAssetCache`)
# ---------------------------------------------------------------------------

type
  HeliAssetCache = object
    ready: bool
    # Single-contract fuselage tiled skins & 10 flush trimmed-opening windows
    noseCap: Mesh
    noseTopBrow: Mesh
    noseBellyL, noseBellyR: Mesh
    chinWinL, chinWinR: ApertureResult
    windscreenL, windscreenR: ApertureResult
    cockpitCheekL, cockpitCheekR: Mesh
    cabinRoof: Mesh
    pilotWinL, pilotWinR: ApertureResult
    slideWinL, slideWinR: ApertureResult
    quarterWinL, quarterWinR: ApertureResult
    cabinBellyL, cabinBellyR: Mesh
    rearClamshell: Mesh
    # Fuselage seams & wiper runs
    centerPostMesh: Mesh
    clamshellSeamMesh: Mesh
    doorSeamMeshes: seq[Mesh]
    # Doghouse cowling, exhausts, tailboom & Fenestron
    doghouse: Mesh
    doghouseFrontCap, doghouseRearCap: Mesh
    exhaustPipe: Mesh
    tailboom: Mesh
    horizStab: Mesh
    endplateL, endplateR: Mesh
    fenestronDuct: Mesh
    fenestronFlankFrontR, fenestronFlankFrontL: tuple[flank: Mesh, returnLip: Mesh]
    fenestronFlankTopR, fenestronFlankTopL: tuple[flank: Mesh, returnLip: Mesh]
    fenestronFin: Mesh
    fenestronFinCap: Mesh
    fenestronVentral: Mesh
    fenestronHub: Mesh
    fenestronBlade: Mesh
    # Main rotor static meshes
    rotorShaft: Mesh
    swashplate: Mesh
    rotorCap: Mesh
    mainBlade: Mesh
    blurArcNear: Mesh
    blurArcMid: Mesh
    blurArcFar: Mesh
    tipVortexWisp: Mesh
    fenestronBlurStreak: Mesh
    # Skid & hardware stocks
    skidTubeL, skidTubeR: Mesh
    skidCapSphere: Mesh
    plateStock: Mesh
    fairingStock: Mesh
    cowlStock: Mesh
    casqueStock: Mesh
    flirTurretBall: Mesh
    flirLensMesh: Mesh
    searchlightBody: Mesh
    searchlightLens: Mesh
    strobeDome: Mesh
    strobeBulb: Mesh
    hoistDrum: Mesh
    hoistHookBall: Mesh

var gHeliCache: HeliAssetCache

proc buildSurfaceSeamStrip(pts: seq[Vec3], radius: float32): Mesh =
  let pCopy = pts
  let n = pCopy.len
  let curve: Curve = proc(t: float32): Point[Local] =
    let scaled = clamp01(t) * float32(n - 1)
    let i0 = clamp(int(floor(scaled)), 0, n - 2)
    let f = scaled - float32(i0)
    Point[Local](lerp(pCopy[i0], pCopy[i0 + 1], f))
  sweep(curve, radius, steps = max(8, (n - 1) * 2), sides = 6)

proc ensureHeliAssets() =
  if gHeliCache.ready: return
  const piF = float32(PI)

  # --- 1. Single-Contract Fuselage Partitioning (Zero Gaps, Zero Overlap!) ---
  # Longitudinal bands:
  #   sNose = 0.080 (z = +3.52)
  #   sDash = 0.215 (z = +2.68)  <- windshield base
  #   sRoof = 0.435 (z = +1.26)  <- windshield header / cabin roof start
  #   sPilo = 0.565 (z = +0.43)  <- end of pilot door / start of sliding medical door
  #   sSlid = 0.720 (z = -0.56)  <- end of sliding door window / start of quarter window
  #   sAft  = 0.790 (z = -1.01)  <- rear clamshell door start
  const
    sNose = 0.080'f32
    sDash = 0.215'f32
    sRoof = 0.435'f32
    sPilo = 0.565'f32
    sSlid = 0.720'f32
    sAft  = 0.790'f32

  # (a) Nose Radome Cap (`s in [0.000..0.080]`, full circumference)
  gHeliCache.noseCap = fuselageRegionSkin(0.000'f32, sNose, -piF, piF, 28, 8)

  # (b) Forward Nose Deck & Chin Observation Windows (`s in [0.080..0.215]`)
  gHeliCache.noseTopBrow = fuselageRegionSkin(sNose, sDash, -0.32'f32 * piF, 0.32'f32 * piF, 18, 8)
  gHeliCache.chinWinR = fuselageWindowAperture(
    sNose, sDash, 0.32'f32 * piF, 0.62'f32 * piF,
    uPad0 = 0.14'f32, uPad1 = 0.16'f32, vPad0 = 0.18'f32, vPad1 = 0.14'f32,
    cornerR = 0.34'f32, depthM = 0.042'f32, gasketRadiusM = 0.007'f32, segsU = 8, segsV = 4
  )
  gHeliCache.chinWinL = fuselageWindowAperture(
    sNose, sDash, -0.62'f32 * piF, -0.32'f32 * piF,
    uPad0 = 0.16'f32, uPad1 = 0.14'f32, vPad0 = 0.18'f32, vPad1 = 0.14'f32,
    cornerR = 0.34'f32, depthM = 0.042'f32, gasketRadiusM = 0.007'f32, segsU = 8, segsV = 4
  )
  gHeliCache.noseBellyR = fuselageRegionSkin(sNose, sDash, 0.62'f32 * piF, piF, 12, 8)
  gHeliCache.noseBellyL = fuselageRegionSkin(sNose, sDash, -piF, -0.62'f32 * piF, 12, 8)

  # (c) Panoramic 2-Piece Wrap-Around Cockpit Windscreen (`s in [0.215..0.435]`)
  #     Razor-clean thin A-pillars and center compass pillar along `phi = 0`!
  gHeliCache.windscreenR = fuselageWindowAperture(
    sDash, sRoof, 0.00'f32, 0.46'f32 * piF,
    uPad0 = 0.028'f32, uPad1 = 0.048'f32, vPad0 = 0.045'f32, vPad1 = 0.052'f32,
    cornerR = 0.18'f32, depthM = 0.050'f32, domeM = 0.002'f32, gasketRadiusM = 0.0085'f32,
    segsU = 12, segsV = 6
  )
  gHeliCache.windscreenL = fuselageWindowAperture(
    sDash, sRoof, -0.46'f32 * piF, 0.00'f32,
    uPad0 = 0.048'f32, uPad1 = 0.028'f32, vPad0 = 0.045'f32, vPad1 = 0.052'f32,
    cornerR = 0.18'f32, depthM = 0.050'f32, domeM = 0.002'f32, gasketRadiusM = 0.0085'f32,
    segsU = 12, segsV = 6
  )
  gHeliCache.cockpitCheekR = fuselageRegionSkin(sDash, sRoof, 0.46'f32 * piF, piF, 14, 10)
  gHeliCache.cockpitCheekL = fuselageRegionSkin(sDash, sRoof, -piF, -0.46'f32 * piF, 14, 10)

  # (d) Main Rescue Cabin Roof, 6 Flush Side Windows & Lower Belly (`s in [0.435..0.790]`)
  gHeliCache.cabinRoof = fuselageRegionSkin(sRoof, sAft, -0.26'f32 * piF, 0.26'f32 * piF, 14, 14)

  # Pilot Door Side Windows (`s in [0.435..0.565]`) — sleek generous H145 aviation glazing!
  gHeliCache.pilotWinR = fuselageWindowAperture(
    sRoof, sPilo, 0.26'f32 * piF, 0.56'f32 * piF,
    uPad0 = 0.075'f32, uPad1 = 0.095'f32, vPad0 = 0.075'f32, vPad1 = 0.075'f32,
    cornerR = 0.20'f32, depthM = 0.045'f32, gasketRadiusM = 0.0075'f32, segsU = 8, segsV = 4
  )
  gHeliCache.pilotWinL = fuselageWindowAperture(
    sRoof, sPilo, -0.56'f32 * piF, -0.26'f32 * piF,
    uPad0 = 0.095'f32, uPad1 = 0.075'f32, vPad0 = 0.075'f32, vPad1 = 0.075'f32,
    cornerR = 0.20'f32, depthM = 0.045'f32, gasketRadiusM = 0.0075'f32, segsU = 8, segsV = 4
  )

  # Wide Aft Sliding Medical Door Windows (`s in [0.565..0.720]`)
  gHeliCache.slideWinR = fuselageWindowAperture(
    sPilo, sSlid, 0.26'f32 * piF, 0.56'f32 * piF,
    uPad0 = 0.075'f32, uPad1 = 0.095'f32, vPad0 = 0.068'f32, vPad1 = 0.068'f32,
    cornerR = 0.18'f32, depthM = 0.045'f32, gasketRadiusM = 0.0075'f32, segsU = 10, segsV = 4
  )
  gHeliCache.slideWinL = fuselageWindowAperture(
    sPilo, sSlid, -0.56'f32 * piF, -0.26'f32 * piF,
    uPad0 = 0.095'f32, uPad1 = 0.075'f32, vPad0 = 0.068'f32, vPad1 = 0.068'f32,
    cornerR = 0.18'f32, depthM = 0.045'f32, gasketRadiusM = 0.0075'f32, segsU = 10, segsV = 4
  )

  # Rear Quarter Observation Windows (`s in [0.720..0.790]`)
  gHeliCache.quarterWinR = fuselageWindowAperture(
    sSlid, sAft, 0.26'f32 * piF, 0.56'f32 * piF,
    uPad0 = 0.11'f32, uPad1 = 0.13'f32, vPad0 = 0.11'f32, vPad1 = 0.11'f32,
    cornerR = 0.26'f32, depthM = 0.042'f32, gasketRadiusM = 0.007'f32, segsU = 6, segsV = 3
  )
  gHeliCache.quarterWinL = fuselageWindowAperture(
    sSlid, sAft, -0.56'f32 * piF, -0.26'f32 * piF,
    uPad0 = 0.13'f32, uPad1 = 0.11'f32, vPad0 = 0.11'f32, vPad1 = 0.11'f32,
    cornerR = 0.26'f32, depthM = 0.042'f32, gasketRadiusM = 0.007'f32, segsU = 6, segsV = 3
  )

  gHeliCache.cabinBellyR = fuselageRegionSkin(sRoof, sAft, 0.56'f32 * piF, piF, 14, 14)
  gHeliCache.cabinBellyL = fuselageRegionSkin(sRoof, sAft, -piF, -0.56'f32 * piF, 14, 14)

  # (e) Rear Clamshell Doors & Tailboom Blend (`s in [0.790..1.000]`)
  gHeliCache.rearClamshell = fuselageRegionSkin(sAft, 1.000'f32, -piF, piF, 28, 12)

  # --- 2. Crisp Surface-Locked Windscreen Center Post & 4 mm Recessed Door Shutlines ---
  var postPts: seq[Vec3]
  for k in 0 .. 12:
    let s = lerp(sDash, sRoof, float32(k) / 12.0'f32)
    postPts.add fuselagePt(s, 0.0'f32) + fuselageNormal(s, 0.0'f32) * 0.005'f32
  gHeliCache.centerPostMesh = buildSurfaceSeamStrip(postPts, 0.015'f32)

  var clamPts: seq[Vec3]
  for k in 0 .. 12:
    let s = lerp(0.82'f32, 0.99'f32, float32(k) / 12.0'f32)
    clamPts.add fuselagePt(s, piF) + fuselageNormal(s, piF) * 0.003'f32
  gHeliCache.clamshellSeamMesh = buildSurfaceSeamStrip(clamPts, 0.0045'f32)

  # Pilot door & aft sliding medical door vertical/horizontal 4 mm shutline seams on both sides
  for side in [-1.0'f32, 1.0'f32]:
    for sSeam in [sRoof + 0.004'f32, sPilo, sSlid]:
      var vPts: seq[Vec3]
      for k in 0 .. 10:
        let phi = side * lerp(0.27'f32 * piF, 0.74'f32 * piF, float32(k) / 10.0'f32)
        vPts.add fuselagePt(sSeam, phi) + fuselageNormal(sSeam, phi) * 0.0025'f32
      gHeliCache.doorSeamMeshes.add buildSurfaceSeamStrip(vPts, 0.0040'f32)
    # Lower door sill seam
    var sillPts: seq[Vec3]
    for k in 0 .. 10:
      let s = lerp(sRoof + 0.004'f32, sSlid, float32(k) / 10.0'f32)
      let phi = side * 0.74'f32 * piF
      sillPts.add fuselagePt(s, phi) + fuselageNormal(s, phi) * 0.0025'f32
    gHeliCache.doorSeamMeshes.add buildSurfaceSeamStrip(sillPts, 0.0040'f32)

  # --- 3. Sculpted Doghouse Cowling, Heat-Blued Exhausts, Tailboom & Fenestron ---
  gHeliCache.doghouse = buildDoghouseCowling()
  gHeliCache.doghouseFrontCap = buildDoghouseCap(isFront = true)
  gHeliCache.doghouseRearCap = buildDoghouseCap(isFront = false)
  gHeliCache.exhaustPipe = buildExhaustPipeMesh()
  gHeliCache.tailboom = buildTailboomSkin()
  gHeliCache.horizStab = buildHorizStabilizer()
  gHeliCache.endplateL = buildStabilizerEndplate(-1.0'f32)
  gHeliCache.endplateR = buildStabilizerEndplate(1.0'f32)

  # Fenestron Shroud Ring + `circularArchFlank` seamless side cheeks + Swept Vertical Fin!
  let ductRaw = buildFenestronDuctRing()
  let ductPose = moveBy(0'f32, HeliFenestronY, HeliFenestronZ) * rollDeg(-90'f32)
  gHeliCache.fenestronDuct = stampVarying(ductRaw, ductPose)

  # Seamless `circularArchFlank` cheek fairings nested flush inside the Fenestron shroud width (`x = +/-0.140 m`)
  # so the circular duct blends cleanly into the forward tailboom and upper vertical fin with ZERO step!
  for sideIdx, sx in [-0.136'f32, 0.136'f32]:
    let isLeft = sideIdx == 0
    let archC = vec3(sx, HeliFenestronY, HeliFenestronZ)
    let frontFlank = circularArchFlank(
      archCenter = archC,
      archRadius = 0.565'f32,
      startAngle = degRadF(-38.0'f32),
      endAngle = degRadF(42.0'f32),
      outerCurve = proc(t: float32): Vec3 =
        vec3(sx * lerp(0.88'f32, 0.72'f32, abs(2'f32 * t - 1'f32)),
             lerp(1.66'f32, 2.12'f32, t),
             lerp(-6.14'f32, -6.18'f32, t)),
      returnDepthM = 0.022'f32,
      segsT = 16,
      segsV = 4,
      flipNormal = false
    )
    discard stampVarying(frontFlank.flank)
    discard stampVarying(frontFlank.returnLip)
    let topFlank = circularArchFlank(
      archCenter = archC,
      archRadius = 0.565'f32,
      startAngle = degRadF(42.0'f32),
      endAngle = degRadF(128.0'f32),
      outerCurve = proc(t: float32): Vec3 =
        vec3(sx * 0.80'f32,
             lerp(2.44'f32, 2.48'f32, t),
             lerp(-6.34'f32, -7.24'f32, t)),
      returnDepthM = 0.022'f32,
      segsT = 16,
      segsV = 4,
      flipNormal = false
    )
    discard stampVarying(topFlank.flank)
    discard stampVarying(topFlank.returnLip)
    if isLeft:
      gHeliCache.fenestronFlankFrontL = frontFlank
      gHeliCache.fenestronFlankTopL = topFlank
    else:
      gHeliCache.fenestronFlankFrontR = frontFlank
      gHeliCache.fenestronFlankTopR = topFlank

  gHeliCache.fenestronFin = buildFenestronVerticalFin()
  gHeliCache.fenestronFinCap = buildFenestronFinCap()
  gHeliCache.fenestronVentral = buildFenestronVentralStub()

  # Fenestron central aerodynamic gearbox bullet hub (revolved around local Y, mounted along X)
  gHeliCache.fenestronHub = revolve(@[
    (0.000'f32, -0.155'f32),
    (0.075'f32, -0.145'f32),
    (0.142'f32, -0.095'f32),
    (0.155'f32,  0.000'f32),
    (0.145'f32,  0.095'f32),
    (0.090'f32,  0.148'f32),
    (0.000'f32,  0.165'f32),
  ], sides = 24)
  # Individual Fenestron inner fan blade (r = 0.14..0.465 m along +Y, beveled airfoil profile)
  gHeliCache.fenestronBlade = blockMesh(vec3(0.014'f32, 0.325'f32, 0.068'f32), metres(0.005'f32), segments = 1)

  # --- 4. Main 5-Blade Bearingless Rotor Head & Swept Airfoil Blade ---
  gHeliCache.rotorShaft = revolve(@[
    (0.000'f32, 0.000'f32),
    (0.118'f32, 0.000'f32),
    (0.118'f32, 0.120'f32),
    (0.092'f32, 0.150'f32),
    (0.088'f32, 0.660'f32),
    (0.125'f32, 0.690'f32),
    (0.125'f32, 0.760'f32),
    (0.000'f32, 0.760'f32),
  ], sides = 28)
  gHeliCache.swashplate = revolve(@[
    (0.095'f32, -0.028'f32),
    (0.245'f32, -0.028'f32),
    (0.262'f32, -0.014'f32),
    (0.262'f32,  0.014'f32),
    (0.245'f32,  0.028'f32),
    (0.095'f32,  0.028'f32),
    (0.095'f32, -0.028'f32),
  ], sides = 32)
  gHeliCache.rotorCap = revolve(@[
    (0.000'f32, 0.000'f32),
    (0.310'f32, 0.000'f32),
    (0.305'f32, 0.048'f32),
    (0.255'f32, 0.105'f32),
    (0.165'f32, 0.148'f32),
    (0.072'f32, 0.168'f32),
    (0.000'f32, 0.172'f32),
  ], sides = 32)
  gHeliCache.mainBlade = buildMainRotorBlade()
  gHeliCache.blurArcNear = buildSweptBladeBlurArc(-2.0'f32, -16.5'f32, 0.56'f32, HeliRotorRadius, 0.002'f32)
  gHeliCache.blurArcMid  = buildSweptBladeBlurArc(-15.0'f32, -31.5'f32, 0.62'f32, HeliRotorRadius, -0.002'f32)
  gHeliCache.blurArcFar  = buildSweptBladeBlurArc(-29.5'f32, -47.5'f32, 0.68'f32, HeliRotorRadius, -0.006'f32)
  gHeliCache.tipVortexWisp = buildTipVortexWisp(HeliRotorRadius - 0.04'f32, 34.0'f32)
  gHeliCache.fenestronBlurStreak = buildFenestronBlurStreak()

  # --- 5. Landing Skids, Bearpaws, FLIR, Searchlight & Hoist Stocks ---
  gHeliCache.skidTubeL = buildSkidTubeMesh(-1.0'f32)
  gHeliCache.skidTubeR = buildSkidTubeMesh(1.0'f32)
  gHeliCache.skidCapSphere = ball(HeliSkidTubeRadius, sides = 14, slices = 10)
  gHeliCache.plateStock = assemblyPlate(bevel = 0.055'f32, segments = 1)
  gHeliCache.fairingStock = caseworkMesh(ckFairing)
  gHeliCache.cowlStock = caseworkMesh(ckCowl)
  gHeliCache.casqueStock = caseworkMesh(ckCasque)

  gHeliCache.flirTurretBall = ball(0.155'f32, sides = 22, slices = 14)
  gHeliCache.flirLensMesh = revolve(@[
    (0.000'f32, 0.000'f32), (0.048'f32, 0.000'f32),
    (0.044'f32, 0.012'f32), (0.022'f32, 0.020'f32), (0.000'f32, 0.022'f32),
  ], sides = 18)
  gHeliCache.searchlightBody = revolve(@[
    (0.000'f32, -0.14'f32), (0.075'f32, -0.14'f32), (0.095'f32, -0.06'f32),
    (0.102'f32,  0.09'f32), (0.092'f32,  0.10'f32), (0.000'f32,  0.10'f32),
  ], sides = 20)
  gHeliCache.searchlightLens = revolve(@[
    (0.000'f32, 0.092'f32), (0.088'f32, 0.092'f32),
    (0.070'f32, 0.106'f32), (0.032'f32, 0.114'f32), (0.000'f32, 0.116'f32),
  ], sides = 18)
  gHeliCache.strobeDome = revolve(@[
    (0.042'f32, 0.000'f32), (0.040'f32, 0.036'f32),
    (0.028'f32, 0.056'f32), (0.000'f32, 0.064'f32),
  ], sides = 16)
  gHeliCache.strobeBulb = ball(0.024'f32, sides = 12, slices = 8)
  gHeliCache.hoistDrum = revolve(@[
    (0.000'f32, -0.24'f32), (0.115'f32, -0.24'f32), (0.135'f32, -0.18'f32),
    (0.135'f32,  0.14'f32), (0.118'f32,  0.22'f32), (0.075'f32,  0.27'f32),
    (0.000'f32,  0.28'f32),
  ], sides = 24)
  gHeliCache.hoistHookBall = ball(0.052'f32, sides = 14, slices = 10)

  gHeliCache.ready = true

# ---------------------------------------------------------------------------
# 8. Sub-Assembly Emitters (`heli.fuselage.*`, `heli.cockpit.*`, `heli.rotor.*`,
#    `heli.tail.*`, `heli.skids.*`, `heli.hoist.*`)
# ---------------------------------------------------------------------------

proc emitApertureWindow(
    art: var Sculpture, skinMount, glassMount: Mount, prefix: string,
    ap: ApertureResult, skinFin, frameFin, gasketFin, glassFin: Finish
) =
  for i, sm in ap.skinMeshes:
    art.put(skinMount, prefix & "_skin_" & $i, sm, skinFin)
  for i, rw in ap.returnWalls:
    art.put(glassMount, prefix & "_return_" & $i, rw, frameFin)
  art.put(glassMount, prefix & "_gasket", ap.gasketMesh, gasketFin)
  art.put(glassMount, prefix & "_glass", ap.coverLensMesh, glassFin)

proc emitFuselageAndCowling(art: var Sculpture, bodyMount: Mount, pose: HeliPose, m: HeliMaterials) =
  let fusM = bodyMount.child("heli.fuselage", identityPose())
  let glassM = bodyMount.child("heli.cockpit", identityPose())

  # 1. Single-contract painted fuselage skin + 10 flush trimmed-opening windows
  art.put(fusM, "nose_radome", gHeliCache.noseCap, m.fuselageLivery)
  art.put(fusM, "nose_brow", gHeliCache.noseTopBrow, m.fuselageLivery)
  art.put(fusM, "nose_belly_R", gHeliCache.noseBellyR, m.fuselageLivery)
  art.put(fusM, "nose_belly_L", gHeliCache.noseBellyL, m.fuselageLivery)

  emitApertureWindow(art, fusM, glassM, "chin_R", gHeliCache.chinWinR,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "chin_L", gHeliCache.chinWinL,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)

  emitApertureWindow(art, fusM, glassM, "windscreen_R", gHeliCache.windscreenR,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "windscreen_L", gHeliCache.windscreenL,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  art.put(fusM, "cockpit_cheek_R", gHeliCache.cockpitCheekR, m.fuselageLivery)
  art.put(fusM, "cockpit_cheek_L", gHeliCache.cockpitCheekL, m.fuselageLivery)

  art.put(fusM, "cabin_roof", gHeliCache.cabinRoof, m.fuselageLivery)
  emitApertureWindow(art, fusM, glassM, "pilot_win_R", gHeliCache.pilotWinR,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "pilot_win_L", gHeliCache.pilotWinL,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "slide_win_R", gHeliCache.slideWinR,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "slide_win_L", gHeliCache.slideWinL,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "quarter_win_R", gHeliCache.quarterWinR,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)
  emitApertureWindow(art, fusM, glassM, "quarter_win_L", gHeliCache.quarterWinL,
                     m.fuselageLivery, m.matteCockpit, m.rubberSeal, m.cockpitGlass)

  art.put(fusM, "cabin_belly_R", gHeliCache.cabinBellyR, m.fuselageLivery)
  art.put(fusM, "cabin_belly_L", gHeliCache.cabinBellyL, m.fuselageLivery)
  art.put(fusM, "rear_clamshell", gHeliCache.rearClamshell, m.fuselageLivery)

  # 2. Center compass post, clamshell seam, 4 mm door shutlines, external sliding rails & recessed handles
  art.put(glassM, "center_compass_post", gHeliCache.centerPostMesh, m.slateCarbon)
  art.put(fusM, "clamshell_center_seam", gHeliCache.clamshellSeamMesh, m.rubberSeal)
  for idx, dm in gHeliCache.doorSeamMeshes:
    art.put(fusM, "door_shutline_" & $idx, dm, m.rubberSeal)

  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side > 0'f32: "R" else: "L"
    # External brushed-steel sliding medical door guide track along aft fuselage side
    emitBeam(art, fusM, "slide_rail_" & tag,
             vec3(side * 0.935'f32, 1.38'f32, 0.35'f32),
             vec3(side * 0.905'f32, 1.38'f32, -1.32'f32),
             0.022'f32, 0.030'f32, m.slateCarbon)
    # Recessed black door handles on pilot door & sliding aft door
    art.put(fusM, "pilot_handle_" & tag, gHeliCache.plateStock, m.slateCarbon,
            moveBy(side * 0.922'f32, 1.24'f32, 0.56'f32) * stretch(0.024'f32, 0.042'f32, 0.125'f32))
    art.put(fusM, "slide_handle_" & tag, gHeliCache.plateStock, m.slateCarbon,
            moveBy(side * 0.922'f32, 1.24'f32, 0.28'f32) * stretch(0.024'f32, 0.042'f32, 0.135'f32))
    # Sleek chrome Pitot static probes extending forward from nose cheeks
    emitPipingRun(art, fusM, "pitot_" & tag, @[
      vec3(side * 0.48'f32, 1.18'f32, 3.45'f32),
      vec3(side * 0.56'f32, 1.18'f32, 3.55'f32),
      vec3(side * 0.56'f32, 1.18'f32, 3.88'f32),
    ], radius = 0.008'f32, finish = m.chrome)

  # 3. Twin-Turbine Upper Cowling ("Doghouse"), Recessed Forward Intakes & Heat-Blued Exhausts
  art.put(fusM, "doghouse_cowling", gHeliCache.doghouse, m.fuselageLivery)
  art.put(fusM, "doghouse_front_cap", gHeliCache.doghouseFrontCap, m.fuselageLivery)
  art.put(fusM, "doghouse_rear_cap", gHeliCache.doghouseRearCap, m.fuselageLivery)

  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side > 0'f32: "R" else: "L"
    # Flush-integrated forward turbine air intake throat + titanium FOD screen louvre bank
    art.put(fusM, "intake_bezel_" & tag, gHeliCache.plateStock, m.slateCarbon,
            moveBy(side * 0.34'f32, 2.26'f32, 0.94'f32) * yawDeg(side * -14.0'f32) *
            stretch(0.24'f32, 0.17'f32, 0.14'f32))
    emitLouvreBank(art, fusM, "intake_mesh_" & tag,
                   moveBy(side * 0.35'f32, 2.26'f32, 1.005'f32) * yawDeg(side * -14.0'f32),
                   width = 0.21'f32, height = 0.14'f32, slatCount = 6, slatAngleDeg = 22.0'f32,
                   depth = 0.020'f32, finish = m.titanium)
    # Side cooling oil-cooler louvre grilles nested flush along engine deck flanks
    emitLouvreBank(art, fusM, "cowling_vent_" & tag,
                   moveBy(side * 0.675'f32, 2.34'f32, -0.56'f32) * yawDeg(side * 90.0'f32),
                   width = 0.56'f32, height = 0.16'f32, slatCount = 7, slatAngleDeg = 28.0'f32,
                   depth = 0.018'f32, finish = m.slateCarbon)
    # Twin angled heat-blued titanium jet exhaust pipes nested cleanly into aft engine shoulder
    let exPose = moveBy(side * 0.28'f32, 2.29'f32, -1.36'f32) *
                 yawDeg(side * -16.0'f32) * pitchDeg(-94.0'f32)
    art.put(fusM, "exhaust_pipe_" & tag, gHeliCache.exhaustPipe, m.exhaustFinish, exPose)
    art.put(fusM, "exhaust_collar_" & tag, torus(0.118'f32, 0.014'f32, sides = 20, slices = 8), m.titanium,
            moveBy(side * 0.28'f32, 2.29'f32, -1.42'f32) * yawDeg(side * -16.0'f32) * pitchDeg(-94.0'f32))

  # Top gearbox inspection hatch + oil-cooler circular exhaust vent
  art.put(fusM, "top_hatch", gHeliCache.plateStock, m.slateCarbon,
          moveBy(0'f32, 2.64'f32, -0.68'f32) * stretch(0.56'f32, 0.032'f32, 0.68'f32))
  emitBoltRow(art, fusM, "hatch_bolts_L",
              vec3(-0.24'f32, 2.658'f32, -0.96'f32), vec3(-0.24'f32, 2.658'f32, -0.40'f32),
              vec3(0'f32, 1'f32, 0'f32), count = 5, radius = 0.008'f32, height = 0.006'f32, finish = m.chrome)
  emitBoltRow(art, fusM, "hatch_bolts_R",
              vec3(0.24'f32, 2.658'f32, -0.96'f32), vec3(0.24'f32, 2.658'f32, -0.40'f32),
              vec3(0'f32, 1'f32, 0'f32), count = 5, radius = 0.008'f32, height = 0.006'f32, finish = m.chrome)

  # 4. Iconic Alpine SAR Wire-Strike Cutters (Roof Brow + Under-Chin), FLIR Turret & Searchlight
  # Upper Wire-Strike Protection System (WSPS) cutter on roof brow ahead of rotor mast
  let wsUpM = fusM.child("wire_cutter_upper", moveBy(0'f32, 2.14'f32, 1.36'f32))
  art.put(wsUpM, "base_mount", gHeliCache.plateStock, m.slateCarbon,
          moveBy(0'f32, 0.03'f32, 0.00'f32) * stretch(0.06'f32, 0.06'f32, 0.24'f32))
  emitBeam(art, wsUpM, "deflector_blade", vec3(0'f32, 0.02'f32, 0.08'f32),
           vec3(0'f32, 0.42'f32, -0.14'f32), 0.018'f32, 0.075'f32, m.slateCarbon)
  emitBeam(art, wsUpM, "cutter_throat", vec3(0'f32, 0.04'f32, -0.10'f32),
           vec3(0'f32, 0.34'f32, -0.14'f32), 0.022'f32, 0.040'f32, m.machinedSteel)

  # Lower WSPS chin wire-strike cutter under forward belly
  let wsDnM = fusM.child("wire_cutter_lower", moveBy(0'f32, 0.72'f32, 2.48'f32))
  emitBeam(art, wsDnM, "deflector_blade", vec3(0'f32, 0.02'f32, 0.14'f32),
           vec3(0'f32, -0.26'f32, -0.10'f32), 0.018'f32, 0.062'f32, m.slateCarbon)
  emitBeam(art, wsDnM, "cutter_brace", vec3(0'f32, 0.00'f32, -0.12'f32),
           vec3(0'f32, -0.22'f32, -0.10'f32), 0.020'f32, 0.036'f32, m.machinedSteel)

  # Gimbaled Under-Nose FLIR / EO-IR Thermal Camera Turret (`z = +3.32, y = 0.62`)
  let flirM = fusM.child("flir_turret", moveBy(0'f32, 0.80'f32, 3.24'f32))
  layeredStack(art, flirM, "azimuth_mount", pitchDeg(90'f32),
               radius = 0.115'f32, height = 0.11'f32, boltCount = 8,
               primaryFinish = m.slateCarbon, metalFinish = m.titanium, boltFinish = m.chrome)
  # Twin gimbal yoke arms dropping to spherical sensor turret
  for side in [-1.0'f32, 1.0'f32]:
    emitBeam(art, flirM, "yoke_" & (if side > 0'f32: "R" else: "L"),
             vec3(side * 0.11'f32, -0.09'f32, 0'f32),
             vec3(side * 0.175'f32, -0.23'f32, 0'f32),
             0.032'f32, 0.044'f32, m.slateCarbon)
  let ballPose = moveBy(0'f32, -0.24'f32, 0.02'f32) * pitchDeg(14.0'f32)
  art.put(flirM, "gimbal_sphere", gHeliCache.flirTurretBall, m.slateCarbon, ballPose)
  # Primary thermal germanium optic & secondary HD daylight zoom optic
  art.put(flirM, "optic_bezel_main", cylinderMesh(0.056'f32, 0.032'f32, sides = 18), m.titanium,
          ballPose * moveBy(-0.042'f32, 0.005'f32, 0.140'f32) * pitchDeg(90'f32))
  art.put(flirM, "optic_lens_main", gHeliCache.flirLensMesh, m.opticGlass,
          ballPose * moveBy(-0.042'f32, 0.005'f32, 0.148'f32) * pitchDeg(90'f32))
  art.put(flirM, "optic_bezel_aux", cylinderMesh(0.038'f32, 0.030'f32, sides = 16), m.titanium,
          ballPose * moveBy(0.052'f32, 0.015'f32, 0.140'f32) * pitchDeg(90'f32))
  art.put(flirM, "optic_lens_aux", gHeliCache.flirLensMesh, m.opticGlass,
          ballPose * moveBy(0.052'f32, 0.015'f32, 0.146'f32) * pitchDeg(90'f32) * stretch(0.68'f32, 0.68'f32, 0.68'f32))

  # Recessed Belly Searchlight (TrakkaBeam) aimed forward-downward onto the helipad
  let slM = fusM.child("searchlight", moveBy(-0.32'f32, 0.64'f32, 2.02'f32) * pitchDeg(24.0'f32))
  art.put(slM, "yoke", gHeliCache.plateStock, m.slateCarbon,
          moveBy(0'f32, 0.08'f32, 0'f32) * stretch(0.14'f32, 0.10'f32, 0.10'f32))
  art.put(slM, "housing", gHeliCache.searchlightBody, m.slateCarbon, pitchDeg(90'f32))
  art.put(slM, "searchlight_bulb", cylinderMesh(0.078'f32, 0.016'f32, sides = 16), m.searchlightGlow,
          moveBy(0'f32, 0'f32, 0.086'f32) * pitchDeg(90'f32))
  art.put(slM, "lens_cover", gHeliCache.searchlightLens, m.opticGlass, pitchDeg(90'f32))
  discard pose

proc emitCockpitAndCabinInterior(art: var Sculpture, bodyMount: Mount, m: HeliMaterials) =
  ## Detailed dark cockpit & rescue cabin interior visible behind the flush `tintedGlass(0.58)`
  ## panoramic windscreen, chin windows, and side cabin windows!
  let ckM = bodyMount.child("heli.cockpit", identityPose())

  # 1. Matte-charcoal cabin floor deck, inner side liners, headliner & aft cabin bulkhead
  art.put(ckM, "floor_deck", gHeliCache.plateStock, m.matteCockpit,
          moveBy(0'f32, 0.77'f32, 0.62'f32) * stretch(1.64'f32, 0.05'f32, 3.68'f32))
  art.put(ckM, "aft_bulkhead", gHeliCache.plateStock, m.matteCockpit,
          moveBy(0'f32, 1.44'f32, -1.04'f32) * stretch(1.64'f32, 1.32'f32, 0.06'f32))
  art.put(ckM, "headliner", gHeliCache.plateStock, m.matteCockpit,
          moveBy(0'f32, 2.09'f32, 0.08'f32) * stretch(1.48'f32, 0.04'f32, 2.25'f32))
  for side in [-1.0'f32, 1.0'f32]:
    art.put(ckM, "lower_liner_" & (if side > 0'f32: "R" else: "L"), gHeliCache.plateStock, m.matteCockpit,
            moveBy(side * 0.85'f32, 1.02'f32, 0.35'f32) * stretch(0.04'f32, 0.48'f32, 2.85'f32))

  # 2. Contoured Matte-Charcoal Instrument Glareshield, Helionix MFD Screens & Center Pedestal
  art.put(ckM, "glareshield_hood", gHeliCache.cowlStock, m.matteCockpit,
          moveBy(0'f32, 1.49'f32, 2.48'f32) * pitchDeg(-8.0'f32) * stretch(1.40'f32, 0.14'f32, 0.48'f32))
  art.put(ckM, "instrument_panel", gHeliCache.plateStock, m.slateCarbon,
          moveBy(0'f32, 1.35'f32, 2.38'f32) * pitchDeg(-16.0'f32) * stretch(1.32'f32, 0.34'f32, 0.18'f32))
  # 3 Subtle glowing Helionix glass-cockpit MFD displays (named `mfd_bulb_*` so preflight treats as practical)
  for idx, mx in [-0.36'f32, 0.00'f32, 0.36'f32]:
    art.put(ckM, "mfd_bulb_" & $idx, gHeliCache.plateStock, m.mfdGlow,
            moveBy(mx, 1.37'f32, 2.285'f32) * pitchDeg(-16.0'f32) * stretch(0.24'f32, 0.17'f32, 0.015'f32))
  # Center avionics pedestal console & overhead circuit-breaker panel
  art.put(ckM, "center_pedestal", gHeliCache.plateStock, m.matteCockpit,
          moveBy(0'f32, 1.04'f32, 1.88'f32) * stretch(0.26'f32, 0.52'f32, 0.96'f32))
  art.put(ckM, "overhead_console", gHeliCache.plateStock, m.matteCockpit,
          moveBy(0'f32, 2.02'f32, 1.46'f32) * pitchDeg(14.0'f32) * stretch(0.32'f32, 0.08'f32, 0.46'f32))

  # 3. Dual Sculpted Pilot Seats (Bolsters, Headrests, Red Harnesses) & Cyclic/Collective Controls
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side > 0'f32: "R" else: "L"
    let sx = side * 0.39'f32
    let seatM = ckM.child("pilot_seat_" & tag, moveBy(sx, 0.80'f32, 1.56'f32))
    # Pedestal frame, contoured seat pan, raked backrest & curved headrest
    art.put(seatM, "frame", gHeliCache.plateStock, m.slateCarbon,
            moveBy(0'f32, 0.12'f32, 0'f32) * stretch(0.38'f32, 0.24'f32, 0.42'f32))
    art.put(seatM, "cushion", gHeliCache.plateStock, m.seatFabric,
            moveBy(0'f32, 0.28'f32, 0.04'f32) * pitchDeg(-5.0'f32) * stretch(0.44'f32, 0.10'f32, 0.46'f32))
    art.put(seatM, "backrest", gHeliCache.fairingStock, m.seatFabric,
            moveBy(0'f32, 0.64'f32, -0.18'f32) * pitchDeg(-11.0'f32) * stretch(0.44'f32, 0.66'f32, 0.12'f32))
    art.put(seatM, "headrest", gHeliCache.casqueStock, m.seatFabric,
            moveBy(0'f32, 1.03'f32, -0.23'f32) * pitchDeg(-6.0'f32) * stretch(0.24'f32, 0.19'f32, 0.11'f32))
    # Dual red rescue 4-point shoulder harness straps
    for hSide in [-1.0'f32, 1.0'f32]:
      art.put(seatM, "harness_" & (if hSide > 0'f32: "R" else: "L"), gHeliCache.plateStock, m.harnessRed,
              moveBy(hSide * 0.11'f32, 0.66'f32, -0.11'f32) * pitchDeg(-11.0'f32) *
              stretch(0.045'f32, 0.56'f32, 0.018'f32))
    # Curved cyclic control stick & left-hand collective pitch lever
    emitPipingRun(art, ckM, "cyclic_" & tag, @[
      vec3(sx, 0.80'f32, 1.98'f32),
      vec3(sx, 1.02'f32, 1.95'f32),
      vec3(sx, 1.24'f32, 1.84'f32),
    ], radius = 0.016'f32, finish = m.slateCarbon)
    emitPipingRun(art, ckM, "collective_" & tag, @[
      vec3(sx - 0.24'f32, 0.84'f32, 1.50'f32),
      vec3(sx - 0.24'f32, 1.04'f32, 1.82'f32),
    ], radius = 0.018'f32, finish = m.slateCarbon)

  # 4. Aft Medical Rescue Cabin Stretcher Deck, Medical Rack & Dark Cabin Divider (eliminates empty see-through)
  art.put(ckM, "med_stretcher_base", gHeliCache.plateStock, m.titanium,
          moveBy(-0.26'f32, 1.04'f32, -0.18'f32) * stretch(0.62'f32, 0.06'f32, 1.72'f32))
  art.put(ckM, "med_stretcher_pad", gHeliCache.plateStock, m.rescueRed,
          moveBy(-0.26'f32, 1.11'f32, -0.18'f32) * stretch(0.58'f32, 0.08'f32, 1.66'f32))
  art.put(ckM, "med_equip_rack", gHeliCache.plateStock, m.matteCockpit,
          moveBy(-0.34'f32, 1.56'f32, -0.78'f32) * stretch(0.56'f32, 0.88'f32, 0.36'f32))
  art.put(ckM, "med_seat_aft", gHeliCache.fairingStock, m.seatFabric,
          moveBy(0.44'f32, 1.28'f32, -0.52'f32) * stretch(0.42'f32, 0.62'f32, 0.14'f32))
  art.put(ckM, "cockpit_b_pillar_L", gHeliCache.plateStock, m.matteCockpit,
          moveBy(-0.76'f32, 1.50'f32, 0.68'f32) * stretch(0.08'f32, 1.18'f32, 0.14'f32))
  art.put(ckM, "cockpit_b_pillar_R", gHeliCache.plateStock, m.matteCockpit,
          moveBy( 0.76'f32, 1.50'f32, 0.68'f32) * stretch(0.08'f32, 1.18'f32, 0.14'f32))

  # 5. External Dual Articulated Windshield Wipers following exact `fuselagePt` surface
  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side > 0'f32: "R" else: "L"
    let p0 = fuselagePt(0.220'f32, side * 0.08'f32) + fuselageNormal(0.220'f32, side * 0.08'f32) * 0.015'f32
    let p1 = fuselagePt(0.295'f32, side * 0.22'f32) + fuselageNormal(0.295'f32, side * 0.22'f32) * 0.018'f32
    let p2 = fuselagePt(0.365'f32, side * 0.34'f32) + fuselageNormal(0.365'f32, side * 0.34'f32) * 0.016'f32
    emitPipingRun(art, ckM, "wiper_" & tag, @[p0, p1, p2], radius = 0.0085'f32, finish = m.slateCarbon)

proc emitMainRotorSystem(art: var Sculpture, bodyMount: Mount, pose: HeliPose, m: HeliMaterials) =
  ## Detailed 5-blade bearingless Airbus H145 main rotor head (`z = +0.15 m, y = 3.38 m`),
  ## titanium mast, swashplates, hydraulic servo pushrods, 5 pitch links, elastomeric cuffs,
  ## 5 coned NACA-23012 swept blades (10.8 m diameter) & aerodynamic motion-blur disc.
  let rotBaseM = bodyMount.child("heli.rotor", moveBy(0'f32, 2.62'f32, HeliRotorHubZ))

  # 1. Stationary Gearbox Mast Collar, Titanium Rotor Shaft & Stationary Swashplate
  layeredStack(art, rotBaseM, "mast_collar", pitchDeg(-90'f32),
               radius = 0.24'f32, height = 0.12'f32, boltCount = 12,
               primaryFinish = m.slateCarbon, metalFinish = m.titanium, boltFinish = m.chrome)
  art.put(rotBaseM, "main_shaft", gHeliCache.rotorShaft, m.titanium)
  art.put(rotBaseM, "swash_stationary", gHeliCache.swashplate, m.machinedSteel,
          moveBy(0'f32, 0.34'f32, 0'f32))

  # 3 Vertical Hydraulic Servo Actuators driving stationary swashplate from gearbox deck
  for k in 0 ..< 3:
    let a = degRadF(float32(k) * 120.0'f32 + 30.0'f32)
    let rAct = 0.215'f32
    hydraulicRam(
      art, rotBaseM, "servo_" & $k,
      vec3(cos(a) * rAct, 0.06'f32, sin(a) * rAct),
      vec3(cos(a) * rAct, 0.32'f32, sin(a) * rAct),
      boreRadius = 0.024'f32, rodRadius = 0.013'f32, glandCount = 2,
      barrelFinish = m.slateCarbon, chromeFinish = m.chrome, glandFinish = m.brass
    )

  # 2. Rotating Rotor Hub Assembly (spinning continuously at `pose.rotorAngleDeg`)
  let spinM = rotBaseM.child("hub_spin", yawDeg(pose.rotorAngleDeg))
  art.put(spinM, "swash_rotating", gHeliCache.swashplate, m.titanium,
          moveBy(0'f32, 0.41'f32, 0'f32))
  # Articulated dual rotating scissor drive links coupling main shaft to rotating swashplate
  for scSide in [-1.0'f32, 1.0'f32]:
    let sTag = if scSide > 0'f32: "R" else: "L"
    emitBeam(art, spinM, "scissor_up_" & sTag,
             vec3(scSide * 0.11'f32, 0.64'f32, 0'f32),
             vec3(scSide * 0.25'f32, 0.54'f32, 0.04'f32),
             0.022'f32, 0.028'f32, m.titanium)
    emitBeam(art, spinM, "scissor_lo_" & sTag,
             vec3(scSide * 0.25'f32, 0.54'f32, 0.04'f32),
             vec3(scSide * 0.22'f32, 0.42'f32, 0'f32),
             0.022'f32, 0.028'f32, m.titanium)
  # Sleek aerodynamic composite hub cap (`y = 2.62 + 0.76 = 3.38 m`!)
  art.put(spinM, "hub_cap", gHeliCache.rotorCap, m.slateCarbon,
          moveBy(0'f32, 0.76'f32, 0'f32))
  emitBoltRing(art, spinM, "hub_cap_bolts",
               center = vec3(0'f32, 0.775'f32, 0'f32), normal = vec3(0'f32, 1'f32, 0'f32),
               ringRadius = 0.25'f32, count = 10, boltRadius = 0.010'f32, boltHeight = 0.008'f32,
               finish = m.chrome)

  # 5 Bearingless Composite Flexbeam Cuffs, Pitch-Control Links, Dampers & Coned Swept Airfoil Blades
  let coneDeg = clamp(pose.bladeConeDeg, 0.0'f32, 10.0'f32)
  for bIdx in 0 ..< 5:
    let azDeg = float32(bIdx) * 72.0'f32
    let armM = spinM.child("blade_" & $bIdx, yawDeg(azDeg))
    # Pitch-control link rising from rotating swashplate up to blade pitch horn
    emitBeam(art, armM, "pitch_link",
             vec3(0.22'f32, 0.42'f32, 0.095'f32),
             vec3(0.32'f32, 0.72'f32, 0.095'f32),
             0.020'f32, 0.020'f32, m.chrome)
    emitBeam(art, armM, "pitch_horn",
             vec3(0.32'f32, 0.73'f32, 0.095'f32),
             vec3(0.36'f32, 0.75'f32, 0.010'f32),
             0.024'f32, 0.026'f32, m.titanium)
    # Elastomeric composite blade root cuff (`ckFairing`) + twin titanium retention pins
    let conePose = moveBy(0.22'f32, 0.75'f32, 0'f32) * rollDeg(coneDeg) * moveBy(-0.22'f32, 0'f32, 0'f32)
    art.put(armM, "root_cuff", gHeliCache.fairingStock, m.slateCarbon,
            conePose * moveBy(0.48'f32, 0.0'f32, 0'f32) * stretch(0.56'f32, 0.072'f32, 0.23'f32))
    art.put(armM, "pin_fwd", cylinderMesh(0.016'f32, 0.088'f32, sides = 12), m.chrome,
            conePose * moveBy(0.58'f32, 0.0'f32, 0.055'f32))
    art.put(armM, "pin_aft", cylinderMesh(0.016'f32, 0.088'f32, sides = 12), m.chrome,
            conePose * moveBy(0.58'f32, 0.0'f32, -0.055'f32))
    # Swept NACA-23012 composite main rotor blade (`r = 0.52..5.40 m`)
    art.put(armM, "airfoil", gHeliCache.mainBlade, m.bladeFinish, conePose)
    # 3 layered swept shutter-blur arcs trailing behind each 385 RPM blade (with curved yellow tip streaks!)
    if pose.rotorBlur > 0.08'f32:
      art.put(armM, "blur_near", gHeliCache.blurArcNear, m.bladeBlurNear, conePose)
      art.put(armM, "blur_mid", gHeliCache.blurArcMid, m.bladeBlurMid, conePose)
      art.put(armM, "blur_far", gHeliCache.blurArcFar, m.bladeBlurFar, conePose)
    # Faint aerodynamic blade-tip condensation ribbon during high-load +13.5 deg flare!
    if pose.tipVortexPower > 0.06'f32:
      art.put(armM, "tip_vortex", gHeliCache.tipVortexWisp, m.tipVortexWisp, conePose)

  # 3. Subtle Semi-Transparent Base Swept Rotor Disc catching sunlight (`alpha ~ 0.065`)
  if pose.rotorBlur > 0.05'f32:
    let discMesh = buildAnnularBlurDisc(0.72'f32, HeliRotorRadius, coneDeg)
    art.put(rotBaseM, "motion_blur_disc", discMesh, m.bladeBlurDisc,
            moveBy(0'f32, 0.755'f32, 0'f32))

proc emitTailboomAndFenestron(art: var Sculpture, bodyMount: Mount, pose: HeliPose, m: HeliMaterials) =
  ## Tapered oval tailboom, mid-boom horizontal stabilizer + endplate winglets,
  ## Airbus H145 signature Fenestron shrouded tail rotor (duct + arch flanks + swept fin +
  ## 10 asymmetrically-spaced inner fan blades + curved tail skid bumper) & antennas/strobes.
  let tailM = bodyMount.child("heli.tail", identityPose())

  # 1. Tapered Oval Tailboom, Mid-Boom Horizontal Stabilizer & Sculpted Endplate Winglets
  art.put(tailM, "tailboom", gHeliCache.tailboom, m.fuselageLivery)
  art.put(tailM, "horiz_stab", gHeliCache.horizStab, m.fuselageLivery)
  art.put(tailM, "endplate_L", gHeliCache.endplateL, m.rescueRed)
  art.put(tailM, "endplate_R", gHeliCache.endplateR, m.rescueRed)

  # Port (Red) & Starboard (Green) LED Aviation Navigation Light Pods on Endplate Tips
  art.put(tailM, "nav_pod_L", gHeliCache.plateStock, m.slateCarbon,
          moveBy(-1.26'f32, 1.90'f32, -4.55'f32) * stretch(0.05'f32, 0.05'f32, 0.12'f32))
  art.put(tailM, "nav_bulb_L", ball(0.022'f32, sides = 10, slices = 8), m.navRedGlow,
          moveBy(-1.28'f32, 1.90'f32, -4.49'f32))
  art.put(tailM, "nav_pod_R", gHeliCache.plateStock, m.slateCarbon,
          moveBy(1.26'f32, 1.90'f32, -4.55'f32) * stretch(0.05'f32, 0.05'f32, 0.12'f32))
  art.put(tailM, "nav_bulb_R", ball(0.022'f32, sides = 10, slices = 8), m.navGreenGlow,
          moveBy(1.28'f32, 1.90'f32, -4.49'f32))

  # 2. Signature Airbus H145 Fenestron Shrouded Tail Rotor + Swept Airfoil Vertical Fin
  let ductPose = moveBy(0'f32, HeliFenestronY, HeliFenestronZ) * rollDeg(-90'f32)
  art.put(tailM, "fenestron_duct", gHeliCache.fenestronDuct, m.fuselageLivery, ductPose)
  art.put(tailM, "fenestron_cheek_fwd_R", gHeliCache.fenestronFlankFrontR.flank, m.fuselageLivery)
  art.put(tailM, "fenestron_cheek_fwd_L", gHeliCache.fenestronFlankFrontL.flank, m.fuselageLivery)
  art.put(tailM, "fenestron_cheek_top_R", gHeliCache.fenestronFlankTopR.flank, m.fuselageLivery)
  art.put(tailM, "fenestron_cheek_top_L", gHeliCache.fenestronFlankTopL.flank, m.fuselageLivery)
  art.put(tailM, "vertical_fin", gHeliCache.fenestronFin, m.fuselageLivery)
  art.put(tailM, "vertical_fin_cap", gHeliCache.fenestronFinCap, m.alpineWhite)
  art.put(tailM, "ventral_stub", gHeliCache.fenestronVentral, m.fuselageLivery)

  # 3. Fenestron Inner Gearbox Hub, 3 Stator Vanes & 10 Asymmetrically-Spaced Composite Blades
  let fenM = tailM.child("fenestron_core", moveBy(0'f32, HeliFenestronY, HeliFenestronZ))
  art.put(fenM, "gear_hub", gHeliCache.fenestronHub, m.slateCarbon, rollDeg(-90'f32))
  # 3 structural stator vanes on port (-X) exit side supporting central gearbox hub
  for sIdx in 0 ..< 3:
    let sa = degRadF(float32(sIdx) * 120.0'f32 + 15.0'f32)
    emitBeam(art, fenM, "stator_" & $sIdx,
             vec3(-0.085'f32, sin(sa) * 0.13'f32, cos(sa) * 0.13'f32),
             vec3(-0.095'f32, sin(sa) * 0.48'f32, cos(sa) * 0.48'f32),
             0.022'f32, 0.042'f32, m.slateCarbon)

  # 10 asymmetrically-spaced inner fan blades (authentic H145 acoustic phase modulation!)
  const fenAngles = [0.0'f32, 32.0'f32, 68.0'f32, 108.0'f32, 142.0'f32,
                     180.0'f32, 212.0'f32, 248.0'f32, 288.0'f32, 322.0'f32]
  let fanSpinM = fenM.child("fan_spin", moveBy(0.035'f32, 0'f32, 0'f32) * pitchDeg(pose.tailRotorAngleDeg))
  for fIdx, angDeg in fenAngles:
    let bPose = pitchDeg(angDeg) * moveBy(0'f32, 0.305'f32, 0'f32) * yawDeg(26.0'f32)
    art.put(fanSpinM, "fan_blade_" & $fIdx, gHeliCache.fenestronBlade, m.titanium, bPose)

  if pose.rotorBlur > 0.05'f32:
    let tailDisc = cylinderMesh(HeliFenestronInnerR - 0.015'f32, 0.010'f32, sides = 28)
    art.put(fenM, "fan_blur_disc", tailDisc, m.tailBlurDisc,
            moveBy(0.035'f32, 0'f32, 0'f32) * rollDeg(-90'f32))
    # Rotating swept Fenestron fan-blade motion streaks (5 interleaved arcs spinning at 2200 RPM)
    for fArc in 0 ..< 5:
      art.put(fanSpinM, "fan_blur_arc_" & $fArc, gHeliCache.fenestronBlurStreak, m.tailBlurStreak,
              pitchDeg(float32(fArc) * 72.0'f32 + 8.0'f32))

  # 4. Curved Steel Tail-Skid Bumper Bow underneath the Fenestron
  emitPipingRun(art, tailM, "tail_skid_bumper", @[
    vec3(0'f32, 1.24'f32, -6.58'f32),
    vec3(0'f32, 1.04'f32, -6.88'f32),
    vec3(0'f32, 1.07'f32, -7.24'f32),
    vec3(0'f32, 1.25'f32, -7.20'f32),
  ], radius = 0.018'f32, finish = m.chrome)

  # 5. Top Anti-Collision Red Strobe Beacon (Fin Tip + Mid-Tailboom) & VHF Blade Antennas
  let strobeM = tailM.child("fin_strobe", moveBy(0'f32, HeliFinTipY + 0.025'f32, -7.32'f32))
  art.put(strobeM, "housing", cylinderMesh(0.046'f32, 0.028'f32, sides = 16), m.slateCarbon)
  art.put(strobeM, "lens_dome", gHeliCache.strobeDome, m.opticGlass, moveBy(0'f32, 0.010'f32, 0'f32))
  art.put(strobeM, "strobe_bulb", gHeliCache.strobeBulb, m.strobeGlow, moveBy(0'f32, 0.036'f32, 0'f32))

  # Mid-boom dorsal VHF blade antenna & ventral UHF/transponder blade antenna
  emitBeam(art, tailM, "vhf_blade_top",
           vec3(0'f32, 2.11'f32, -3.55'f32), vec3(0'f32, 2.52'f32, -3.72'f32),
           0.014'f32, 0.068'f32, m.alpineWhite)
  emitBeam(art, tailM, "vhf_blade_bot",
           vec3(0'f32, 1.65'f32, -3.28'f32), vec3(0'f32, 1.32'f32, -3.44'f32),
           0.014'f32, 0.058'f32, m.slateCarbon)

proc emitLandingSkidsAndBearpaws(art: var Sculpture, heliMount: Mount, pose: HeliPose, m: HeliMaterials) =
  ## High-clearance tubular landing skids (track width 2.36 m, bottom strictly at y = 0.000 m),
  ## live flexing aerodynamic cross-tubes joining the belly, boarding steps & wide rear alpine snow bearpaws!
  let skidM = heliMount.child("heli.skids", identityPose())
  let flexY = clamp(pose.skidFlexM, 0.0'f32, 0.045'f32)
  # Under touchdown weight transfer, skids stay planted at y = 0.000 m and splay outward (~18.5 mm at peak flex)!
  let splayX = flexY * 0.58'f32
  let bellyDropY = -flexY

  for side in [-1.0'f32, 1.0'f32]:
    let tag = if side > 0'f32: "R" else: "L"
    let sx = side * (HeliSkidTrackHalfX + splayX)
    let tubeMesh = if side > 0'f32: gHeliCache.skidTubeR else: gHeliCache.skidTubeL
    art.put(skidM, "skid_tube_" & tag, tubeMesh, m.slateCarbon, moveBy(side * splayX, 0'f32, 0'f32))
    # Smooth hemispherical end-caps (radius == HeliSkidTubeRadius so minY stays exact 0.000 m!)
    art.put(skidM, "skid_cap_aft_" & tag, gHeliCache.skidCapSphere, m.titanium,
            moveBy(sx, HeliSkidTubeRadius, HeliSkidRearZ))
    art.put(skidM, "skid_cap_fwd_" & tag, gHeliCache.skidCapSphere, m.titanium,
            moveBy(sx, HeliSkidTubeRadius + 0.29'f32, HeliSkidFrontTipZ))

    # Boarding step bar along cabin side between front & rear cross-tubes
    emitPipingRun(art, skidM, "boarding_step_" & tag, @[
      vec3(sx, 0.08'f32, 1.05'f32),
      vec3(sx + side * 0.09'f32, 0.34'f32, 0.96'f32),
      vec3(sx + side * 0.09'f32, 0.34'f32, -0.42'f32),
      vec3(sx, 0.08'f32, -0.52'f32),
    ], radius = 0.017'f32, finish = m.titanium)

    # Wide Rear Alpine Snow Bearpaw (`assemblyPlate` + stiffener ribs + bolted saddle clamps!)
    # Seated at bottom y = +0.004 m so tubular skids take exact y = 0.000 m concrete contact!
    let bpZ = -1.12'f32
    let bpThick = 0.024'f32
    let bpCY = 0.004'f32 + bpThick * 0.5'f32
    art.put(skidM, "bearpaw_plate_" & tag, gHeliCache.plateStock, m.slateCarbon,
            moveBy(sx, bpCY, bpZ) * stretch(0.44'f32, bpThick, 0.56'f32))
    # Stainless reinforcement stiffener bars across top of bearpaw
    emitRibArray(art, skidM, "bearpaw_ribs_" & tag,
                 moveBy(sx, bpCY + bpThick * 0.5'f32, bpZ) * pitchDeg(-90'f32),
                 span = 0.36'f32, height = 0.48'f32, ribCount = 3,
                 thickness = 0.022'f32, depth = 0.018'f32, finish = m.titanium)
    # Bolted twin clamp collars locking the bearpaw onto the skid tube
    for cIdx, cz in [bpZ - 0.16'f32, bpZ + 0.16'f32]:
      art.put(skidM, "bearpaw_clamp_" & tag & "_" & $cIdx, gHeliCache.plateStock, m.titanium,
              moveBy(sx, HeliSkidTubeRadius + 0.022'f32, cz) * stretch(0.14'f32, 0.068'f32, 0.075'f32))
    emitBoltRow(art, skidM, "bearpaw_bolts_out_" & tag,
                vec3(sx + side * 0.16'f32, bpCY + bpThick * 0.5'f32, bpZ - 0.22'f32),
                vec3(sx + side * 0.16'f32, bpCY + bpThick * 0.5'f32, bpZ + 0.22'f32),
                vec3(0'f32, 1'f32, 0'f32), count = 4, radius = 0.009'f32, height = 0.008'f32, finish = m.chrome)
    emitBoltRow(art, skidM, "bearpaw_bolts_in_" & tag,
                vec3(sx - side * 0.16'f32, bpCY + bpThick * 0.5'f32, bpZ - 0.22'f32),
                vec3(sx - side * 0.16'f32, bpCY + bpThick * 0.5'f32, bpZ + 0.22'f32),
                vec3(0'f32, 1'f32, 0'f32), count = 4, radius = 0.009'f32, height = 0.008'f32, finish = m.chrome)

  # Dual Swept Aerodynamic Arched Cross-Tubes connecting planted skids cleanly up into fuselage belly!
  for cIdx, zCross in [1.14'f32, -0.82'f32]:
    let tag = if cIdx == 0: "fwd" else: "aft"
    let zBelly = zCross + (if cIdx == 0: 0.14'f32 else: 0.10'f32)
    let xTrack = HeliSkidTrackHalfX + splayX
    emitPipingRun(art, skidM, "crosstube_" & tag, @[
      vec3(-xTrack, HeliSkidTubeRadius + 0.032'f32, zCross),
      vec3(-xTrack * 0.86'f32, 0.44'f32 + bellyDropY * 0.6'f32, lerp(zCross, zBelly, 0.45'f32)),
      vec3(-0.62'f32, 0.76'f32 + bellyDropY, zBelly),
      vec3( 0.62'f32, 0.76'f32 + bellyDropY, zBelly),
      vec3( xTrack * 0.86'f32, 0.44'f32 + bellyDropY * 0.6'f32, lerp(zCross, zBelly, 0.45'f32)),
      vec3( xTrack, HeliSkidTubeRadius + 0.032'f32, zCross),
    ], radius = 0.040'f32, finish = m.slateCarbon)
    # Aerodynamic rubber saddle fairings where each cross-tube enters the cabin belly
    for side in [-1.0'f32, 1.0'f32]:
      let sTag = if side > 0'f32: "R" else: "L"
      art.put(skidM, "belly_saddle_" & tag & "_" & sTag, gHeliCache.fairingStock, m.rubberSeal,
              moveBy(side * 0.68'f32, 0.75'f32 + bellyDropY, zBelly) *
              stretch(0.18'f32, 0.10'f32, 0.24'f32))

proc emitRescueHoistWinch(art: var Sculpture, bodyMount: Mount, m: HeliMaterials) =
  ## Starboard (`+X`) external alpine rescue hoist winch mounted cleanly above the aft sliding
  ## medical door (`x = +0.92..+1.34 m, y = 2.04 m, z = +0.02 m`).
  let hoistM = bodyMount.child("heli.hoist", identityPose())

  # Structural upper roof hardpoint plate + diagonal boom + damped hydraulic positioning ram
  art.put(hoistM, "roof_bracket", gHeliCache.plateStock, m.slateCarbon,
          moveBy(0.84'f32, 2.08'f32, 0.02'f32) * stretch(0.18'f32, 0.08'f32, 0.48'f32))
  emitBeam(art, hoistM, "boom_fwd",
           vec3(0.86'f32, 2.10'f32, 0.22'f32), vec3(1.26'f32, 2.06'f32, 0.14'f32),
           0.044'f32, 0.052'f32, m.titanium)
  emitBeam(art, hoistM, "boom_aft",
           vec3(0.86'f32, 2.10'f32, -0.18'f32), vec3(1.26'f32, 2.06'f32, -0.10'f32),
           0.044'f32, 0.052'f32, m.titanium)
  hydraulicRam(
    art, hoistM, "brace_ram",
    vec3(0.90'f32, 1.88'f32, 0.02'f32),
    vec3(1.22'f32, 2.02'f32, 0.02'f32),
    boreRadius = 0.022'f32, rodRadius = 0.012'f32, glandCount = 2,
    barrelFinish = m.slateCarbon, chromeFinish = m.chrome, glandFinish = m.brass
  )

  # Goodrich-style cylindrical rescue hoist motor/cable-drum housing + bolted end flange
  let podPose = moveBy(1.28'f32, 2.05'f32, 0.02'f32) * pitchDeg(90'f32)
  art.put(hoistM, "winch_pod", gHeliCache.hoistDrum, m.rescueRed, podPose)
  layeredStack(art, hoistM, "drum_flange",
               moveBy(1.28'f32, 2.05'f32, -0.22'f32) * yawDeg(180'f32),
               radius = 0.118'f32, height = 0.055'f32, boltCount = 8,
               primaryFinish = m.slateCarbon, metalFinish = m.titanium, boltFinish = m.chrome)
  # Lower cable guide funnel, short steel cable drop, yellow-black safety bumper ball & forged hook
  art.put(hoistM, "cable_guide", cylinderMesh(0.036'f32, 0.08'f32, sides = 14), m.titanium,
          moveBy(1.28'f32, 1.89'f32, 0.10'f32))
  art.put(hoistM, "steel_cable", cylinderMesh(0.0055'f32, 0.22'f32, sides = 8), m.chrome,
          moveBy(1.28'f32, 1.76'f32, 0.10'f32))
  art.put(hoistM, "bumper_ball", gHeliCache.hoistHookBall, m.safetyYellow,
          moveBy(1.28'f32, 1.67'f32, 0.10'f32))
  art.put(hoistM, "bumper_band", torus(0.053'f32, 0.009'f32, sides = 18, slices = 8), m.slateCarbon,
          moveBy(1.28'f32, 1.67'f32, 0.10'f32))
  emitPipingRun(art, hoistM, "rescue_hook", @[
    vec3(1.28'f32, 1.62'f32, 0.10'f32),
    vec3(1.28'f32, 1.54'f32, 0.10'f32),
    vec3(1.28'f32, 1.49'f32, 0.145'f32),
    vec3(1.28'f32, 1.53'f32, 0.175'f32),
  ], radius = 0.011'f32, finish = m.chrome)

# ---------------------------------------------------------------------------
# 9. Public Helicopter Emission Entry Point (`emitRescueHeli`)
# ---------------------------------------------------------------------------

proc emitRescueHeli*(art: var Sculpture, pose: HeliPose, timeSec = 0.0'f32) =
  ## Emit the complete Airbus H145 (BK117 D-3) Alpine SAR helicopter at `pose`.
  ## Semantic prefixes: `heli.fuselage.*`, `heli.cockpit.*`, `heli.rotor.*`,
  ## `heli.tail.*`, `heli.skids.*`, `heli.hoist.*`.
  discard timeSec
  ensureHeliAssets()
  let mats = buildHeliMaterials(pose)
  let rootPose = heliWorldPose(pose)
  let heliMount = root().child("heli", rootPose)
  # Upper airframe settles slightly downward on tubular landing skids during touchdown flex!
  let bodyMount = heliMount.child("airframe", moveBy(0'f32, -clamp(pose.skidFlexM, 0'f32, 0.045'f32), 0'f32))

  art.emitFuselageAndCowling(bodyMount, pose, mats)
  art.emitCockpitAndCabinInterior(bodyMount, mats)
  art.emitMainRotorSystem(bodyMount, pose, mats)
  art.emitTailboomAndFenestron(bodyMount, pose, mats)
  art.emitLandingSkidsAndBearpaws(heliMount, pose, mats)
  art.emitRescueHoistWinch(bodyMount, mats)

# ---------------------------------------------------------------------------
# 10. Genuine 4-Phase Aerodynamic Approach, Flare & Landing Kinematics
# ---------------------------------------------------------------------------

proc evalHeliPosAt(tIn: float32): Vec3 =
  ## Smooth C2-continuous 3D trajectory of exact skid-bottom datum (`y == 0.0` at touchdown/idle):
  ## - 0.00..2.10 s: Alpine valley approach `(-11.5, +4.4, -8.5) -> (-0.34, +0.92, -0.25)`
  ##                 decelerating smoothly from ~8.5 m/s -> ~1.0 m/s under nose-up aerodynamic flare
  ## - 2.10..3.35 s: Ground-effect cushion hover & descent `-> (0.0, 0.0, 0.0)`
  ## - 3.35..6.00 s: Locked strictly at `(0.0, 0.0, 0.0)` (0.000 m horizontal drift!)
  let t = clamp(tIn, 0.0'f32, 6.0'f32)
  if t <= 2.10'f32:
    let u = t / 2.10'f32
    # Approach track length = hypot(11.5, 8.5) = 14.30 m; at u=0 speed ~ 8.5 m/s -> slope ~ 17.85 m/unit-u
    # Hermite along path parameter s in [0..1] gives exact smooth deceleration 8.5 m/s -> 1.0 m/s!
    let sTrack = hermite1(0.0'f32, 1.0'f32, 1.32'f32, 0.14'f32, u)
    let x = lerp(-11.5'f32, -0.34'f32, sTrack)
    let z = lerp(-8.5'f32, -0.25'f32, sTrack)
    let y = hermite1(4.40'f32, 0.92'f32, -3.10'f32, -1.65'f32, u)
    vec3(x, max(0.0'f32, y), z)
  elif t <= 3.35'f32:
    let u = (t - 2.10'f32) / 1.25'f32
    # Smooth creep into exact center (0, 0) + ground-effect cushion vertical arrest to y = 0.000
    let sLat = hermite1(0.0'f32, 1.0'f32, 1.85'f32, 0.0'f32, u)
    let x = lerp(-0.34'f32, 0.0'f32, sLat)
    let z = lerp(-0.25'f32, 0.0'f32, sLat)
    let y = hermite1(0.92'f32, 0.0'f32, -1.00'f32, -0.08'f32, u)
    vec3(x, max(0.0'f32, y), z)
  else:
    vec3(0.0'f32, 0.0'f32, 0.0'f32)

proc heliLandingPoseAt*(tSec: float32): tuple[
    pose: HeliPose,
    skidContactL, skidContactR: Vec3,
    airspeedMps: float32
] =
  ## Compute physically grounded Airbus H145 flight & landing pose at `tSec` in `[0.0 .. 6.0] s`.
  let t = clamp(tSec, 0.0'f32, 6.0'f32)
  let pos = evalHeliPosAt(t)

  # Finite-difference airspeed along 3D trajectory
  let dt = 0.01'f32
  let pPrev = evalHeliPosAt(max(0.0'f32, t - dt))
  let pNext = evalHeliPosAt(min(6.0'f32, t + dt))
  let spanT = max(1e-4'f32, min(6.0'f32, t + dt) - max(0.0'f32, t - dt))
  let vel = (pNext - pPrev) * (1.0'f32 / spanT)
  let airspeed = length(vel)

  # 1. Pitch Attitude (`+` = nose-up aerodynamic flare!):
  #    - 0.00..2.10 s: -2.8 deg forward cruise -> genuine +13.5 deg nose-up flare peaking at t=1.48..1.92 s!
  #    - 2.10..3.35 s: +12.4 deg flare smoothly levels to +3.2 deg rear-heel touchdown attitude
  #    - 3.35..3.65 s: Rear skids planted at y=0.000 m while nose rocks smoothly down +3.2 deg -> 0.0 deg
  #    - 3.65..6.00 s: Level 0.0 deg parked on pad
  var pitchD = 0.0'f32
  if t < 2.10'f32:
    let flareBuild = smootherstep(0.15'f32, 1.48'f32, t)
    let flareEase = smootherstep(1.75'f32, 2.10'f32, t)
    pitchD = lerp(-2.8'f32, 13.5'f32, flareBuild) - 1.1'f32 * flareEase
  elif t < 3.35'f32:
    let u = (t - 2.10'f32) / 1.25'f32
    let trimEnv = sin(float32(PI) * u) * (1.0'f32 - smootherstep(0.76'f32, 1.0'f32, u))
    let microTrim = (0.38'f32 * sin(t * 5.6'f32) + 0.14'f32 * sin(t * 11.3'f32 + 1.1'f32)) * trimEnv
    pitchD = lerp(12.4'f32, 3.2'f32, smootherstep(0.0'f32, 1.0'f32, u)) + microTrim
  elif t < 3.65'f32:
    let u = (t - 3.35'f32) / 0.30'f32
    pitchD = lerp(3.2'f32, 0.0'f32, smootherstep(0.0'f32, 1.0'f32, u))
  else:
    pitchD = 0.0'f32

  # 2. Yaw Heading & Gentle Approach Turn Bank (`rollDeg`):
  #    Track vector (-11.5, -8.5) -> (0, 0) has azimuth +53.5 deg; aligns smoothly to showcase +30.0 deg!
  let yawD = lerp(53.5'f32, 30.0'f32, smootherstep(0.45'f32, 3.15'f32, t))
  var rollD = 0.0'f32
  if t < 2.10'f32:
    # Gentle -6.0 deg left-bank turn-in easing cleanly to 0.0 deg by flare completion
    let bankBell = sin(float32(PI) * clamp01(t / 2.10'f32))
    rollD = -6.0'f32 * (0.35'f32 * (1.0'f32 - smootherstep(0.0'f32, 1.65'f32, t)) + 0.65'f32 * bankBell)
  elif t < 3.35'f32:
    let u = (t - 2.10'f32) / 1.25'f32
    let trimEnv = sin(float32(PI) * u) * (1.0'f32 - smootherstep(0.78'f32, 1.0'f32, u))
    rollD = (0.44'f32 * sin(t * 4.9'f32 + 0.8'f32) + 0.16'f32 * cos(t * 9.8'f32)) * trimEnv
  else:
    rollD = 0.0'f32

  # 3. Rotor Spin, Aerodynamic Blade Coning (`coneDeg`) & Motion-Blur Disc:
  #    Real H145 main rotor = 385 RPM (2310 deg/s); Fenestron = ~2200 RPM (~7200 deg/s)
  let rotorAngle = t * 2310.0'f32
  let tailAngle = t * 7200.0'f32
  var coneD = 4.2'f32
  if t < 2.10'f32:
    # High lift/flare G-loading cones blades upward to 5.5 deg!
    coneD = lerp(4.1'f32, 5.5'f32, smootherstep(0.25'f32, 1.55'f32, t))
  elif t < 3.35'f32:
    coneD = lerp(5.5'f32, 4.8'f32, smootherstep(2.10'f32, 3.35'f32, t))
  elif t < 3.75'f32:
    coneD = lerp(4.8'f32, 4.5'f32, smootherstep(3.35'f32, 3.75'f32, t))
  else:
    # Pilot lowers collective to flat pitch on pad -> blade cone relaxes 4.5 -> 1.6 deg!
    coneD = lerp(4.5'f32, 1.6'f32, smootherstep(3.75'f32, 5.50'f32, t))

  let rotorBlur = lerp(0.95'f32, 0.78'f32, smootherstep(3.85'f32, 6.00'f32, t))

  # 4. Damped Tubular-Skid Flex & Touchdown Contact Impulse:
  var skidFlex = 0.0'f32
  var touchImp = 0.0'f32
  if t >= 3.35'f32:
    let dtTouch = t - 3.35'f32
    # Rear heel takes initial weight at t=3.35 s, full weight hits at t=3.55 s with damped 0.032 m flex!
    let loadRamp = smootherstep(0.0'f32, 0.24'f32, dtTouch)
    let bounce = exp(-dtTouch * 6.5'f32) * sin(dtTouch * 17.5'f32)
    skidFlex = clamp(0.014'f32 * loadRamp + 0.022'f32 * max(0.0'f32, bounce) +
                     0.010'f32 * exp(-pow((dtTouch - 0.20'f32) / 0.11'f32, 2.0'f32)), 0.0'f32, 0.032'f32)
    # Dual impulse: rear heel kiss (t=3.38 s) + front skid settle (t=3.62 s)
    let rearKiss = exp(-pow((t - 3.38'f32) / 0.065'f32, 2.0'f32))
    let frontKiss = 0.72'f32 * exp(-pow((t - 3.62'f32) / 0.075'f32, 2.0'f32))
    touchImp = clamp01(rearKiss + frontKiss)

  # 5. Ground-Effect Downwash, Belly Searchlight & Double-Pulse Aviation Strobe Beacon:
  var downwash = 0.0'f32
  if t < 2.10'f32:
    downwash = lerp(0.28'f32, 0.88'f32, smootherstep(0.20'f32, 2.10'f32, t))
  elif t < 3.75'f32:
    downwash = lerp(0.88'f32, 1.00'f32, smootherstep(2.10'f32, 2.65'f32, t))
  else:
    downwash = lerp(1.00'f32, 0.35'f32, smootherstep(3.75'f32, 5.60'f32, t))

  let searchlight = lerp(1.0'f32, 0.84'f32, smootherstep(4.20'f32, 5.80'f32, t))
  # Authentic double-flash aviation strobe (~1 Hz cycle)
  let cyc = t - floor(t)
  let flashA = exp(-pow((cyc - 0.12'f32) / 0.045'f32, 2.0'f32))
  let flashB = 0.85'f32 * exp(-pow((cyc - 0.28'f32) / 0.045'f32, 2.0'f32))
  let beacon = clamp01(flashA + flashB)

  # Aerodynamic blade-tip condensation wisps peaking during high-load +13.5 deg flare (`1.35..2.55 s`)
  let tipVortex = smootherstep(1.25'f32, 1.62'f32, t) * (1.0'f32 - smootherstep(2.15'f32, 2.60'f32, t))

  let pose = HeliPose(
    pos: pos,
    pitchDeg: pitchD,
    yawDeg: yawD,
    rollDeg: rollD,
    rotorAngleDeg: rotorAngle,
    tailRotorAngleDeg: tailAngle,
    bladeConeDeg: coneD,
    rotorBlur: rotorBlur,
    skidFlexM: skidFlex,
    searchlightPower: searchlight,
    beaconPulse: beacon,
    downwashPower: downwash,
    skidTouchIntensity: touchImp,
    tipVortexPower: tipVortex,
  )

  # Exact world-space skid contact points (rear heel during nose-up flare/touchdown, mid-skid when level)
  let wPose = heliWorldPose(pose)
  let contactZ = if pitchD > 0.25'f32: HeliSkidRearZ else: 0.12'f32
  let cL = apply(wPose, localPoint(-HeliSkidTrackHalfX, 0.0'f32, contactZ)).rawVec3
  let cR = apply(wPose, localPoint( HeliSkidTrackHalfX, 0.0'f32, contactZ)).rawVec3

  (pose: pose, skidContactL: cL, skidContactR: cR, airspeedMps: airspeed)

# ---------------------------------------------------------------------------
# 11. Pass-1 Standalone 4-View Visual Scout & Audit Loop (`when isMainModule:`)
# ---------------------------------------------------------------------------

when isMainModule:
  # 1. Verify Landing Kinematics, Airspeed Deceleration, Flare Attitude & Exact Grounding (`minY == 0.000 m`)
  ensureHeliAssets()
  echo "=== AIRBUS H145 FLIGHT & LANDING KINEMATICS CHECK ==="
  for ts in [0.00'f32, 1.00'f32, 1.65'f32, 2.10'f32, 2.80'f32, 3.35'f32, 3.50'f32, 3.65'f32, 4.50'f32, 6.00'f32]:
    let s = heliLandingPoseAt(ts)
    var probe: Sculpture
    probe.emitRescueHeli(s.pose, ts)
    var loY = Inf.float32
    var hiY = -Inf.float32
    var loZ = Inf.float32
    var hiZ = -Inf.float32
    var tris = 0
    for pc in probe.pieces:
      tris += pc.mesh.triangles.len
      for v in pc.mesh.vertices:
        let wp = apply(pc.toWorld, v).rawVec3
        if wp[1] < loY: loY = wp[1]
        if wp[1] > hiY: hiY = wp[1]
        if wp[2] < loZ: loZ = wp[2]
        if wp[2] > hiZ: hiZ = wp[2]
    echo fmt"  t={ts:4.2f}s pos=({s.pose.pos[0]:+6.2f},{s.pose.pos[1]:+5.2f},{s.pose.pos[2]:+6.2f}) pitch={s.pose.pitchDeg:+5.1f}deg roll={s.pose.rollDeg:+5.1f}deg v={s.airspeedMps:4.2f}m/s cone={s.pose.bladeConeDeg:3.1f}deg flex={s.pose.skidFlexM*1000:4.1f}mm minY={loY:+.4f}m tris={tris}"
    if ts >= 3.35'f32:
      doAssert abs(loY) < 0.002'f32, fmt"Touchdown/parked grounding error at t={ts}s: minY={loY:.4f}m"

  # 2. Verify Rest-Pose Exact Blueprint Dimensions
  let restPose = HeliPose(
    pos: vec3(0'f32, 0'f32, 0'f32),
    pitchDeg: 0.0'f32,
    yawDeg: 0.0'f32,
    rollDeg: 0.0'f32,
    rotorAngleDeg: 18.0'f32,
    tailRotorAngleDeg: 14.0'f32,
    bladeConeDeg: 2.2'f32,
    rotorBlur: 0.55'f32,
    skidFlexM: 0.0'f32,
    searchlightPower: 0.90'f32,
    beaconPulse: 0.95'f32,
    downwashPower: 0.40'f32,
    skidTouchIntensity: 0.0'f32,
  )
  block:
    var restArt: Sculpture
    restArt.emitRescueHeli(restPose, 4.5'f32)
    var minP = vec3(Inf.float32, Inf.float32, Inf.float32)
    var maxP = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
    var tris = 0
    for pc in restArt.pieces:
      tris += pc.mesh.triangles.len
      for v in pc.mesh.vertices:
        let wp = apply(pc.toWorld, v).rawVec3
        for a in 0 .. 2:
          if wp[a] < minP[a]: minP[a] = wp[a]
          if wp[a] > maxP[a]: maxP[a] = wp[a]
    echo fmt"[BLUEPRINT CHECK] pieces={restArt.pieces.len} tris={tris} X=[{minP[0]:.3f}..{maxP[0]:.3f}]m Y=[{minP[1]:.4f}..{maxP[1]:.3f}]m Z=[{minP[2]:.3f}..{maxP[2]:.3f}]m"
    doAssert abs(minP[1]) < 0.001'f32, fmt"Rest minY must be 0.000m (got {minP[1]:.4f}m)"

  # 3. 4-View Turnaround Scout Scene (`608x342`, 2 spp OIDN):
  #    Frame 0  -> Front 3/4 (nose, wrap-around windscreen, FLIR, hoist, skids, 5-blade rotor)
  #    Frame 24 -> Rear 3/4 showing Airbus H145 Fenestron shrouded tail rotor, exhausts & bearpaws
  #    Frame 48 -> Cockpit & 5-blade rotor-head elevated close-up hero angle
  #    Frame 72 -> Crisp Side Profile verifying exact H145 silhouette & 11.6 m proportions
  let scoutSc = composeScene("h145_rescue_heli_scout"):
    look lookIndustrialYard(sunAzimuthDeg = -118'f32, sunElevDeg = 22'f32)
    set:
      yard size = 36.0, finish = rawConcrete()
    cameras:
      cut "front_3q",          at = secs(0.0), eye = (10.4, 3.6, 12.6),  aim = (0.0, 1.85, -1.0), mm = 28, fstop = 5.6
      cut "rear_3q_fenestron", at = secs(1.0), eye = (9.8, 3.5, -13.5),  aim = (0.0, 1.90, -2.0), mm = 30, fstop = 5.6
      cut "cockpit_rotor",     at = secs(2.0), eye = (8.2, 4.9, 12.4),   aim = (0.0, 2.00, -0.9), mm = 24, fstop = 5.6
      cut "side_profile",      at = secs(3.0), eye = (18.8, 2.35, -1.0), aim = (0.0, 1.90, -1.0), mm = 30, fstop = 5.6
    layer:
      let secNow = float32(int64(ctx.tick)) / 48000'f32
      var p = restPose
      if secNow > 1.5'f32 and secNow < 2.5'f32:
        # Turn off blur disc slightly on cockpit/rotor close-up so pitch links & blade cuffs read razor-sharp!
        p.rotorBlur = 0.25'f32
      ex.art.emitRescueHeli(p, secNow)

  let audit = auditScene(scoutSc, sampleFrames = [0, 24, 48, 72], fps = 24, floorY = 0.0'f32)
  echo formatReport(audit)

  var dressedCrossings = 0
  for iss in audit.issues:
    if iss.code == "DRESSED_MESH_CROSSING":
      inc dressedCrossings
  echo fmt"[AUDIT SUMMARY] ok={audit.ok} errors={audit.errorCount} warnings={audit.warnCount} DRESSED_MESH_CROSSING={dressedCrossings}"

  let outDir = "build/alpine_helipad/scout_heli"
  createDir(outDir)
  let sr = scoutScene(scoutSc, [0, 24, 48, 72], outDir, width = 608, height = 342, samples = 2, fps = 24)
  echo fmt"[SCOUT DONE] rendered {sr.frames.len} frames in {sr.elapsedMs:.1f} ms ({sr.msPerFrame:.1f} ms/frame) -> {outDir}"
