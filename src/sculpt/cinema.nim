## Sensor height controls the vertical crop. The output aspect sets the width.
## Distances are axial metres, measured from the lens, including during a pull.
import std/math
import ./director
export director

type Lens* = object
  focal, gate, stop: float32

func lens*(focalMm, gateHeightMm, fNumber:float32):Lens =
  for a in [focalMm,gateHeightMm,fNumber]:
    if not (isFinite(a) and a >= 0.1 and a <= 10000):
      raise newException(ValueError,"Invalid lens dimensions or stop")
  Lens(focal:focalMm*0.001'f32,gate:gateHeightMm*0.001'f32,stop:fNumber)

func pullFocus*(start,finish:Metres,phase:float32):Metres =
  ## Interpolate in dioptres. Equal changes yield equal changes in defocus.
  let a = start.toFloat32
  let b = finish.toFloat32
  if not (isFinite(a) and isFinite(b) and a>0 and b>0 and phase>=0 and phase<=1):
    raise newException(ValueError,"Invalid focus marks or fraction")
  if phase == 0: return start
  if phase == 1: return finish
  metres(1/((1-phase)/a+phase/b))

proc photograph*(s:var Exposure, glass:Lens, focus:Metres, samplePupilOnce=false) =
  ## Thin lens, unit focusing. The image distance determines focus breathing.
  ## For a supersampled one-ray capture, opt into depth of field. Its
  ## IDs and depths then follow the sampled ray instead of a pinhole.
  let d = focus.toFloat32
  if glass.focal <= 0 or not (isFinite(d) and d > glass.focal):
    raise newException(ValueError,"Focus must lie beyond the focal length")
  let imageDist = glass.focal/(1-glass.focal/d)
  s.art.camera.vfovRad = (2*arctan(glass.gate/(2*imageDist))).float32
  s.light.focus = d
  s.light.aperture = glass.focal/(2*glass.stop)
  s.light.stratifyLens = true
  s.light.samplePupilOnce = samplePupilOnce

type FocusBand* = object
  behind,eyePx,rearPx:float32

func focusBand*(behind:Metres,eyePx,rearPx:float32):FocusBand =
  ## Limit the geometric blur diameter at the tracked mark and a plane
  ## behind it. Budgets are in delivery pixels, independent of supersampling.
  for v in [behind.toFloat32,eyePx,rearPx]:
    if not (v>0 and isFinite(v)):raise newException(ValueError,"Expected positive focus span and blur limits")
  FocusBand(behind:behind.toFloat32,eyePx:eyePx,rearPx:rearPx)

const portraitBand* = focusBand(metres(0.12),0.40,1.20)

proc holdFocus*(s:var Exposure,glass:Lens,mark,opening,closest:Metres,
                height:int,band=portraitBand) =
  ## Keep the opening projection while tracking focus. Set a constant pupil
  ## for the closest planned approach. If the subject crosses that mark,
  ## stop down only as far as needed. No previous frame or preroll required.
  let d=mark.toFloat32
  let start=opening.toFloat32
  let near=closest.toFloat32
  if height<=0 or band.behind<=0 or glass.focal<=0 or
      not (isFinite(near) and near>glass.focal and near<=start and
           isFinite(start) and isFinite(d) and d>glass.focal):
    raise newException(ValueError,"Expected a valid focus band, gate and axial marks beyond the lens")
  s.photograph(glass,opening,samplePupilOnce=true)
  let pixels=height.float32*glass.focal/(glass.gate*(1-glass.focal/start))
  # Inverse depth turns both blur bounds into intervals. At their first
  # intersection the widest permissible pupil exactly covers both planes.
  template span(z:float32):float32 = band.behind/(z+band.behind)/z
  let budget=band.eyePx+band.rearPx
  let extent=min(2*s.light.aperture*pixels,budget/span(min(near,d)))
  let preferred=1/start-span(start)*(band.eyePx/budget)
  let lower=1/d-band.eyePx/extent
  let upper=1/(d+band.behind)+band.rearPx/extent
  s.light.focus=1/clamp(preferred,lower,max(lower,upper))
  s.light.aperture=extent/(2*pixels)

