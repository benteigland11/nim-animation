## Finishing and plumbing for working machinery. Lengths in metres.
from std/math import cos, sin, exp, floor
import ./[asset_craft, landinggear, surface, cinema]
import ../../cg/modeling_service_loop_nim/src/service_loop_lib
from ../../cg/modeling_actuator_cascade_nim/src/actuator_cascade_lib import StrokeWindow

# Both the host tracer and GPU evaluate the finish in the part's own frame.
dualSurface turning:
  let r=sqrt(x*x+y*y)
  let bands=sin(2280*r+0.75*noise(13*x,13*y,13*z))*(1-ease(0.0006,0.002,pixelSpan))
  let cut=noise(61*x,590*y,31*z)
  let bloom=noise(17*x,17*y,17*z)+0.38*noise(75*x,75*y,75*z)
  let oil=ease(0.24,0.77,bloom)
  let pits=ease(0.61,0.81,noise(333*x,333*y,333*z)+0.12*bloom)
  let finish=(0.95+0.08*cut+0.055*bands-0.43*pits)
  red=red*finish*(1-0.39*oil)
  green=green*finish*(1-0.50*oil)
  blue=blue*finish*(1-0.59*oil)
  roughness=clamp(roughness+0.056*cut+0.041*bands-0.083*oil+0.18*pits,0.105,0.78)
  coat=0.09+0.75*oil
  coatRoughness=0.13+0.05*cut

dualSurface casting:
  let coarse=noise(9*x,9*y,9*z)+0.4*noise(36*x,36*y,36*z)
  let speck=noise(390*x,390*y,390*z)
  let patina=ease(0.29,0.86,coarse+0.22*speck)
  let gain=0.84+0.26*speck+0.13*coarse
  red=red*gain+0.075*patina
  green=green*gain+0.024*patina
  blue=blue*gain+0.004*patina
  roughness=clamp(roughness+0.14*speck+0.13*patina,0.18,0.88)
  metal=metal*(1-0.53*patina)

dualSurface scuffed:
  # Normalized panels. The narrow border, flecks and long scuffs share
  # a damage mask so exposed metal also loses its clear coat.
  let border=0.5-max(abs(x),abs(y))
  let flake=noise(113*x,113*y,87*z)
  let stain=noise(6*x,7*y,4*z)+0.29*noise(32*x,24*y,3*z)
  let drip=noise(74*x,4*y,13*z)
  let scratch=ease(0.66,0.82,noise(14*x,440*y+18*x,17*z)+0.14*flake)
  let edge=1-ease(0.0,0.055,border)
  let scar=ease(0.42,0.60,flake+0.36*stain+0.38*edge)*edge
  let chip=clamp(scar+scratch*0.63,0,1)
  let gain=(0.83+0.11*stain+0.04*flake+0.06*drip)*(1-chip)
  red=red*gain+0.33*chip
  green=green*gain+0.30*chip
  blue=blue*gain+0.24*chip
  metal=metal*(1-chip)+0.79*chip
  roughness=clamp(roughness+0.086*stain+0.052*flake+0.08*edge,0.14,0.8)
  coat=coat*(1-chip)
  coatRoughness=0.157+0.06*flake+0.046*drip

# A workpiece has two different optical surfaces. The clear film reflects
# the yard, while the pigment scatters light beneath it. Only a cut through
# both layers exposes the bright substrate. Keep broad panels clean.
dualSurface coachFinish:
  let wash=noise(5*x,7*y,6*z)
  let peel=noise(109*x,112*y,103*z)
  let streak=noise(63*x,4*y,70*z)
  let edgeX=abs(abs(x)-0.5)
  let edgeY=abs(abs(y)-0.5)
  let edgeZ=abs(abs(z)-0.5)
  let seam=min(max(edgeX,edgeY),max(edgeZ,min(edgeX,edgeY)))
  let rim=1-ease(0.008,0.096,seam)
  let pits=noise(43*x,46*y,39*z)+0.49*peel+0.34*wash
  let rub=noise(8*x,276*y+30*x,101*z)
  let damage=pits+0.81*rim+0.58*max(0,rub)+0.5*param0 # More of it for a machine that has been in a fight.
  let primer=ease(0.97,1.18,damage)
  let cut=ease(1.18,1.38,damage)
  let haze=ease(0.31,0.92,streak+0.32*wash)
  let tint=(0.94+0.085*wash+0.028*peel)*(1-0.79*primer)*(1-cut)
  red=red*tint+0.49*cut
  green=green*tint+0.48*cut
  blue=blue*tint+0.46*cut
  metal=metal*(1-cut)+0.96*cut
  roughness=clamp(roughness+0.036*wash+0.032*peel+0.09*haze+0.18*primer-0.21*cut,0.12,0.68)
  coat=coat*(1-primer)
  coatRoughness=clamp(coatRoughness+0.025*peel+0.08*haze+0.012*wash,0.055,0.32)

# Long grain along local X. Fine striations modulate the highlight more
# than the base colour, as on the cafe's brushed silver.
dualSurface drawnFinish:
  let tool=noise(10*x,310*y,280*z)
  let drag=noise(7*x,66*y,58*z)
  let smudge=ease(0.14,0.83,noise(12*x,13*y,11*z)+0.28*drag)
  let grease=noise(38*x,36*y,41*z)+0.48*drag+0.32*tool
  let oil=ease(0.44,0.84,grease)
  let gain=(0.97+0.12*tool+0.06*drag-0.35*smudge)*(1-0.58*oil)
  red=red*gain
  green=green*gain
  blue=blue*gain
  roughness=clamp(roughness+0.05*tool+0.026*drag+0.104*smudge+0.11*oil,0.09,0.59)

let coachPaintProgram* = coachFinish ## To know a panel by.
func coachPaint*(base:Finish):Finish =
  ## Clear lacquer on normalized body panels. Set the film and its
  ## roughness on the base enamel. Edges wear through to bare metal, further as
  ## `params[0]` goes from 0 to 1.
  base.withSurface(coachFinish)

func brushedStock*(base:Finish):Finish =
  ## Directional machining grain and handling marks on unit stock.
  base.withSurface(drawnFinish)

func turnedSteel*(base:Finish):Finish =
  ## Machining rings about local Z, oil and pitting in metre-scale geometry.
  base.withSurface(turning)
func sandCast*(base:Finish):Finish =
  ## Rough oxidized casting on metre-scale geometry.
  base.withSurface(casting)
func chippedPaint*(base:Finish):Finish =
  ## For panel fronts with local X and Y between -0.5 and +0.5.
  base.withSurface(scuffed)

# Geometry-agnostic `varying`-driven weathering finishers for curved, revolved,
# subdivided, or hard-surface meshes (CPU & GPU compatible via `dualSurface`).
# Expects `varying = [edgeConvexity, cavityAo, contactAo]` from `bakeMeshCurvature`
# or `bakeSceneEntropy`.
dualSurface varyingChipFinish:
  let edge = clamp(varyingX, 0.0, 1.0)
  let cavity = clamp(varyingY, 0.0, 1.0)
  let contact = clamp(varyingZ, 0.0, 1.0)
  let chipStr = clamp(param0, 0.0, 2.0)
  let grimeStr = clamp(param1, 0.0, 2.0)
  let bmR = floor(param2) / 1023.0
  let bmG = (param2 - floor(param2)) * 2.0
  let bmB = clamp(param3, 0.0, 1.0)

  let wash = noise(7*x, 7*y, 7*z)
  let flake = noise(37*x, 37*y, 37*z)
  let micro = noise(113*x, 113*y, 97*z)
  let breakup = clamp(0.5 + 0.30*flake + 0.20*wash, 0.0, 1.0)

  let chipDrive = edge * (0.65 + 0.55*breakup) * chipStr
  let primer = ease(0.18, 0.42, chipDrive)
  let chip = ease(0.28, 0.58, chipDrive)

  let occ = clamp(max(cavity, contact) + 0.25*min(cavity, contact), 0.0, 1.0)
  let dirtNoise = 0.72 + 0.28*clamp(0.5 + 0.5*noise(19*x, 19*y, 19*z), 0.0, 1.0)
  let grime = clamp(ease(0.10, 0.85, occ) * dirtNoise * grimeStr, 0.0, 0.92)

  let paintTint = (0.96 + 0.05*wash + 0.025*micro) * (1.0 - 0.38*primer*(1.0 - chip))
  let chippedR = (red * paintTint) * (1.0 - chip) + bmR * chip
  let chippedG = (green * paintTint) * (1.0 - chip) + bmG * chip
  let chippedB = (blue * paintTint) * (1.0 - chip) + bmB * chip

  let grimeKeep = 1.0 - 0.72*grime
  red = clamp(chippedR * grimeKeep + 0.045*grime, 0.0, 1.0)
  green = clamp(chippedG * grimeKeep + 0.038*grime, 0.0, 1.0)
  blue = clamp(chippedB * grimeKeep + 0.030*grime, 0.0, 1.0)

  let chippedMetal = metal * (1.0 - chip) + 0.92*chip
  metal = clamp(chippedMetal * (1.0 - 0.85*grime), 0.0, 1.0)

  let baseRough = clamp(roughness + 0.03*wash + 0.02*micro + 0.16*primer*(1.0 - chip), 0.06, 0.92)
  let metalRough = baseRough * (1.0 - chip) + 0.26*chip
  roughness = clamp(metalRough * (1.0 - grime) + 0.88*grime, 0.06, 0.95)

  coat = clamp(coat * (1.0 - primer) * (1.0 - grime), 0.0, 1.0)
  coatRoughness = clamp(coatRoughness + 0.03*micro + 0.22*grime, 0.04, 0.65)