proc refineSubject*(s:var Exposure,centre:Point[World],radius:Metres) =
  ## Project a camera-facing disc after setting the lens. On a one-sample
  ## thin-lens take use four subpixels inside it. Picking uses the first ray.
  let camera=s.art.camera
  let basis=cameraBasis(camera)
  if basis.issues.len>0:raise newException(ValueError,basis.issues[0].message)
  let v=centre.rawVec3-camera.eye.rawVec3
  let depth=dot(v,basis.value.forward.rawVec3)
  let r=radius.toFloat32
  if not (isFinite(v) and isFinite(r) and r>0 and depth>camera.nearM):
    raise newException(ValueError,"Expected a visible mark and positive radius")
  let span=depth*tan(camera.vfovRad*0.5'f32)
  s.light.detailDiscs.add (dot(v,basis.value.right.rawVec3)/span,
    dot(v,basis.value.correctedUp.rawVec3)/span,r/span)

proc illuminate*(s:var Studio, sun:Sun, sky:Environment, bounces=2) =
  ## Switch a composed studio to path lighting while retaining the lens, exposure,
  ## atmosphere, practical lights, glazing and geometry. The analytic disc supplies
  ## direct illumination. The sky callback must omit that disc.
  if sky == nil or bounces notin 1..8:
    raise newException(ValueError,"Expected an environment and 1..8 bounces")
  s.useMeshLights = true
  s.diffuseBounces = bounces
  s.sun = sun
  s.environment = sky
  s.bounceSky = true

let lightCard = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(u-0.5,v-0.5,0))

proc lightPanel*(art:var Sculpture,site:Mount,name:string,width,height:Metres,
                 radiance:Vec3,pose=identity[Local,Local]()) =
  ## Two-sided XY emitter. Use meshLights or illuminate. Zero radiance
  ## gives an opaque black flag. Dimensions are full widths in mount space.
  for size in [width,height]:
    if not (isFinite(size.toFloat32) and size.toFloat32>0):
      raise newException(ValueError,"A light panel needs finite positive dimensions")
  if not isFinite(radiance) or min(radiance[0],min(radiance[1],radiance[2]))<0:
    raise newException(ValueError,"Invalid panel radiance")
  art.put(site,name,lightCard,enamel(vec3(0,0,0),0,1,glow=radiance),
    pose*stretch(width.toFloat32,height.toFloat32,1))

proc slitLight*(art:var Sculpture,site:Mount,name:string,radiance:Vec3,
                width,height,distance,flagDistance,flagWidth,flagHeight,gap,offset:Metres) =
  ## Aim the mount's +Z axis from subject to source. Two physical flags
  ## define a gap centered at local Y = offset in the flag plane.
  let z = flagDistance.toFloat32
  let y = offset.toFloat32
  let half = (gap.toFloat32+flagHeight.toFloat32)*0.5
  if not (z>0 and z<distance.toFloat32 and isFinite(y) and isFinite(half) and
          gap.toFloat32>=0 and flagWidth.toFloat32>0 and isFinite(flagWidth.toFloat32) and
          flagHeight.toFloat32>0):
    raise newException(ValueError,"Expected finite flags between the mark and emitter")
  let mount = site.child(name,identity[Local,Local]())
  art.lightPanel(mount,"source",width,height,radiance,moveBy(0,0,distance.toFloat32))
  art.lightPanel(mount,"lower",flagWidth,flagHeight,vec3(0,0,0),moveBy(0,y-half,z))
  art.lightPanel(mount,"upper",flagWidth,flagHeight,vec3(0,0,0),moveBy(0,y+half,z))

proc eyeLight*(s:var Exposure, intensity=vec3(0.92,0.97,1.04),
               across=metres(-0.105), rise=metres(0.056), radius=metres(0.035)) =
  ## Camera-mounted catchlight linked to the projected tear film. Set after
  ## composing the camera. Intensity is radiant intensity, offsets are measured
  ## along camera right/up. This light has no diffuse or indirect contribution.
  let basis=cameraBasis(s.art.camera)
  if basis.issues.len>0:raise newException(ValueError,basis.issues[0].message)
  let p=s.art.camera.eye.rawVec3+basis.value.right.rawVec3*across.toFloat32+
    basis.value.correctedUp.rawVec3*rise.toFloat32
  if not isFinite(p) or not isFinite(intensity) or min(intensity[0],min(intensity[1],intensity[2]))<0 or
     not isFinite(radius.toFloat32) or radius.toFloat32<=0:
    raise newException(ValueError,"Invalid eye light position, intensity or radius")
  s.light.catchlight=(p,intensity,radius.toFloat32)