dualSurface varyingPatinaFinish:
  let edge = clamp(varyingX, 0.0, 1.0)
  let cavity = clamp(varyingY, 0.0, 1.0)
  let contact = clamp(varyingZ, 0.0, 1.0)
  let cavDark = clamp(param0, 0.0, 2.0)
  let edgePol = clamp(param1, 0.0, 2.0)

  let grain = noise(23*x, 23*y, 23*z) + 0.45*noise(67*x, 67*y, 67*z)
  let occ = clamp(max(cavity, contact) + 0.22*min(cavity, contact), 0.0, 1.0)

  let polishMod = 0.78 + 0.22*clamp(0.5 + 0.35*grain, 0.0, 1.0)
  let polish = clamp(ease(0.14, 0.85, edge) * polishMod * edgePol, 0.0, 0.90)

  let tarnishMod = 0.76 + 0.24*clamp(0.5 - 0.35*grain, 0.0, 1.0)
  let tarnish = clamp(ease(0.10, 0.85, occ) * tarnishMod * cavDark, 0.0, 0.92)

  let bright = (1.0 + 0.24*polish) * (1.0 - 0.68*tarnish)
  red = clamp(red * bright + 0.026*tarnish, 0.0, 1.0)
  green = clamp(green * bright + 0.030*tarnish, 0.0, 1.0)
  blue = clamp(blue * bright + 0.024*tarnish, 0.0, 1.0)

  let polishedRough = roughness * (1.0 - 0.55*polish)
  roughness = clamp(polishedRough * (1.0 - tarnish) + 0.86*tarnish, 0.06, 0.95)
  metal = clamp(metal * (1.0 - 0.65*tarnish), 0.0, 1.0)
  coat = clamp((coat + 0.20*polish) * (1.0 - tarnish), 0.0, 1.0)
  coatRoughness = clamp(coatRoughness * (1.0 - 0.35*polish) + 0.20*tarnish, 0.04, 0.65)

func varyingChippedPaint*(base: Finish, chipStrength = 0.65'f32, grimeStrength = 0.50'f32,
                          bareMetalColor = vec3(0.42, 0.44, 0.46)): Finish =
  ## Geometry-agnostic chipped paint and crevice grime driven by `varying = [edgeConvexity, cavityAo, contactAo]`.
  ## Works automatically on any curved, revolved, subdivided, or hard-surface mesh on both CPU and GPU.
  if not isFinite(chipStrength) or chipStrength < 0'f32 or
     not isFinite(grimeStrength) or grimeStrength < 0'f32 or
     not isFinite(bareMetalColor) or
     min(bareMetalColor[0], min(bareMetalColor[1], bareMetalColor[2])) < 0'f32 or
     max(bareMetalColor[0], max(bareMetalColor[1], bareMetalColor[2])) > 1'f32:
    raise newException(ValueError, "Invalid varyingChippedPaint strength or bareMetalColor")
  let rQ = floor(clamp(bareMetalColor[0], 0'f32, 1'f32) * 1023'f32 + 0.5'f32)
  let gFrac = clamp(bareMetalColor[1], 0'f32, 1'f32) * 0.5'f32
  base.withSurface(varyingChipFinish, [chipStrength, grimeStrength, rQ + gFrac, bareMetalColor[2]])

func varyingPatina*(base: Finish, cavityDarken = 0.55'f32, edgePolish = 0.45'f32): Finish =
  ## Geometry-agnostic patina driven by `varying = [edgeConvexity, cavityAo, contactAo]`.
  ## Polishes raised convex ridges and accumulates dust/tarnish in recessed cavities on both CPU and GPU.
  if not isFinite(cavityDarken) or cavityDarken < 0'f32 or
     not isFinite(edgePolish) or edgePolish < 0'f32:
    raise newException(ValueError, "Invalid varyingPatina parameters")
  base.withSurface(varyingPatinaFinish, [cavityDarken, edgePolish, 0'f32, 0'f32])

type HoseRoute* = object
  origin,along,side:Vec3
  arc:ServiceArc
  radius:float32

func serviceHose*(a,b,bow:Vec3,stock,radius:float32,minBend=0'f32):HoseRoute =
  ## The bow vector selects the side of the chord. The two fittings swivel.
  let span=length(b-a)
  if not (isFinite(a) and isFinite(b) and isFinite(bow) and span>0 and
      radius>0 and minBend>=0 and isFinite(radius) and isFinite(minBend)):
    raise newException(ValueError,"Invalid hose sockets or dimensions")
  let axis=unit(b-a)
  let side=bow-axis*dot(axis,bow)
  if length(side)<1e-6:raise newException(ValueError,"Bow is parallel to sockets")
  result=HoseRoute(origin:a,along:axis,side:unit(side),radius:radius,
    arc:serviceArc(span,stock,max(radius*2,minBend)))

func hosePoint*(h:HoseRoute,t:float32):Vec3 =
  let q=h.arc.pointAt(t)
  h.origin+h.along*q[0].float32+h.side*q[1].float32

func fittingFrame*(h:HoseRoute,outlet:bool):Pose =
  ## Local +Y points inward along the line at each end.
  let t=if outlet:1'f32 else:0'f32
  let p=h.hosePoint(t)
  let q=h.arc.directionAt(t)
  let d=h.along*q[0].float32+h.side*q[1].float32
  strutFrame(p,if outlet:p-d else:p+d)

proc hoseMesh*(h:HoseRoute,ribs=0):Mesh =
  ## Corrugations are indexed by material distance, even under a moving bend.
  if ribs notin 0..128:raise newException(ValueError,"Invalid hose rib count")
  let path:Curve=proc(t:float32):Point[Local]=Point[Local](h.hosePoint(t))
  if ribs==0:return sweep(path,h.radius,48,12)
  sweep(path,proc(t:float32):float32 =
    h.radius*(0.94+0.06*cos(t*Turn*ribs.float32)),max(48,ribs*4),12)

proc stripSoftbox*(art:var Sculpture,site:Mount,name:string,pose:Pose,
                   width,height:float32,radiance:Vec3,blades=1,gap=0.04'f32) =
  ## A bank of parallel practical strips. Total span stays fixed when divided.
  if blades notin 1..32 or not (gap>=0 and width>gap*(blades-1).float32):
    raise newException(ValueError,"Strip spacing exceeds box width")
  let w=(width-gap*(blades-1).float32)/blades.float32
  let m=site.child(name,pose)
  for i in 0..<blades:
    art.lightPanel(m,"strip" & $i,metres(w),metres(height),radiance,
      moveBy((w-width)*0.5+(w+gap)*i.float32,0,0))

func stopRecoil*(elapsed,frequency,damping:float32):float32 =
  ## Signed ring-down after an impact. Seconds, Hz and exponential decay / s.
  if not (isFinite(elapsed) and frequency>0 and damping>0 and isFinite(frequency+damping)):
    raise newException(ValueError,"Invalid recoil parameters")
  if elapsed<=0:return 0
  sin(Turn*frequency*elapsed)*exp(-damping*elapsed)

type RamStroke* = object
  start,seat,ramp,speed:float32

func strokeWindow*(r:RamStroke):StrokeWindow =
  ## Read the actual endpoints without exposing mutable drive parameters.
  StrokeWindow(release:r.start,seat:r.seat)

func ramStroke*(start,seat:Seconds,runUp=0.22'f32):RamStroke =
  ## Accelerate for a fraction of the stroke time, then run at constant
  ## speed right into a hard stop. Speed is in complete strokes / second.
  let a=start.toFloat32
  let b=seat.toFloat32
  let dt=b-a
  if not (dt>0 and isFinite(dt) and runUp>0 and runUp<=1):
    raise newException(ValueError,"Ram needs ordered times and a run-up fraction in (0,1]")
  let speed=1'f32/(dt*(1-0.5*runUp))
  if not isFinite(speed) or dt*runUp==0:
    raise newException(ValueError,"Unrepresentable ram duration")
  RamStroke(start:a,seat:b,ramp:dt*runUp,speed:speed)

func ramTravel*(r:RamStroke,t:Seconds):float32 =
  ## Fraction of travel. A seated rod never passes through its stop.
  let now=t.toFloat32
  if now<=r.start:return 0
  if now>=r.seat:return 1
  let x=now-r.start
  let run=min(x,r.ramp)
  min(1'f32,r.speed*(0.5*run*(run/r.ramp)+x-run))

func seatKick*(r:RamStroke,t:Seconds,frequency,damping:float32):float32 =
  ## Response of a compliant mount to the incoming rod velocity. Multiply
  ## by signed stroke length and the fraction transferred to the mount.
  let wave=stopRecoil(t.toFloat32-r.seat,frequency,damping)
  wave*(r.speed/(Turn*frequency))

func ramSeated*(r:RamStroke,before,now:Seconds):bool =
  ## One contact on the sound clock, including strokes shorter than a frame.
  before.toFloat32<r.seat and now.toFloat32>=r.seat

let digitStroke=blockMesh()

proc stampNumber*(a:var Sculpture,m:Mount,value:int,height:float32,ink:Finish) =
  ## Upright stencil digits centred in the local XY plane.
  if value<0 or not (height>0 and isFinite(height)):
    raise newException(ValueError,"Invalid stencil size or number")
  const mask=[0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f]
  const xy=[(0,2),(1,1),(1,-1),(0,-2),(-1,-1),(-1,1),(0,0)]
  let label= $value
  for i,c in label:
    for j,pt in xy:
      if (mask[ord(c)-ord('0')] and (1 shl j))==0:continue
      let dx=0.78*(i.float32-(label.len-1).float32*0.5)+pt[0].float32*0.25
      let horizontal=pt[0]==0
      a.put(m,"stroke" & $(i*7+j),digitStroke,ink,
        moveBy(dx*height,pt[1].float32*0.25*height,0)*
        stretch(height*(if horizontal:0.49 else:0.108),
          height*(if horizontal:0.108 else:0.424),height*0.025))

# Wind-packed fines over the existing finish, in the moving part's frame.
dualSurface silt:
  let cloud=noise(4*x,4*y,4*z)+0.48*noise(12*x,11*y,12*z)
  let grit=noise(92*x,105*y,87*z)
  let leak=noise(72*x,6*y,65*z)
  let lip=ease(0.25,0.5,abs(y))
  let dust=clamp(0.018+0.55*ease(0.085,1.18,cloud+0.26*leak+0.29*grit+lip*0.31),0,0.83)
  let reflectance=0.82+0.29*grit
  red=red*(1-dust)+0.46*reflectance*dust
  green=green*(1-dust)+0.268*reflectance*dust
  blue=blue*(1-dust)+0.119*reflectance*dust
  roughness=roughness*(1-dust)+0.87*dust
  metal=metal*(1-dust)
  coat=coat*(1-dust)
  coatRoughness=coatRoughness+0.15*dust

const
  dustyPaint=stackSurface(coachFinish,silt)
  dustyMetal=stackSurface(drawnFinish,silt)

func sandPacked*(m:Finish):Finish =
  ## Apply once to coach paint or brushed metal. Leave lamps and glazing alone.
  result=m
  if m.shader==coachFinish.host:result.program=dustyPaint
  elif m.shader==drawnFinish.host:result.program=dustyMetal
  else:return
  result.shader=result.program.host
