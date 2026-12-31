## Clothing in the cast's eye-level frame (+Y up, +Z forward). Drafts are in
## millimetres. All layers share a cut and an absolute-time posture.
import std/[math,tables]
import ./bodyplan, ./upperarm
export bodyplan, upperarm
import ../../cg/modeling_tetra_elasticity_nim/src/tetra_elasticity_lib
from ../mesh/rig import solveTwoLinkIk
import ./api, ./dynamics, ./fingerdrive, ./collars, ./neckwear
from ./subtext import Performer, ActingTrack
export collars, neckwear
from ./effects import noise3
export api

type
  CoatCut* = enum tweed, shawl, uniform, flight, pullover
  GarmentDetail* {.pure.} = enum standard, breton, varsity, chore, field, evening, cardigan
  SuitWeave* {.pure.} = enum plain, herringbone, twill
  Swatch* = object
    dye:Vec3
    weave:SuitWeave
    weight,flex,roughness,sheen,stretch,grip:float32
  ShirtStyle* {.pure.} = enum crew, henley, striped
  ShirtSleeve* = object
    ease,gap,cuff:float32 # metres
  ShirtPiece* = object
    sleeves:ShirtSleeve
    cloth:Swatch
    style:ShirtStyle
    easeMm,shortenFront:float32
  CoatFront* {.pure.} = enum buttoned, unbuttoned
  TorsoBuild* {.pure.} = enum byCut, compact, longWaisted, regular, broad
  HipFit* = object
    depth,girth:float32
  BustResponse* = object
    frequency,damping,travel:float32
  FigureShape* = object
    response:BustResponse
    projection,spacing,drop,waistDelta,armScale:float32
  TorsoGrade* = object
    figure:FigureShape
    lower:HipFit
    throatMm:float32
    shoulder,body,arm,length,drop,forearm,waist,hips:float32
  BlockSize = object
    figure:FigureShape
    lower:HipFit
    throatMm:float32
    length,hip,forearmDelta:float32
    fittedHips,independent:bool
    span, drop, arm, chest, waist, depth, back, projection:float32
  ShoulderSupport* {.pure.} = enum
    basic, contoured, responsive
  ShoulderEase = object
    travel,gusset,stay:float32
  Canvas = object
    extension,pad,neckDrop:float32
  SleeveLength* {.pure.} = enum full, threeQuarter, elbow, short
  PrincessCut* = object
    intake,balance,flare,band:float32
  CoatPattern* = object
    princess:PrincessCut
    ## Millimetres of horizontal ease per side, and armhole depths
    ## measured along the coat in pattern stations.
    chestEase*, waistEase*, skirtEase*, crown*, underarm*, scye*, roll*:float32
    collarEase*:float32 ## Extra radius of the free pattern at the sides, mm.
    frontEase,bladeEase,shortenFront:float32 # balanced panel draft, zero preserves the original block
    length:SleeveLength
    sleeveEase:float32 # radial allowance on the relaxed upper arm in mm
    collarFall,collarSpread:float32
    inner:ShirtPiece
    front:CoatFront
    shoulder:ShoulderEase
    canvas:Canvas
    quarterRise,cuffShow,collarRoll:float32
  FitProfile* = object
    ## A coordinated panel and sleeve draft. The wearer supplies the block.
    draft:CoatPattern
  ArmPose* = object
    ## Angles in radians relative to a relaxed hanging sleeve.
    swing*, bend*, outward*:float32
    carry*:float32 ## Forearm angle away from the hip, independent of elbow flexion.
    flexion*:float32 ## Additional elbow flexion without drawing the wrist medially.
  ShoulderPose* = object
    elevation,protraction,link,rotation:float32
  ShoulderLandmarks* = object
    ## Collar-space metres. The three blade points form a rigid triangle.
    root*,socket*,blade*,tip*,border*:Vec3
  Stance* = object
    ## Shoulder turn, side tilt and forward inclination, in radians.
    turn*, bank*, incline*:float32
    pelvicTurn*,pelvicBank*:float32
    ribSway*:float32 ## Lateral neck displacement from spinal curvature, metres.
    rounding*:float32 ## Extra forward bend at the neck, tapering to zero at the waist.
    shoulders*:array[2,ShoulderPose] # right, left
    arms*:array[2,ArmPose] # anatomical right (-X), then left (+X)
    lag:array[2,array[3,Vec3]]
  StanceTrack* = proc(t:Tick):Stance {.closure,noSideEffect.}
  TorsoPose* = object
    thighLift*:array[2,float32] ## Forward component of each unit hip-to-knee vector.
    collar*:Pose
    stance*:Stance
    breath*,brace*:float32
  TorsoTrack* = proc(t:Tick):TorsoPose {.closure,noSideEffect.}
  HandTrack* = proc(t:Tick):tuple[hand:Pose,pole:Point[Local]] {.closure,noSideEffect.}
    ## Hand transform and elbow pole in collar space. Hand +Y is distal,
    ## +Z is palmar. Reflect local X for the anatomical right hand.
  CurlTrack* = proc(t:Tick):array[5,float32] {.closure,noSideEffect.}
  FingerShape = object
    delta:array[5,Vec3]
    finger:int
    weight:float32
  SleeveCloth* = object
    columns*,rows*:int
    armSupport*:bool # let the upper arm rotate inside a shaped cap
    reserve*,stretch*,flex*,stretchLimit*:float32
  SleeveReach* = ref object
    motor:DriveHand
    indices:seq[int]
    vertexCount:int
    curls:CurlTrack
    shapes:seq[FingerShape]
    track:HandTrack
    left,contact:bool
    pads:seq[Point[Local]]
  BentArm = object
    side:int
    hand:Pose
    shoulder,elbow,wrist,axis,upper,lower:Vec3
    bend,radius:float32
  AbdomenStats* = object
    ## Volume relative to the same performer standing at mid-breath.
    predictedRatio*,totalRatio*,minRatio*,maxRatio*,travelMm*:float32
  TorsoSurface = tuple[points:seq[Point[Local]],abdomen:AbdomenStats]
  ArmTrack = proc(t:Tick,side:int):ArmTissue {.closure,noSideEffect.}
  DrapeRig* = ref object
    size:BlockSize
    collars:CollarRig
    accessories:NeckwearRig
    pattern:CoatPattern
    swatch:Swatch
    fabric:SleeveCloth
    driven:DrivenJoints
    armTrack:ArmTrack
    guides:array[2,SurfaceTrack]
    arms:array[2,Particle]
    tissue:array[2,Particle]
    compliant:bool
    pads:array[8,Particle]
    soft:bool
    digits:array[5,Particle]
    sleeveGuards:int
    sleevePanels,innerArms:array[2,Fabric]
    bib,innerShell,outerShell:Fabric
    reach:SleeveReach
    sim:Simulation
    pose:TorsoTrack
    trousers:SurfaceTrack
    skin:proc(t:Tick):TorsoSurface {.closure,noSideEffect.}
    cut:CoatCut
    build:TorsoBuild
  HandAnchors* = object
    ## Skeletal wrist centres and forearm axes in the actor parent frame.
    wrist*,axis*:array[2,Vec3]
    hipBreadth*,thighGirth*:float32
  DrapeFrame* = ref object
    size:BlockSize
    collars*:CollarFrame
    neckwear*:NeckwearFrame
    pattern:CoatPattern
    swatch:Swatch
    fabric:SleeveCloth
    solved:Mesh
    joints*:FingerLoads
    tips*:array[5,Vec3]
    armSkin*:array[2,seq[Point[Local]]] # moving contact surface including the lining
    solvedSleeve,innerSleeve:array[2,seq[Vec3]]
    shirtArms*:array[2,seq[Point[Local]]]
    sleeveLayers*:array[2,LayerContact]
    sleeveOffset:array[2,seq[Vec3]]
    sleevePoints*:array[2,seq[Point[Local]]]
    wristYield*,shoulderYield*:array[2,Vec3]
    driverOffset:array[2,Vec3]
    fingerYield*:array[5,Vec3]
    curls*:array[5,float32]
    shapes:seq[FingerShape]
    arm,nominal:BentArm
    handContacts*,sleeveContacts*:int
    cut:CoatCut
    build:TorsoBuild
    abdomen*:AbdomenStats
    reactions*:array[8,Vec3]
    body*,garment*,shirtFront*:seq[Point[Local]]
    shirtOffset:seq[Vec3]
    shirtSurface*:seq[Point[Local]]
    layers*:LayerContact
    report*:SimulationReport
    offset:seq[Vec3]
  Fit = object
    pattern:CoatPattern
    drape:DrapeFrame
    stance: Stance
    cut: CoatCut
    size: BlockSize
    breath, brace: float32

# Half span and drop locate the upper arm joint relative to the eyes.
# Body measurements before seam allowance, in mm. See the wardrobe notes
# for the matching HM08 landmarks. The broad block fits the flight rig.
const blocks:array[TorsoBuild.compact..TorsoBuild.broad, BlockSize] = [
  BlockSize(span:163,drop:207,arm:215,chest:143,waist:127,depth:82,back:131,projection:0),
  BlockSize(span:165,drop:237,arm:239,chest:148,waist:120,depth:87,back:110,projection:18),
  BlockSize(span:162,drop:227,arm:227,chest:140,waist:119,depth:82,back:112,projection:13),
  BlockSize(span:173,drop:223,arm:242,chest:153,waist:133,depth:89,back:131,projection:0)]
const houseBlocks:array[CoatCut,TorsoBuild] = [
  TorsoBuild.compact,TorsoBuild.longWaisted,TorsoBuild.regular,TorsoBuild.broad,TorsoBuild.regular]


func suiting*(dye:Vec3,weave=SuitWeave.plain,weight=1'f32,flex=1'f32,
              roughness=0.81'f32,sheen=0.19'f32,stretch=1'f32,grip=1'f32):Swatch =
  ## Linear reflectance. Weight and bending compliance multiply the cut's
  ## existing cloth and sleeve values. Stretch scales yarn compliance and
  ## grip scales sliding friction. The zero object preserves house cloth.
  for channel in 0..2:
    if not (dye[channel] in 0'f32..1'f32):raise newException(ValueError,"Invalid dye")
  if not (weight in 0.5'f32..2'f32 and flex in 0.25'f32..4'f32 and
          stretch in 0.25'f32..4'f32 and grip in 0.25'f32..2'f32 and
          roughness in 0.05'f32..1'f32 and sheen in 0'f32..1'f32):
    raise newException(ValueError,"Invalid suiting properties")
  Swatch(dye:dye,weave:weave,weight:weight,flex:flex,roughness:roughness,sheen:sheen,stretch:stretch,grip:grip)

func stretchScale(s:Swatch):float32 = (if s.stretch==0:1'f32 else:s.stretch)
func frictionScale(s:Swatch):float32 = (if s.grip==0:1'f32 else:s.grip)
func massScale(s:Swatch):float32 = (if s.weight==0:1'f32 else:s.weight)
func flexScale(s:Swatch):float32 = (if s.flex==0:1'f32 else:s.flex)

func fabricResponse*(s:Swatch):tuple[weight,flex,stretch,grip:float32] =
  (s.massScale,s.flexScale,s.stretchScale,s.frictionScale)

func coatPattern*(chestEase,waistEase,skirtEase,crown,underarm,scye,roll:float32):CoatPattern =
  ## Scye is half the angle swept around the torso by a set-in sleeve.
  if not (chestEase in 6'f32..42'f32 and waistEase in 6'f32..50'f32 and
      skirtEase in 8'f32..54'f32 and crown in 2.65'f32..3.25 and
      underarm in 5.2'f32..6.3 and scye in 0.48'f32..0.91 and roll in 2'f32..18'f32):
    raise newException(ValueError,"Invalid coat ease, armhole or lapel roll")
  CoatPattern(chestEase:chestEase,waistEase:waistEase,skirtEase:skirtEase,
    crown:crown,underarm:underarm,scye:scye,roll:roll,collarEase:2.0)

func withCollarEase*(base:CoatPattern,mm:float32):CoatPattern =
  ## Change the cut, keeping the minimum contact thickness independent.
  if not (mm in 0'f32..5'f32):raise newException(ValueError,"Expected 0..5 mm of collar ease")
  result=base
  result.collarEase=mm

func validate(p:CoatPattern) =
  discard withCollarEase(p,p.collarEase)
  discard coatPattern(p.chestEase,p.waistEase,p.skirtEase,p.crown,p.underarm,p.scye,p.roll)

func withPanelEase*(base:CoatPattern,chest,waist,hem,front,blade:float32,
                    shortenFront=0'f32):CoatPattern =
  ## Redraft the side seams, front and back independently. Side allowances
  ## are per half width. Front and blade are added depth, all in actor mm.
  ## ShortenFront removes length from the rest mesh between chest and waist.
  result=base
  result.chestEase=chest
  result.waistEase=waist
  result.skirtEase=hem
  result.validate()
  if not (front in 6'f32..36'f32 and blade in 6'f32..36'f32):
    raise newException(ValueError,"Expected 6..36 mm of front and blade ease")
  result.frontEase=front
  result.bladeEase=blade
  if shortenFront notin 0'f32..16'f32:raise newException(ValueError,"Invalid front length reduction")
  result.shortenFront=shortenFront

func withShoulderEase*(base:CoatPattern,travel,gusset,stay:float32):CoatPattern =
  ## Fit a sliding armhole. In mm, give the seam travel, the folded
  ## underarm allowance and the play of the stay across the upper chest.
  base.validate()
  if not (travel in 1'f32..22'f32 and gusset in 0'f32..32'f32 and
          stay in 2'f32..24'f32):
    raise newException(ValueError,"Invalid shoulder or neckline allowance")
  result=base
  result.shoulder=ShoulderEase(travel:travel,gusset:gusset,stay:stay)

template easedCut*(base:static[CoatPattern],travel,gusset,stay:static[int]):CoatPattern =
  const cut=withShoulderEase(base,travel.float32,gusset.float32,stay.float32)
  cut

func withCanvas*(base:CoatPattern,extension,pad,neckDrop:float32):CoatPattern =
  ## Shoulder extension beyond the block, padding depth and collar lowering, in mm.
  base.validate()
  if not (extension in 1'f32..23'f32 and pad in 0'f32..12'f32 and neckDrop in 0'f32..34'f32):
    raise newException(ValueError,"Invalid shoulder canvas")
  result=base
  result.canvas=Canvas(extension:extension,pad:pad,neckDrop:neckDrop)

template canvassed*(base:static[CoatPattern],extension,pad,neckDrop:static[int]):CoatPattern =
  const fittedCut=withCanvas(base,extension.float32,pad.float32,neckDrop.float32)
  fittedCut

func shaped(p:CoatPattern):bool = p.canvas.extension>0

func sliding(p:CoatPattern):bool = p.shoulder.travel>0

func withTurnDown*(base:CoatPattern,fall,spread:float32):CoatPattern =
  ## Turn a standing coat collar over the yoke. Fall is the nominal
  ## side depth in mm and spread is the full front opening in degrees.
  base.validate()
  if fall notin 35'f32..68'f32 or spread notin 35'f32..85'f32:
    raise newException(ValueError,"Expected 35..68 mm of fall and 35..85 degrees of spread")
  result=base
  result.collarFall=fall
  result.collarSpread=degToRad(spread*0.5)

func turned(p:CoatPattern):bool=p.collarFall>0

func withSleeveLength*(pattern:CoatPattern,length:SleeveLength):CoatPattern =
  result=pattern
  result.length=length

func withSuitFinish*(base:CoatPattern,quarterRise=48'f32,cuffShow=10'f32,collarRoll=9'f32):CoatPattern =
  ## Round the lower fronts below the fastening and expose a shirt cuff.
  ## The collar roll controls the spring of the wool above the yoke.
  ## All three measurements are in mm. Use tweed with its sewn-in bib.
  base.validate()
  if quarterRise notin 16'f32..62'f32 or cuffShow notin 0'f32..14'f32:
    raise newException(ValueError,"Invalid quarter rise or shirt cuff exposure")
  result=base
  result.quarterRise=quarterRise
  if collarRoll notin 4'f32..14'f32:
    raise newException(ValueError,"Expected a jacket collar roll of 4..14 mm")
  result.cuffShow=cuffShow
  result.collarRoll=collarRoll

func sleeveLength*(pattern:CoatPattern):SleeveLength=pattern.length
func sleeveLength*(frame:DrapeFrame):SleeveLength=frame.pattern.length

func sleeveEnd(pattern:CoatPattern):float32 =
  # Pattern stations along the arm. Leave the cap and armhole unchanged.
  [12'f32,10.25,6.5,4.75][pattern.length.ord]

func princessCut*(intake,balance,flare,band:float32):PrincessCut =
  ## Half-panel waist intake, front balance at 50 mm projection,
  ## extra peplum radius and finished waist binding width, in mm.
  if not (intake in 0'f32..12'f32 and balance in 0'f32..22'f32 and
      flare in 0'f32..40'f32 and band in 8'f32..44'f32):
    raise newException(ValueError,"Invalid princess seam measurements")
  PrincessCut(intake:intake,balance:balance,flare:flare,band:band)

func withPrincess*(pattern:CoatPattern,cut:PrincessCut):CoatPattern =
  result=pattern
  result.princess=cut

func checkCollar*(cut:CoatCut,pattern:CoatPattern) =
  if pattern.quarterRise>0 and (cut!=tweed or pattern.inner.easeMm>0):
    raise newException(ValueError,"Suit finish needs a tweed coat with a sewn-in bib")
  if pattern.princess.band>0 and cut!=pullover:
    raise newException(ValueError,"The princess bodice uses the closed pullover block")
  if pattern.length!=SleeveLength.full and cut!=pullover:
    raise newException(ValueError,"Short sleeves require a pullover block")
  if pattern.turned and cut notin {flight,uniform}:
    raise newException(ValueError,"A turned stand requires a coat with a front placket")

func shirtSleeve*(ease=4'f32,gap=4'f32,cuff=10'f32):ShirtSleeve =
  ## Radial allowance, clearance between fabric mid-surfaces and exposed
  ## cuff depth in mm. A zero ShirtSleeve omits the inner arm panels.
  if ease notin 2'f32..9'f32 or gap notin 3'f32..7'f32 or cuff notin 0'f32..18'f32:
    raise newException(ValueError,"Invalid shirt sleeve allowance, layer clearance or cuff")
  ShirtSleeve(ease:ease*0.001,gap:gap*0.001,cuff:cuff*0.001)

func shirtPiece*(cloth:Swatch,style=ShirtStyle.crew,ease=12'f32,shortenFront=0'f32,
                 sleeves=shirtSleeve()):ShirtPiece =
  ## Neutral chest allowance per side and front length reduction, in mm.
  if ease notin 9'f32..19'f32 or shortenFront notin 0'f32..16'f32:
    raise newException(ValueError,"Invalid shirt ease or front length reduction")
  if cloth==Swatch():raise newException(ValueError,"Supply a shirt swatch")
  ShirtPiece(cloth:cloth,style:style,easeMm:ease,shortenFront:shortenFront,sleeves:sleeves)

func layered(p:CoatPattern):bool=p.inner!=ShirtPiece()
func released(p:CoatPattern):bool=p.front==CoatFront.unbuttoned

func withShirt*(base:CoatPattern,shirt:ShirtPiece,front=CoatFront.buttoned):CoatPattern =
  ## Carry the inner fabric and the cut of the front into the solver.
  if shirt==ShirtPiece():raise newException(ValueError,"Missing inner shirt")
  result=if base.turned:base else:base.withTurnDown(38,60)
  result.inner=shirt
  result.front=front

func fitProfile*(chest,waist,hem,front,blade,shortenFront,sleeve,
                 crown,underarm,scye,roll:float32):FitProfile =
  ## As in coatPattern, crown and underarm are pattern stations and scye
  ## is a half angle in radians. Other dimensions are millimetres.
  if sleeve notin 3'f32..18'f32:
    raise newException(ValueError,"Expected 3..18 mm of upper sleeve allowance")
  result.draft=coatPattern(chest,waist,hem,crown,underarm,scye,roll).
    withPanelEase(chest,waist,hem,front,blade,shortenFront)
  result.draft.sleeveEase=sleeve

func withFitProfile*(base:CoatPattern,profile:FitProfile):CoatPattern =
  ## Keep the garment's interlining, collar and shoulder suspension.
  base.validate()
  result=profile.draft
  result.princess=base.princess
  result.validate()
  result.canvas=base.canvas
  result.quarterRise=base.quarterRise
  result.cuffShow=base.cuffShow
  result.collarRoll=base.collarRoll
  result.inner=base.inner
  result.front=base.front
  result.length=base.length
  result.collarFall=base.collarFall
  result.collarSpread=base.collarSpread
  result.shoulder=base.shoulder
  result.collarEase=base.collarEase

template cutPattern*(chest,waist,skirt:static[int],crown,underarm,scye,roll:static[float]):CoatPattern =
  ## Validate a cutting table at compile time, including its seam limits.
  const pattern=coatPattern(chest.float32,waist.float32,skirt.float32,
    crown.float32,underarm.float32,scye.float32,roll.float32)
  pattern

const patterns*:array[CoatCut,CoatPattern] = [
  tweed: cutPattern(26,24,26,2.88,5.98,0.81,10.0),
  shawl: cutPattern(13,15,32,2.78,5.66,0.72,14.0),
  uniform: cutPattern(16,23,21,2.85,5.83,0.76,5.0),
  flight: cutPattern(23,27,27,2.92,6.0,0.79,6.0),
  pullover: easedCut(cutPattern(12,16,14,2.86,5.77,0.71,4.0),9,14,5)]

func bell(x:float32):float32 {.inline.} =
  if abs(x)>3: 0'f32 else: exp(-x*x)

func blend(a,b,t:float32):float32 {.inline.} = a+(b-a)*t

func spline(knots:openArray[float32], station:float32):float32 =
  let i = clamp(int(station),0,knots.high-1)
  let t = station-i.float32
  let a = knots[i]
  let b = knots[i+1]
  let l = (b-knots[max(0,i-1)])*0.5
  let r = (knots[min(knots.high,i+2)]-a)*0.5
  a+t*(l+t*(3*(b-a)-2*l-r+t*(l+r-2*(b-a))))

func crease(d:float32):float32 =
  ## A cloth ridge rolls over into a narrower shadow on the compressed side.
  bell(d)-0.68*bell((d-1.28)*1.31)


func slope(f:Fit,side:float32):float32 =
  side * [3.8'f32,-4.2,2.4,-2.1,1.5][f.cut.ord] - f.brace*(5+side*1.8)

func torsoGrade*(shoulder,body,arm,length:float32):TorsoGrade =
  ## Grade a fitted block in millimetres. Widths are per side. Add length
  ## below the collar, preserving the performer's neck and face.
  if not (shoulder in -10'f32..36'f32 and body in -10'f32..32'f32 and
      arm in -12'f32..108'f32 and length in -30'f32..175'f32):
    raise newException(ValueError,"Torso grade outside fitted range")
  TorsoGrade(shoulder:shoulder,body:body,arm:arm,length:length)

const baseForearm=254'f32

func fittedTorso*(build:TorsoBuild,sockets,eyeToSocket,upperArm,forearm,
                  chest,waist,eyeToHem:float32,hips=0'f32):TorsoGrade =
  ## Absolute rest dimensions in local mm. Sockets, chest, waist and hips are full
  ## widths. Zero hips retains the base grading. The base hem excludes any additional skirt on the costume.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a measured body block")
  let m=blocks[build]
  if eyeToSocket notin 200'f32..270'f32:
    raise newException(ValueError,"Shoulder drop outside the fitted range")
  if forearm notin 210'f32..300'f32 or waist notin 210'f32..360'f32:
    raise newException(ValueError,"Forearm or waist outside the fitted range")
  let width=0.5*sockets-m.span
  result=torsoGrade(width,0.5*chest-m.chest,upperArm-m.arm,eyeToHem-660-(eyeToSocket-207))
  result.drop=eyeToSocket-m.drop-width*0.36
  result.waist=0.5*waist-m.waist-result.body*0.57
  result.forearm=forearm-baseForearm
  if hips!=0 and hips notin 300'f32..400'f32:
    raise newException(ValueError,"Expected hip breadth in mm")
  result.hips=hips

func hipFit*(seatDepth,thighGirth:float32):HipFit =
  ## Actor-local millimetres. Front-to-back depth through the pelvis and
  ## tape circumference of one upper thigh. These are resting targets.
  if not (seatDepth in 195'f32..275'f32 and thighGirth in 480'f32..665'f32):
    raise newException(ValueError,"Expected seat depth and upper thigh circumference in mm")
  HipFit(depth:seatDepth*0.001,girth:thighGirth*0.001)

func withHips*(grade:TorsoGrade,fit:HipFit):TorsoGrade =
  if fit.depth<=0 or fit.girth<=0:raise newException(ValueError,"Missing hip measurements")
  result=grade
  result.lower=fit

template fitHips*(grade:TorsoGrade,seatDepth,thighGirth:static[int]):TorsoGrade =
  const fit=hipFit(seatDepth.float32,thighGirth.float32)
  grade.withHips(fit)

func hipFit*(g:TorsoGrade):HipFit =
  if g.lower.depth>0:return g.lower
  let breadth=if g.hips>0:g.hips else:318+1.06*g.body
  hipFit(clamp(0.685*breadth,195'f32,275'f32),clamp(1.69*breadth,480'f32,665'f32))

func seatDepth*(fit:HipFit):float32=fit.depth
func thighGirth*(fit:HipFit):float32=fit.girth

func withNeckGirth*(grade:TorsoGrade,mm:float32):TorsoGrade =
  ## Nominal mid-neck circumference, separate from collar ease.
  if mm notin 260'f32..510'f32:raise newException(ValueError,"Neck girth outside fitted range in mm")
  result=grade
  result.throatMm=mm

template fitNeck*(grade:TorsoGrade,mm:static[int]):TorsoGrade =
  static:doAssert mm in 260..510,"Neck girth outside fitted range in mm"
  grade.withNeckGirth(mm.float32)

func bustResponse*(hz=3.9'f32,damping=0.68'f32,travelMm=12'f32):BustResponse =
  ## Frequency in Hz, damping ratio and maximum travel from the resting
  ## shape. A default-initialized response retains the shared tissue lag.
  if not (hz in 2'f32..9'f32 and damping in 0.4'f32..1.5'f32 and travelMm in 1'f32..20'f32):
    raise newException(ValueError,"Invalid bust response")
  BustResponse(frequency:hz,damping:damping,travel:travelMm*0.001)

func withBustResponse*(grade:TorsoGrade,response:BustResponse):TorsoGrade =
  if grade.figure.projection<=0:raise newException(ValueError,"Expected positive bust projection")
  result=grade
  result.figure.response=response

func figureShape*(projection,spacing,drop,waistDelta:float32,armScale=1'f32):FigureShape =
  ## Millimetres beyond the ribs, centre spacing, drop from shoulder
  ## and change in full waist depth. Arm scale is dimensionless.
  if not (projection in 0'f32..80'f32 and spacing in 100'f32..210'f32 and
      drop in 100'f32..235'f32 and waistDelta in -45'f32..45'f32 and armScale in 0.72'f32..1.22'f32):
    raise newException(ValueError,"Figure measurements outside the supported range")
  FigureShape(projection:projection,spacing:spacing,drop:drop,waistDelta:waistDelta,armScale:armScale)

func withFigure*(grade:TorsoGrade,shape:FigureShape):TorsoGrade =
  if grade.hips==0 or shape.armScale==0:
    raise newException(ValueError,"A figure needs an explicit hip breadth and a checked shape")
  result=grade
  result.figure=shape

func graded(build:TorsoBuild,g:TorsoGrade):BlockSize =
  result=blocks[build]
  result.figure=g.figure
  if g.figure.armScale>0:result.projection=0
  result.span+=g.shoulder
  # Extend the shoulder along its slope, leaving the neck opening fixed.
  result.drop+=g.shoulder*0.36+g.drop
  result.chest+=g.body
  result.waist+=g.body*0.57+g.waist
  result.forearmDelta=g.forearm
  result.depth+=g.body*0.55
  result.back+=g.body*0.42
  result.fittedHips=g.hips>0
  result.hip=if result.fittedHips:0.5*g.hips-159 else:g.body*0.53
  result.lower=g.hipFit
  result.throatMm=if g.throatMm>0:g.throatMm else:2.05'f32*result.span
  result.arm+=g.arm
  result.length=g.length

func shoulderPose*(elevation,protraction:float32):ShoulderPose =
  ## Relative clavicle angles in radians. Positive is up and forward.
  ## Limits describe the fitted upper body rig, not clinical ranges.
  if not (elevation in -0.22'f32..0.42'f32 and protraction in -0.32'f32..0.42'f32):
    raise newException(ValueError,"Shoulder cue outside fitted range")
  ShoulderPose(elevation:elevation,protraction:protraction)

func blendShoulder*(a,b:ShoulderPose,weight:float32):ShoulderPose =
  ## Blend two fitted clavicle directions without losing the source at launch.
  if weight notin 0'f32..1'f32:raise newException(ValueError,"Invalid shoulder blend")
  result=shoulderPose(a.elevation+(b.elevation-a.elevation)*weight,
                      a.protraction+(b.protraction-a.protraction)*weight)
  result.link=a.link+(b.link-a.link)*weight
  result.rotation=a.rotation+(b.rotation-a.rotation)*weight

func coupleShoulder*(q:ShoulderPose,weight:float32):ShoulderPose =
  ## Transfer socket travel from sleeve swing to the articulated clavicle.
  if weight notin 0'f32..1'f32:raise newException(ValueError,"Invalid shoulder coupling")
  result=q
  result.link=weight

func followShoulder*(q:ShoulderPose,response:Vec3):ShoulderPose =
  ## Apply the solved lift, advance and blade rotation to a directed pose.
  if not isFinite(response):raise newException(ValueError,"Invalid shoulder response")
  result=q
  result.elevation=clamp(q.elevation+q.link*response[0],-0.22'f32,0.42'f32)
  result.protraction=clamp(q.protraction+q.link*response[1],-0.32'f32,0.42'f32)
  result.rotation=q.link*clamp(response[2],-0.32'f32,0.64'f32)

func excursion(m:BlockSize,p:Stance,i:int):Vec3 =
  # Arc from a medial pivot to the humeral head, in pattern millimetres.
  # The clavicle shortens in projection as it rises or comes forward.
  let q=p.shoulders[i]
  let span=m.span-23
  let run=span*cos(q.elevation)
  vec3((2*i.float32-1)*(run*cos(q.protraction)-span),
    span*sin(q.elevation),run*sin(q.protraction))

func shoulderTravel*(pose:Stance,build:TorsoBuild,left:bool):Vec3 =
  ## Isolated shoulder excursion in metres before trunk rotation.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a body block")
  blocks[build].excursion(pose,int(left))*0.001

func bladeArc(m:BlockSize,q:ShoulderPose):tuple[angle,latitude:float32] =
  # Ellipsoid fixed to the rib cage. Protraction moves the blade
  # laterally around the back, elevation moves it towards the neck.
  (0.64'f32+q.link*q.protraction*1.16'f32,
   q.link*q.elevation*(m.span-23)/185)

func bladeRelief(m:BlockSize,p:Stance,s,c,k:float32):Vec3 =
  let q=p.shoulders[int(s>0)]
  if q.link==0 or c>=0 or k>8:return
  let (a,b)=m.bladeArc(q)
  let side=if s>0:1'f32 else: -1'f32
  let travel=m.chest*(sin(a)*cos(b)-sin(0.64'f32))
  let rise=185*sin(b)
  let height=k-4.45+rise/52
  let width=abs(s)-0.52
  let offset=travel+sin(q.rotation)*height*50
  let old=bell(width/0.33)*bell((k-4.45)/1.61)
  let moved=bell((width-offset/m.chest)/0.33)*bell(height/1.61)
  let envelope=ease(0.05,0.36,abs(s))*ease(0,-0.58,c)*ease(1.0,2.3,k)*ease(8,6,k)
  let depth=0.30*m.back*(cos(0.64'f32)-cos(a)*cos(b))
  envelope*vec3(side*0.44*offset*moved,0.36*rise*moved,depth*moved+8*(old-moved))

func shoulderSurface(m:BlockSize,p:Stance,s,c,k:float32):Vec3 =
  # Taper into the neck, centre chest and waist. The shoulder blade
  # carries protraction farther down the back than the clavicle does.
  let span=1.95+0.74*max(0'f32,-c)
  let weight=ease(0,2.8,k)*bell((k-3.3)/span)*s*s
  let motion=m.excursion(p,int(s>0))
  # The neck root broadens into a sloping muscle shelf over the inner
  # third of the shoulder. The clavicle arcs forward across the upper chest.
  # Draft and collision surface share the same underlying anatomy.
  let trap=ease(0.5,1.78,k)*ease(0.31,0.92,abs(s))*ease(0.82,0,c)*bell((k-1.33)/0.98)
  let clavicle=ease(0.5,1.15,k)*ease(0.27,0.62,abs(s))*ease(0,0.51,c)*
    bell((k-1.78+0.52*abs(s))/0.49)
  let rise=(m.span*0.043+0.095*motion[1])*trap
  let forward=(3.5+0.065*motion[2])*clavicle
  m.bladeRelief(p,s,c,k)+motion*weight+vec3(s*trap*3.1,rise+clavicle*1.5,forward+0.09*motion[2]*trap)

func bodyAccent*(pose:Stance,weight:float32,change:Stance):Stance =
  ## Add a local torso and arm expression, leaving the physical lag alone.
  if not (weight in 0'f32..1'f32):raise newException(ValueError,"Invalid body accent weight")
  result=pose
  result.turn+=weight*change.turn
  result.pelvicTurn+=weight*change.pelvicTurn
  result.pelvicBank+=weight*change.pelvicBank
  result.bank+=weight*change.bank
  result.ribSway+=weight*change.ribSway
  result.incline+=weight*change.incline
  result.rounding+=weight*change.rounding
  for i,q in change.shoulders:
    let base=pose.shoulders[i]
    result.shoulders[i]=shoulderPose(base.elevation+weight*q.elevation,
      base.protraction+weight*q.protraction)
    result.shoulders[i].link=base.link
    result.shoulders[i].rotation=base.rotation
  for i,offset in change.arms:
    result.arms[i].swing+=weight*offset.swing
    result.arms[i].bend+=weight*offset.bend
    result.arms[i].flexion+=weight*offset.flexion
    result.arms[i].carry+=weight*offset.carry
    result.arms[i].outward+=weight*offset.outward

func shift*(p:Stance):Vec3 =
  ## Travel of the neck relative to the pelvis. Carry the head with it.
  vec3(-0.38*p.bank+p.ribSway,0,0.38*p.incline+0.19*p.rounding)

func pivot(p:Stance,q:Point[Local]):Point[Local] =
  # Share rotation along the spine. The shoulder girdle turns fully,
  # leaving the lower hem at the pelvis instead of swinging like a bell.
  let w=ease(0.57,0.224,-q.y)
  let hips=ease(0.38,0.755,-q.y)
  let a=p.turn*w+p.pelvicTurn*hips
  let b=p.bank*w+p.pelvicBank*hips
  let x=q.x*cos(a)+(q.z+0.023)*sin(a)
  let z=(q.z+0.023)*cos(a)-q.x*sin(a)-0.023
  let along=clamp(-q.y-0.124,0'f32,0.38'f32)
  # A forward lean lowers the front of the rib cage. Using the same sign
  # for dz/dy and dy/dz would shear the shoulders and pull on the collar.
  # Integrate the linearly varying slope down from the neck. Its
  # accumulated offset at the belt has to cancel the one in shift().
  let bend=p.rounding*(1-along/0.38)
  localPoint(x*cos(b)+p.bank*along-p.ribSway*ease(0,0.38,along),q.y+x*sin(b)-(p.incline+bend)*z*w,
    z-p.incline*along-p.rounding*along*(1-along/0.76))

func armCenter(m:BlockSize,p:Stance,i:int,h:float32):Point[Local] =
  # The elbow lies one measured humerus length from the shoulder.
  let side=2*i.float32-1
  let arm=p.arms[i]
  # Round the two straight bones over a sleeve-sized arc at the elbow.
  # This quadratic fillet has the same derivative as the section frame.
  let distance=max(0'f32,h-m.drop)
  let d=distance-m.arm
  let lower=if abs(d)<58:(d+58)^2/232 else:max(0'f32,d)
  let upper=distance-lower
  let spread=0.137+arm.outward
  let swing=arm.swing
  let pitch=0.24+swing+arm.bend+arm.flexion
  let inward=0.054+0.91*arm.bend-arm.carry
  let x=m.span+upper*sin(spread)-lower*sin(inward)
  let advance=sin(swing)*20*(1-p.shoulders[i].link)
  let y=min(h,m.drop)+upper*cos(spread)*cos(swing)+lower*cos(pitch)*cos(inward)-advance
  let z= -27+1.6*advance+upper*cos(spread)*sin(swing)+lower*sin(pitch)*cos(inward)
  let offset=m.excursion(p,i)
  localPoint((side*x+offset[0])*0.001,(-y+offset[1])*0.001,(z+offset[2])*0.001)

func forearmLength(m:BlockSize):float32=(baseForearm+m.forearmDelta)*0.001

func reachSpan*(stance:Stance,build:TorsoBuild,left=false,grade=TorsoGrade()):tuple[socket:Vec3,span:float32] =
  ## Shoulder pivot and maximum wrist distance in collar space, metres.
  ## Use the same fitted clavicle and bone lengths as the sleeve IK.
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a body block")
  let m=build.graded(grade)
  (stance.pivot(armCenter(m,stance,int(left),m.drop)).rawVec3,m.arm*0.001'f32+m.forearmLength)

func reachToward*(stance:Stance,build:TorsoBuild,target:Vec3,extension=0.98'f32,left=false,grade=TorsoGrade()):Vec3 =
  ## Place the wrist on the ray to a distant target. Leave a little elbow
  ## bend for the two-link solver. Target and result are collar-local metres.
  let (socket,span)=stance.reachSpan(build,left,grade)
  let d=target-socket
  if not (extension in 0.35'f32..0.999'f32 and isFinite(d) and length(d)>0.00001):
    raise newException(ValueError,"Invalid reach direction or arm extension")
  socket+unit(d)*(extension*span)

func rigidArm(p:Stance,socket,q:Point[Local]):Point[Local] =
  # Use the spine to place the socket only. Relative to that socket the
  # arm is a rigid rotation, so turning cannot shear an elbow section.
  let d=(q-socket).rawVec3
  let a=p.turn
  let b=p.bank*0.55
  let x=d[0]*cos(a)+d[2]*sin(a)
  let z=d[2]*cos(a)-d[0]*sin(a)
  Point[Local](p.pivot(socket).rawVec3+vec3(x*cos(b)-d[1]*sin(b),x*sin(b)+d[1]*cos(b),z))

func landmarks(m:BlockSize,p:Stance,i:int):ShoulderLandmarks =
  let q=p.shoulders[i]
  let side=2*i.float32-1
  let origin=m.armCenter(p,i,m.drop)
  template anchored(v:Vec3):Vec3=p.rigidArm(origin,Point[Local](v*0.001)).rawVec3
  result.socket=p.pivot(origin).rawVec3
  result.root=anchored(vec3(23*side,-m.drop,-27))
  let (a,b)=m.bladeArc(q)
  let radius=m.chest*0.95
  let depth=m.back*0.72
  # Register the ellipsoid at the existing rest attachment. Blending in
  # the joint must not move a relaxed blade to a different bind point.
  let center=vec3(side*(m.span*0.58+radius*(sin(a)*cos(b)-sin(0.64'f32))),
                  -m.drop-42+185*sin(b),
                  -m.back*0.72+depth*(cos(0.64'f32)-cos(a)*cos(b)))
  let lateral=unit(vec3(side*radius*cos(a),0,depth*sin(a)))
  let tangent=vec3(-side*radius*sin(a)*sin(b),185*cos(b),depth*cos(a)*sin(b))
  let up=unit(tangent-lateral*dot(lateral,tangent))
  let across=lateral*cos(q.rotation)+up*sin(q.rotation)
  let down=lateral*sin(q.rotation)-up*cos(q.rotation)
  result.blade=anchored(center)
  result.tip=anchored(center+down*68-across*11)
  result.border=anchored(center-down*28-across*36)
  # The unlinked rig carried one blade point at half the excursion.
  # Keep that point through launch and translate the triangle with it.
  if q.link<1:
    let rest=localPoint(side*m.span*0.00058,-m.drop*0.001-0.042,-m.back*0.00072)
    let prior=p.pivot(rest+Direction[Local](m.excursion(p,i)*0.0005)).rawVec3
    let adjust=(prior-result.blade)*(1-q.link)
    result.blade=if q.link==0:prior else:result.blade+adjust
    result.tip=result.tip+adjust
    result.border=result.border+adjust

func shoulderLandmarks*(p:Stance,build:TorsoBuild,grade:TorsoGrade,left=false):ShoulderLandmarks =
  if build==TorsoBuild.byCut:raise newException(ValueError,"Expected a fitted shoulder")
  build.graded(grade).landmarks(p,int(left))

func armPivot(f:Fit,i:int,q:Point[Local]):Point[Local] =
  let p=f.stance
  if not f.pattern.sliding:return p.pivot(q)
  p.rigidArm(armCenter(f.size,p,i,f.size.drop),q)

func anchor(m:BlockSize,p:Stance,i,j:int):Point[Local] =
  let h=m.drop+m.arm+53*(j-1).float32
  Point[Local](p.pivot(armCenter(m,p,i,h)).rawVec3+p.shift)

proc settleSleeves*(track:StanceTrack,at:Tick,build:TorsoBuild):Stance =
  ## Short, deterministic XPBD solve about the gravity-draped pattern.
  ## Three linked masses per arm follow moving targets above, at and below
  ## the elbow. Tethers bound relative travel in the sleeve's available ease.
  if build==TorsoBuild.byCut or track==nil:
    raise newException(ValueError,"Expected a body block and stance track")
  const step=400'i64
  const history=96
  if abs(float64(int64(at)))>4e18: raise newException(ValueError,"Tick outside solver range")
  let origin=int64(at)-history*step
  let m=blocks[build]
  var path:array[history+1,Stance]
  for n in 0..history:
    path[n]=track(Tick(origin+n.int64*step))
  result=path[history]
  func guide(i,j:int):PathFn =
    result=func(t:Tick):Point[Local]=
      m.anchor(path[int((int64(t)-origin) div step)],i,j)
  var system:System
  var cloth:array[2,array[3,Particle]]
  for i in 0..1:
    for j in 0..2:
      let motion=guide(i,j)
      let q=motion(Tick(origin))
      let pin=system.particle(q)
      system.pin(pin,motion)
      let bead=system.particle(q,mass=0.026)
      cloth[i][j]=bead
      system.connect(pin,bead,compliance=0.067,restLength=metres(0.000001))
      system.limitSpan(pin,bead,metres(0.009))
      if j>0:
        system.connect(cloth[i][j-1],bead,compliance=0.014,restLength=metres(0.053))
  let sim=system.simulate(settings(stepTicks=int(step),iterations=6,
    gravity=localOffset(0,0,0),airDensity=0,damping=14),start=Tick(origin))
  let frame=sim.sample(at)
  for i in 0..1:
    for j in 0..2:
      let drift=frame.position(cloth[i][j])-m.anchor(result,i,j)
      result.lag[i][j]=drift.rawVec3*1000

func ribContour(m:BlockSize,s,c,k:float32):float32 =
  # Flatten the rib cage towards the clavicles, round it at the floating
  # ribs and carry two distinct shoulder blades above a lumbar hollow.
  # Keep the measured widths and the front and rear midlines unchanged.
  let breadth=bell((k-3.86)/1.31)
  let blade=bell((k-4.8)/1.85)
  let flank=bell((k-7.9)/1.7)
  let depth=if c>0: (39-0.60*m.projection)*breadth*ease(5.58,4.42,k)
    else: 31*blade+14*flank
  s*s*c*depth

func girdle(k,c:float32):float32 =
  # The nape rises at centre back but the scapula sits below the neck.
  # Carry the same change of slope into the body and its covering.
  let across=bell((k-2.93)/1.23)
  let nape=max(0'f32,-c)
  4*across+28*nape*bell((k-2.87)/1.46)+
    9*bell((k-1.67)/0.78)*(1-c*c)

func waistContour(m:BlockSize,s,c,k,breath:float32):Vec3 =
  # Keep the abdominal wall and back independent. Carry this allowance
  # into the pattern as well so the solver starts outside the wearer.
  if not m.fittedHips:return
  let lower=bell((k-9.54)/1.12)
  let lumbar=bell((k-9.04)/0.83)
  let seat=bell((k-11.02)/0.97)
  let front=max(c,0'f32)
  let rear=max(-c,0'f32)
  # Carry abdominal depth up to the floating ribs. Grade the resting
  # wall with pelvic depth and leave the waistband attachment unchanged.
  let wall=0.080*m.lower.depth*1000*ease(6.35,7.98,k)*ease(9,8.16,k)
  vec3(3.2*s*lower*c*c,0,
    front*front*wall+
    front*lower*(15+3*breath-3*s*s)+rear*(3*lumbar-11*seat))

func waistDepth(m:BlockSize,c,k:float32):float32 =
  m.figure.waistDelta*0.5*c*ease(6.35,8.55,k)*ease(10.8,9,k)

func frontVolume(m:BlockSize,s,c,k:float32,cloth=false):float32 =
  # Independent left/right volumes on the rib surface. The neutral
  # cloth bridges the centre and carries the extra length below it.
  let shape=m.figure
  if c<=0 or shape.projection==0:return 0
  let x=abs(s)*m.chest
  let h=spline([109'f32,140,160,176,209,262,321,378,435,493,571,660],k)+
    m.length*ease(3,11,k)-207
  let dy=h-shape.drop
  let width=0.40*m.chest+0.17*shape.projection
  let axis=0.5*shape.spacing
  let cross=if cloth:max(0'f32,x-axis) else:x-axis
  let radius=if dy<0:98'f32 elif cloth:94'f32 else:59'f32
  let gather=if cloth:1-0.15*bell(x/50) else:1'f32
  shape.projection*gather*bell(cross/width)*bell(dy/radius)*
    ease(0.06,0.68,c)*ease(2.6,4.1,k)*ease(8.45,7,k)

func princessAngle(m:BlockSize,k:float32):float32 =
  # Carry the shoulder seam through the measured bust line, then
  # curve inward towards the waist and out again over the hip.
  let centre=if m.figure.spacing>0:m.figure.spacing*0.5 else:m.chest*0.52
  let apex=arcsin(clamp(centre/m.chest,0.32'f32,0.76'f32))
  blend(0.83,apex,ease(2.2,5.7,k))-0.088*ease(6.2,8.85,k)+0.083*ease(9,11,k)

func patternPoint(f:Fit,a,k:float32,extra=0'f32):Point[Local] =
  ## Starting at the neck, section 3 crosses the shoulder, 6 the chest,
  ## 9 the waist. Sections change depth independently at front and back.
  let s=sin(a)
  let c=cos(a)
  let front=max(c,0'f32)
  let side=abs(s)
  let m=f.size
  let spread=ease(0,2.9,k)
  let shoulder=spread*bell((k-3)/2.1)
  let hem=ease(8.9,11,k)*float32(f.cut==shawl)
  let length=m.drop-207
  let h=spline([106'f32,132,151,165,206,262,321,378,435,493,571,660],k)+
    length*ease(0.12,2.74,k)+m.length*ease(3,11,k)+hem*(87-17*c)
  let drop=spline([35'f32,29,27,27,16,7,3,0,0,0,0,0],k)
  # The raised humerus pulls the armhole up and towards the reaching arm.
  let lift=sin(f.stance.arms[int(s>0)].swing)*side*shoulder*(1-f.stance.shoulders[int(s>0)].link)
  let y=h+drop*c+girdle(k,c)+f.slope(s)*shoulder-20*lift-4.6*bell((k-2.65)/0.97)*side
  let reach=bell((k-5.9)/2.06)
  let top=m.span+6
  let cut=f.pattern
  let rib=m.chest+cut.chestEase
  let belt=m.waist+cut.waistEase
  let hip=159+m.hip+cut.skirtEase
  var w,bib,back:float32
  let balanced=cut.frontEase>0
  var balance=0'f32
  if balanced:
    # A continuous side seam over the ribs. Leave width for the sleeve
    # head, then take in the waist independently of the seat.
    let shoulderWidth=m.span+9
    w=spline([66'f32,98,136,shoulderWidth,shoulderWidth+5,
      0.42*shoulderWidth+0.58*rib,rib,blend(rib,belt,0.34),
      blend(rib,belt,0.76),belt,blend(belt,hip,0.51),hip],k)+
      f.breath*reach*3
    # Draft a smooth chest piece from resting measurements. Bridge
    # the costal margin and lumbar hollow with long lines of cloth.
    let face=m.depth+cut.frontEase
    let stomach=82+0.063*m.lower.depth*1000+cut.frontEase
    let shoulderBack= -m.back-cut.bladeEase
    bib=spline([48'f32,52,62,76,blend(76,face,0.48),face-4,face+3,
      blend(face,stomach,0.54),stomach,stomach-1,stomach+1,stomach+4],k)
    back=spline([-84'f32,-99,-110,shoulderBack+5,shoulderBack-5,shoulderBack-4,
      shoulderBack,shoulderBack+6,blend(shoulderBack+6,-100-cut.bladeEase,0.6),
      -105-cut.bladeEase,-118-cut.bladeEase,-134-cut.bladeEase],k)
    # Match the front shoulder slope to the graded chest station.
    # This is pattern length, shared by the rest mesh and animated stays.
    balance=front*front*spline([0'f32,4,10,17,22,13,2,0,0,0,0,0],k)
  else:
    w=spline([66'f32,98,136,top,top+6,top+(rib-top)*ease(16,26,cut.chestEase)*0.45,
      rib,rib-5,belt+2,belt,belt+0.45*(hip-belt),hip],k)+
      (if m.fittedHips:4 else:44)*hem+f.breath*reach*3
    let depth=m.depth+15
    bib=spline([48'f32,51,54,59,69,depth-9,depth,depth-2,93,97,104,98],k)
    let scapula= -m.back-12
    back=spline([-84'f32,-99,-110,scapula+9,scapula,scapula,scapula+5,
                     scapula+11,-116,-109,-115,-131],k)
  # A long coat needs extra length over the seat, not an equally
  # large increase in radius. The moving trouser shell supplies the depth.
  let flare=if m.independent:0.28'f32 else:1'f32
  let spine=(bib+back)*0.5-14*hem*flare
  let sternum=bell(s/0.18)
  let chest=bell((side-0.40)/0.40)
  let bust=bell((k-6.33)/1.03)
  let shoulderBlade=bell((side-0.52)/0.33)*bell((k-4.45)/1.61)
  # Extra length behind the armhole lets a soft shawl slide over the
  # shoulder blade as the arm rises. Keep the front edge unchanged.
  let backEase=if f.cut==shawl:
      0.48*cut.shoulder.gusset*ease(0,-0.38,c)*side*side*bell((k-2.5)/1.15)
    else:0'f32

  let shape=front*((6*chest-2*sternum)*reach+f.breath*7*reach+
    m.projection*((0.51+0.65*chest)*bust-0.29*bell((k-8)/1.32))+
    2.1*crease((y-176-length-28*side)/13)*chest) - max(0'f32,-c)*7*shoulderBlade-backEase

  # Keep the legacy relief for the sculpted cut. On a balanced block the
  # yarn lengths come from smooth panels and the simulation forms folds.
  var drape,dart:float32
  if not balanced:
    # Tension fans out from the armhole and gathers again at the fastening.
    let arm=bell((side-0.78)/0.24)*bell((k-5.5)/1.83)
    let pull=bell((side-0.39)/0.41)*bell((k-8.35)/1.5)
    let pullAngle=side*f.stance.arms[int(s>0)].swing
    let diagonal=(k-5.35+1.9*(side-0.62)+0.31*s+1.34*pullAngle)/0.24
    let tension=(2.3+13*pullAngle)*arm*crease(diagonal)+
      3.4*bell((side-0.73)/0.28)*bell((k-6.62)/2.61)*
        crease((side-0.81+0.081*sin(k-2.4+s)+pullAngle*0.11)/0.069)
    drape=tension+(1.79*sin(15*a+0.53*k)+1.32*sin(23*a-0.64*k+0.3*cos(9*a))+
      0.7*sin(38*a+1.6*k))*spread*(0.42+0.58*side)+
      arm*(3.8*crease((y-length-269+112*(side-0.72)+s*13)/12)+
           5.7*crease((y-length-302+173*(side-0.72)+s*8+f.brace*7)/16)-
           4.6*bell((side-0.79+0.04*(k-5))/0.079))+
      pull*(4.13*crease((y-length-449+91*side+s*24+f.breath*7)/14)+
            3.7*crease((y-length-476-64*side+s*16)/11))+
      2.6*bell((k-5.1)/2.9)*crease((side-0.61-0.055*sin(k-2.35+s*0.34))/0.051)+
      1.6*crease((y-length-251-110*side-14*s)/12)*bell((side-0.47)/0.28)
    # Take the side seam in below the sleeve and taper the dart to the
    # waist. A wide chest allowance should not project beyond the gusset.
    dart=min(cut.shoulder.gusset*0.68,max(0'f32,cut.chestEase-13))*
      bell((k-6.18)/1.12)*ease(0.64,0.97,side)
  # A chest canvas bridges the hollow below the clavicle, carries the
  # sleeve head past the joint and damps fine ripples across the yoke.
  let yoke=if cut.shaped:ease(0.23,0.86,side)*ease(0,1.6,k)*ease(5.9,3.45,k) else:0'f32
  let span=cut.canvas.extension*bell((k-3.16)/1.38)*yoke*ease(-0.91,-0.22,c)
  let neck=cut.canvas.neckDrop*ease(0.8,-0.72,c)*ease(2.7,0,k)
  let facingStiffness=if m.independent:0.48'f32 else:1'f32
  let off=extra+0.49*neck+drape*(1-0.85*yoke)*facingStiffness+
    hem*(2.8*sin(19*a+0.83*k)-9*c*flare)-dart+span
  let x=(w+off)*s
  var contour=m.ribContour(s,c,k)
  if cut.sleeveEase>0 and c>0:
    # Carry a longer, flatter line down the upper chest in the rest
    # pattern. The live chest piece below supplies the minimum depth.
    contour=contour*0.28+17*s*s*c*bell((k-4.3)/2.25)
  let z=spine+32*lift+contour+((bib-back)*0.5+off+39*hem*flare)*c+shape
  var d=m.shoulderSurface(f.stance,s,c,k)
  if m.figure.armScale>0:
    d[2]+=m.waistDepth(c,k)+m.frontVolume(s,c,k,true)
  if cut.princess.band>0:
    let pc=cut.princess
    let line=sin(m.princessAngle(k))
    let dart=bell((side-line)/0.28)
    let waist=bell((k-8.65)/1.32)
    let flare=pc.flare*ease(8.94,11,k)
    let taper=pc.intake*waist
    # Draft the shared material coordinates before constructing the
    # solver links. The front needs extra warp over the apex and two
    # tapered darts below it. Length and circumference are independent.
    d[0]+=s*(flare-taper*(0.68+0.28*dart))
    d[2]+=c*(flare*0.83-taper*(0.33+0.80*dart))
    d[1]-=pc.balance*(m.figure.projection/50)*front*front*
      ease(4.5,7.6,k)*ease(11,8.35,k)
  if balanced:
    d[1]-=balance
    d[2]-=12*max(0'f32,-c)*ease(9.25,11,k)
  elif m.independent:
    # Front balance and skirt flare belong to the flat block. Only the
    # contact surface knows the live abdominal depth or muscle drive.
    let facing=front*front*ease(6.25,7.95,k)*ease(9.1,8.16,k)
    d[2]+=facing*(14+0.26*cut.waistEase)+14*front*bell((k-9.62)/1.22)-
      12*max(0'f32,-c)*ease(9.25,11,k)
  else:d=d+m.waistContour(s,c,k,f.breath)
  if cut.quarterRise>0:
    # Leave a little more cloth over the seat. Shape the two fronts in
    # the rest draft so the hem, darts and button stand move together.
    let width=max(1'f32,hip)
    let edge=max(0'f32,1-abs(s)*width/(cut.quarterRise*1.65))
    let rise=cut.quarterRise*front*edge*edge
    d[1]+=(rise-0.54*cut.quarterRise)*ease(9.55,11,k)
  if cut.shaped:
    d[1]+=yoke*(cut.canvas.pad+6.5*bell((k-1.67)/0.91)-6*ease(1.48,3.22,k))-neck
    d[2]+=yoke*c*(3+5*c)
  f.stance.pivot(localPoint((x+d[0])*0.001,(-y+extra*bell((k-1.6)/2.35)+d[1])*0.001,(z+d[2])*0.001))

# The body has its own cross sections. Width, sternum and spine are
# independent of cut, ease, fastenings and wrinkles. The last station
# extends below the hip for garments that hang past the belt.
func shoulderWeight(s,c,k:float32):float32 =
  # Attenuate at the spine and below the scapula.
  ease(0.25,0.94,abs(s))*ease(0.4,2.7,k)*bell((k-3.2)/(1.72-0.48*c))

func muscleSurface(m:BlockSize,p:TorsoPose,s,c,k:float32):Vec3 =
  # A rounded deltoid cups the humerus. Shorten the upper trapezius
  # during elevation and transfer fullness forward with protraction.
  let i=int(s>0)
  let q=p.stance.shoulders[i]
  let arm=p.stance.arms[i]
  let lift=sin(q.elevation)
  let flex=sin(arm.swing)+sin(q.protraction)
  let cap=shoulderWeight(s,c,k)
  let trap=ease(0.42,0.95,abs(s))*bell((k-1.9)/0.94)*ease(0,1,k)
  let thickness=(m.span*0.118+lift*8+sin(arm.outward)*9)
  let depth=(6+flex*10*c)*c*cap
  vec3(s*cap*thickness,(10+19*lift+3*p.brace)*trap+cap*(3.5+lift*6),
       depth+flex*5*cap)

# A ring can be nearly horizontal over the clavicle while descending at
# the sternum and behind the neck. Define all three meridians in the
# actor frame, upstream of muscle recruitment and the skin solve.
func cervicothoracic(m:BlockSize,p:TorsoPose,s,c,k:float32):Vec3 =
  let side=abs(s)
  let front=max(c,0'f32)
  let rear=max(-c,0'f32)
  let right=int(s>0)
  let q=p.stance.shoulders[right]
  let motion=m.excursion(p.stance,right)
  let socket=m.drop
  let radius=1.04'f32*m.throatMm/Turn
  let half=spline([radius,radius+20,0.73'f32*m.span,m.span-6,m.span,m.chest+9,
                    m.chest,m.chest-3],k)
  let anterior=spline([178'f32,199,socket-21,socket+10,socket+49,socket+84,socket+116],k)
  let lateral=spline([149'f32,172,socket-49,socket-40,socket+6,socket+60,socket+114],k)
  let posterior=spline([150'f32,171,socket-53,socket-23,socket+14,socket+56,socket+112],k)
  let y=lateral+(anterior-lateral)*front*front+(posterior-lateral)*rear*rear
  let bow=spline([radius-22,44,54,66,m.depth-9,m.depth+1,m.depth],k)
  let nape=spline([-radius-22,-0.61'f32*m.back-21,-0.76'f32*m.back-14,
                   -0.91'f32*m.back-4,-m.back-6,-m.back-9,-m.back+5],k)
  let rib=bell((k-4.85)/1.62)
  let fan=bell((side-0.49)/0.39)*bell((k-4.49+0.21*side)/1.18)
  let centre=bell(s/0.14)
  # Upper fibres run from the medial clavicle toward the anterior fold.
  # The lower fan has a wider origin and meets the same insertion.
  let clavicular=bell((side-0.49)/0.32)*bell((k-3.05+0.48*(side-0.49))/1.06)
  let cleft=centre*bell((k-3.22)/1.30)
  # The costal margin climbs laterally into the axillary fold. Keep
  # this volume in the baked tissue shared with drape contact.
  let lift=ease(0.18,1.29,p.stance.arms[right].swing)
  let fold=k-4.98+0.68*side*side+0.60*lift*side
  let belly=bell((side-0.48)/0.46)*ease(0,0.22,side)*ease(0.95,0.74,side)
  let costal=belly*(9*bell((fold+0.72)/1.16)*ease(0.23,-0.25,fold)-
    2.2*bell((fold-0.21)/0.32))
  let chest=front*(costal+9.6*clavicular-4.8*cleft+(10+5*p.brace+3*sin(q.protraction))*fan+
    (6*p.breath-7*centre)*rib+0.56*m.projection*bell((k-5.45)/0.95))
  # The clavicle sweeps back laterally. SCM runs down and inward from
  # the side of the skull to the medial clavicle and manubrium.
  let tendon=bell((side-(0.79-0.30*k))/0.19)*ease(2,0,k)*ease(0,0.5,c)
  let notch=bell((k-1.5)/0.60)*centre
  let collar=ease(0.03,0.24,side)*bell((k-1.93+0.24*side)/0.38)
  let hollow=bell((k-1.47)/0.52)*bell((side-0.66)/0.34)
  let clavicle=front*(8.0*collar-5*notch-5*hollow)+5*tendon
  let (a,b)=m.bladeArc(q)
  let lat=k-3.98+3.5*sin(b)
  let blade=bell((side-sin(a)-0.29*sin(q.rotation)*lat)/0.30)*bell(lat/1.45)
  let trapezius=bell((side-0.34)/0.29)*bell((k-1.58-1.85*side)/1.63)
  let rearMass=rear*(9*trapezius+12*blade-6*centre*bell((k-3.6)/2.3))
  let shelf=ease(0.25,0.90,side)*bell((k-2.65)/1.12)
  let z=(bow+nape+(bow-nape)*c)*0.5+m.ribContour(s,c,k)+chest+clavicle-rearMass
  let excursion=motion*(ease(0.55,2.75,k)*bell((k-3.2)/(2.15-0.65*c))*side*side)
  vec3((half+4*p.breath*rib)*s,-y+3*shelf+2*collar*front,z)+excursion+
    m.muscleSurface(p,s,c,k)*ease(1.75,3.8,k)

func torsoPoint(m:BlockSize,p:TorsoPose,a,k:float32,soft=false,anatomy=true):Point[Local] =
  ## `soft` adds the deltoid and trapezius. `anatomy` also reshapes the neck and
  ## upper chest to match a simulated body. Coat patterns without one are drafted
  ## on the plain yoke, and the lower neckline stretched them by up to 70%.
  let s=sin(a)
  let c=cos(a)
  let side=abs(s)
  let h=spline([109'f32,140,160,176,209,262,321,378,435,493,571,660,757],k)+
    (m.drop-207)*ease(0.12,2.74,k)+m.length*ease(3,11,k)
  let drop=spline([34'f32,29,27,23,16,7,3,0,0,0,0,0,0],k)
  let shoulder=ease(0,2.9,k)*bell((k-3)/2.1)
  let lift=sin(p.stance.arms[int(s>0)].swing)*side*shoulder*(1-p.stance.shoulders[int(s>0)].link)
  let y=h+drop*c+girdle(k,c)-20*lift-p.brace*(5+s*1.8)*shoulder
  let rib=bell((k-5.9)/2.06)
  let w=spline([51'f32,80,119,m.span-8,m.span,m.chest+8,m.chest,
    m.chest-3,m.waist+2,m.waist,m.waist+11,159+m.hip,161+m.hip],k)+4*p.breath*rib
  let bib=if soft:spline([34'f32,37,47,57,67,m.depth-9,m.depth,m.depth-2,80,82,89,86,85],k)
          else:spline([34'f32,35,37,39,51,m.depth-10,m.depth,m.depth-2,80,82,89,86,85],k)
  let back=if soft:spline([-70'f32,-87,-101,-(m.back*0.47+51),-m.back+4,-m.back,
                           -m.back+5,-m.back+11,-103,-96,-103,-116,-119],k)
           else:spline([-70'f32,-84,-95,-m.back+9,-m.back,-m.back,-m.back+5,
                        -m.back+11,-103,-96,-103,-116,-119],k)
  let pec=bell((side-0.40)/0.40)
  let shape=max(0'f32,c)*((7*pec-2*bell(s/0.18)+9*p.breath)*rib+
    m.projection*((0.51+0.65*pec)*bell((k-6.33)/1.03)-0.29*bell((k-8)/1.32)))-
    max(0'f32,-c)*8*bell((side-0.52)/0.33)*bell((k-4.45)/1.61)
  let z=(bib+back+(bib-back)*c)*0.5+32*lift+shape+m.ribContour(s,c,k)
  var d=m.shoulderSurface(p.stance,s,c,k)+m.waistContour(s,c,k,p.breath)
  if soft:d=d+m.muscleSurface(p,s,c,k)
  var q=vec3(w*s,-y,z)+d
  if soft and anatomy and k<6:
    let upper=m.cervicothoracic(p,s,c,k)
    q=upper+(q-upper)*ease(4.85,6,k)
  q[2]+=m.waistDepth(c,k)
  p.stance.pivot(Point[Local](q*0.001))

const
  drapeStep* = 100 # 480 Hz on the scene clock
  drapeCols* = 40
  waistRow* = 18 # natural waist, above the garment-specific skirt
  drapeRows* = 22 # intervals, including two intervals per pattern station
func angle(i:int):float32 = -Turn*(i mod drapeCols).float32/drapeCols.float32
func station(i:int):float32 = (i div drapeCols).float32*11/drapeRows.float32

# Seven closed courses from the rib cage to the pelvic seam. Divide each
# triangular prism into three tetrahedra, sharing diagonals across wedges.
const
  ribRow=12
  courses=waistRow-ribRow+1
  axisStart=courses*drapeCols
  wallStart=ribRow*drapeCols
  abdominalCells=block:
    var cells:array[(courses-1)*drapeCols*3,Tetrahedron]
    for row in 0..<courses-1:
      let core=axisStart+row
      for col in 0..<drapeCols:
        let a=row*drapeCols+col
        let b=row*drapeCols+(col+1) mod drapeCols
        cells[3*a]=[core,a,b,b+drapeCols]
        cells[3*a+1]=[core,a,a+drapeCols,b+drapeCols]
        cells[3*a+2]=[core,core+1,a+drapeCols,b+drapeCols]
    cells
  attachments=block:
    var fixed:array[axisStart+courses,bool]
    for i in 0..<fixed.len:
      fixed[i]=i<drapeCols or i>=axisStart-drapeCols
    fixed

type AbdominalGrid=array[axisStart+courses,Vec3]

func locateAxis(grid:var AbdominalGrid) =
  for row in 0..<courses:
    var centre:Vec3
    for j in 0..<drapeCols:centre=centre+grid[row*drapeCols+j]
    grid[axisStart+row]=centre*(1'f32/drapeCols)

func abdominalWall(m:BlockSize,soft:bool):Solid =
  if not m.fittedHips:return
  let neutral=TorsoPose(breath:0.5)
  var grid:AbdominalGrid
  for i in 0..<axisStart:
    grid[i]=m.torsoPoint(neutral,angle(i),station(wallStart+i),soft).rawVec3
  grid.locateAxis()
  elasticSolid(grid,abdominalCells,attachments,1000,16500,600000)

func supportAbdomen(wall:Solid,points:var seq[Point[Local]]):AbdomenStats =
  # Quasi-static XPBD. Solve from the current pose at every contact sample
  # so shutter order cannot change the response. The moving central axis
  # follows the spine, leaving the five intermediate skin rings free.
  var grid:AbdominalGrid
  for i in 0..<axisStart:grid[i]=points[wallStart+i].rawVec3
  grid.locateAxis()
  result.predictedRatio=wall.measure(grid).totalRatio
  let solved=wall.project(grid,1'f32/60,8)
  result.totalRatio=solved.totalRatio
  result.minRatio=solved.minRatio
  result.maxRatio=solved.maxRatio
  for i in drapeCols..<axisStart-drapeCols:
    let delta=grid[i]-points[wallStart+i].rawVec3
    result.travelMm=max(result.travelMm,1000*length(delta))
    points[wallStart+i]=Point[Local](grid[i])

# Cut the jacket on either side of centre front. The closed shirt retains
# the complete circle. Both layers use identical material coordinates.
const frontCols=2
const openAngle=Turn*frontCols.float32/drapeCols.float32

func coatColumns(p:CoatPattern):int =
  if p.released:drapeCols-2*frontCols+1 else:drapeCols

func shirtIndexAt(p:CoatPattern,i:int):int =
  if not p.released:return i
  let width=p.coatColumns
  (i div width)*drapeCols+frontCols+i mod width

func garmentColumns*(frame:DrapeFrame):int =
  ## Width of one row of solved outer particles. An open front has no centre columns.
  frame.pattern.coatColumns

func abdominalProfile*(frame:DrapeFrame,column=0):array[courses,tuple[bodyMm,coatMm:float32]] =
  ## Signed recess in the parent YZ plane at each half station. Measure
  ## each layer against its own chest-to-waist chord. Positive is inward.
  ## Column zero is centre front, with negative columns wrapping at the seam.
  if frame==nil or frame.body.len<(waistRow+1)*drapeCols or
      frame.garment.len<(waistRow+1)*frame.garmentColumns:
    raise newException(ValueError,"Expected a complete torso surface")
  let col=(column mod drapeCols+drapeCols) mod drapeCols
  let outer=if frame.pattern.released:col-frontCols else:col
  if outer notin 0..<frame.garmentColumns:
    raise newException(ValueError,"No coat at this column of the open front")
  func recess(points:seq[Point[Local]],row,width,slot:int):float32 =
    let start=wallStart div drapeCols*width+slot
    let top=points[start]
    let low=points[waistRow*width+slot]
    let q=points[start+row*width]
    if abs(top.y-low.y)<1e-5:
      raise newException(ValueError,"Expected a vertical chest to waist span")
    let fraction=(q.y-low.y)/(top.y-low.y)
    1000*(blend(low.z,top.z,fraction)-q.z)
  for row,r in result.mpairs:
    r=(recess(frame.body,row,drapeCols,col),recess(frame.garment,row,frame.garmentColumns,outer))

func armBasis(p:Stance,i:int):tuple[axis,front,lateral:Vec3] =
  # Orthonormal frame on the straight humerus. Follow the same rotation
  # as the bone, without the sleeve's elbow fillet or spine shear.
  let side=2*i.float32-1
  let arm=p.arms[i]
  let spread=0.137'f32+arm.outward
  let front=vec3(0,sin(arm.swing),cos(arm.swing))
  let down=vec3(0,-cos(arm.swing),sin(arm.swing))
  let right=vec3(1,0,0)
  let axis=down*cos(spread)+right*(side*sin(spread))
  let lateral=right*cos(spread)-down*(side*sin(spread))
  (axis,front,lateral)

func humeralPoint(m:BlockSize,p:Stance,i:int,skin:ArmTissue,a,u:float32,extra=0'f32):Point[Local] =
  let (axis,front,lateral)=p.armBasis(i)
  let side=2*i.float32-1
  let socket=m.armCenter(p,i,m.drop)
  let radius=skin.skinRadius(u,cos(a),side*sin(a))+extra
  let radial=front*cos(a)+lateral*sin(a)
  p.rigidArm(socket,Point[Local](socket.rawVec3+axis*(u*m.arm*0.001)+radial*radius))

include ./humanwall

func hipBreadth*(frame:DrapeFrame):float32 =
  ## The fitted block's full hip width, in metres before garment ease.
  (159+frame.size.hip)*0.002

func seatDepth*(frame:DrapeFrame):float32=frame.size.lower.depth
func thighGirth*(frame:DrapeFrame):float32=frame.size.lower.girth

proc waistForm*(frame:TorsoSection):Mesh =
  ## Actual contact surface down to the natural waist. The skirt rows
  ## below it are garment supports, not part of the upper torso.
  if frame.body.len<(waistRow+1)*drapeCols:
    raise newException(ValueError,"Missing waist section")
  patch(drapeCols,waistRow,proc(u,v:float32):Point[Local]=
    frame.body[int(round(v*waistRow))*drapeCols+int(round(u*drapeCols))],true)

proc waistForm*(frame:DrapeFrame):Mesh=frame.torsoSection.waistForm

func fitted(cut:CoatCut,m:BlockSize,p:TorsoPose,pattern:CoatPattern):Fit =
  Fit(pattern:pattern,cut:cut,size:m,stance:p.stance,breath:p.breath,brace:p.brace)

# The anatomical wrist lies 17 mm below the hand rig origin. The end of
# the sleeve sits a little farther up the forearm, leaving room for a cuff.
func reachArm(m:BlockSize,p:TorsoPose,reach:SleeveReach,t:Tick,shift=vec3(0,0,0)):BentArm =
  let target=reach.track(t)
  let i=int(reach.left)
  result.hand=translation[Local,Local](shift)*target.hand
  result.side=i*2-1
  result.shoulder=p.stance.pivot(armCenter(m,p.stance,i,m.drop)).rawVec3
  result.wrist=apply(result.hand,localPoint(0,-0.017,0)).rawVec3
  let ik=solveTwoLinkIk(result.shoulder,result.wrist,target.pole.rawVec3,
    m.arm*0.001,m.forearmLength,0.035,2.53)
  if ik.issues.len>0 or ik.value.residualDistM>0.00001 or inverse(target.hand).issues.len>0:
    raise newException(ValueError,"Unreachable or invalid hand at tick " & $int64(t))
  result.elbow=ik.value.elbowPos
  result.bend=ik.value.elbowAngleRad.float32
  # Keep the fillet outside the thickest inside fold. A dense material
  # grid needs room for several distinct rows on the inside of the bend.
  result.radius=if reach.motor!=nil:min(0.067'f32,0.00084*m.arm/tan(result.bend*0.5)) else:0.056'f32
  result.upper=unit(result.elbow-result.shoulder)
  result.lower=unit(result.wrist-result.elbow)
  result.axis=unit(cross(result.upper,result.lower))

proc prepareReach*(hand:Mesh,track:HandTrack,left=false,contact=true):SleeveReach =
  ## Start from the relaxed hand. Sample its palmar
  ## envelope once. Move the resulting pads with the exact rendering pose.
  if hand==nil or hand.vertices.len==0 or track==nil:
    raise newException(ValueError,"Expected a posed hand and a reach track")
  result=SleeveReach(track:track,left:left,contact:contact)
  # Project the forward-most vertex of each occupied 11 mm bin onto a
  # rounded pad. Leave the proximal forearm to the cuff and sleeve.
  const pitch=0.011'f32
  result.vertexCount=hand.vertices.len
  var bins=initOrderedTable[(int,int),int]()
  for i,point in hand.vertices:
    let q=point.rawVec3
    if q[1] < -0.025:continue
    let key=(int(floor(q[0]/pitch)),int(floor(q[1]/pitch)))
    if key notin bins or q[2]>hand.vertices[bins[key]].z:bins[key]=i
  for i in bins.values:
    let q=hand.vertices[i].rawVec3
    result.indices.add i
    result.pads.add Point[Local](q-vec3(0,0,0.010))
  if result.pads.len==0:raise newException(ValueError,"No palm vertices above wrist")

func motion(shape:FingerShape,amount:array[5,float32]):Vec3 =
  for i in 0..4:result=result+shape.delta[i]*amount[i]

proc articulate*(reach:SleeveReach,openHand:Mesh,bent:array[5,Mesh],track:CurlTrack) =
  ## Five bind-compatible FK targets, thumb through little finger. Each
  ## target moves only its own digit. Sample the same shapes for pads and skin.
  if reach==nil or reach.motor!=nil or openHand==nil or track==nil or openHand.vertices.len!=reach.vertexCount:
    raise newException(ValueError,"Expected a bound hand and curl cues")
  # Subdivision chooses the shorter diagonal of each posed quad. The
  # cast's material UVs and vertex order stay constant across those flips.
  var shapes=newSeq[FingerShape](reach.vertexCount)
  for j,target in bent:
    if target==nil or target.uv!=openHand.uv or
        target.vertices.len!=reach.vertexCount:
      raise newException(ValueError,"Finger topology changed")
    var peak=0'f32
    for i,p in target.vertices:
      let d=(p-openHand.vertices[i]).rawVec3
      shapes[i].delta[j]=d
      peak=max(peak,length(d))
    if peak<0.001:raise newException(ValueError,"Finger target has no bend")
    for shape in shapes.mitems:
      let weight=length(shape.delta[j])/peak
      if weight>shape.weight:
        shape.weight=weight
        shape.finger=j
  reach.shapes=shapes
  reach.curls=track

proc actuate*(reach:SleeveReach,motor:DriveHand) =
  if reach==nil or motor==nil or reach.curls!=nil:raise newException(ValueError,"Expected an unbound reach and hand motors")
  reach.motor=motor

func bendSpan(a:BentArm):float32 = a.radius*tan(a.bend*0.5)

func armSection(a:BentArm,k:float32):tuple[centre,inside:Vec3] =
  # A circular fillet keeps the cross sections perpendicular to both bones.
  # Its radius exceeds the radius inside the elbow so the folds cannot invert.
  let inward=cross(a.axis,a.upper)
  let span=a.bendSpan
  let fromElbow=a.elbow-a.upper*span
  if k<=2:
    return (a.shoulder-a.upper*(0.053*(1-k*0.5)),inward)
  if k<6:
    return (a.shoulder+(fromElbow-a.shoulder)*((k-2)/4),inward)
  if k<8:
    let theta=(k-6)*0.5*a.bend
    let normal=inward*cos(theta)-a.upper*sin(theta)
    return (fromElbow+(inward-normal)*a.radius,normal)
  let base=a.elbow+a.lower*span
  (base+(a.wrist-a.lower*0.017-base)*((k-8)/4),cross(a.axis,a.lower))

func reachingSleeve(a:BentArm,angle,k:float32):Point[Local] =
  let (centre,inside)=a.armSection(k)
  let c=cos(angle)
  let s=sin(angle)
  let radius=spline([0.005'f32,0.046,0.060,0.059,0.055,0.051,0.048,0.047,
    0.047,0.048,0.044,0.038,0.035],k)
  let crush=bell((k-7)/1.65)*ease(-0.64,0.91,c)*a.bend
  let t=k+0.22*s+0.12*sin(2*angle+0.6*k)
  # Compression spreads from the inside elbow around both sides. The
  # elbow tip remains taut. Break up the long channel down the forearm.
  let sides=bell(c/0.80)
  let fan=0.0015*a.bend*sides*(
    crease((t-5.84-0.65*s-0.31*c)/0.29)+
    1.12*crease((t-6.67-0.36*s+0.39*c)/0.19)+
    crease((t-7.73+0.19*s-0.55*c)/0.25)+
    0.92*crease((t-8.46-0.45*s+0.29*c)/0.27))
  let fold=fan+crush*(0.0026*crease((t-6.41)/0.21)+0.0021*crease((t-7.28)/0.24)-
    0.0036*bell((k-7)/0.95))+
    0.0035*crease((t-4.33)/0.27)+0.0026*crease((t-9.55)/0.31)+
    0.0014*sin(8*angle+0.8*k)*ease(0,2,k)+
    0.0017*bell((k-9.6)/1.74)*sin(6*angle+0.4*k+0.52*sin(2.7*k))+
    0.002*bell((k-3.21)/1.26)*sin(5*angle+2.22*k)
  let relief=1-0.58*ease(0.056,0.063,a.radius)*bell((k-7)/2.2)
  Point[Local](centre+(inside*c-a.axis*s)*(radius+fold*relief))

proc attachReach(system:var System,reach:SleeveReach,m:BlockSize,pose:TorsoTrack) =
  # Every pad resolves against the same coat triangles as the body solve.
  # Use a factory per callback so closure captures never alias loop indices.
  func palm(point:Point[Local]):PathFn =
    result=func(t:Tick):Point[Local]=
      let at=Tick(max(0'i64,int64(t)))
      apply(pose(at).collar*reach.track(at).hand,point)
  func forearm(k:float32):PathFn =
    result=func(t:Tick):Point[Local]=
      let at=Tick(max(0'i64,int64(t)))
      let p=pose(at)
      apply(p.collar,Point[Local](m.reachArm(p,reach,at).armSection(k).centre))
  for p in reach.pads:system.faceSphere(palm(p),metres(0.0139),0.56)
  for j in 0..10:
    let k=7+0.5*j.float32
    let r=spline([0.048'f32,0.049,0.051,0.047,0.041,0.038],k-7)
    system.faceSphere(forearm(k),metres(r),0.34)

const
  fittingSleeves* = SleeveCloth(columns:16,rows:22,stretch:0.00008,flex:0.016)
  tailoredSleeves* = SleeveCloth(columns:24,rows:44,reserve:0.55,stretch:0.00004,flex:0.014,stretchLimit:0.065)
  cuffStart=1'f32 # sewn cap above the first free ring

func plainSleeve(f:Fit,side,a,k:float32,allowanceMm= -1'f32):Point[Local]

func draft(f:Fit,a,k:float32,extra=0'f32):Point[Local]

func sleeveGuide(f:Fit,arm:BentArm,side,a,k:float32):Point[Local] =
  # Sew the first loop onto the moving coat. Loft to the upper arm,
  # matching the direction of the free cloth below the cap.
  let active=arm.side==int(side)
  template section(at:float32):Point[Local] =
    (if active:arm.reachingSleeve(a,at) else:f.plainSleeve(side,a,at))
  let endAt=if active:5.2'f32 elif f.pattern.sliding:5.36'f32+0.62*ease(0,-0.85,side*sin(a)) else:5.0'f32
  if k>=endAt:return section(k)
  # Carry the sleeve's front around the armhole as it turns into the
  # roof of a raised arm. Re-index the same sewn loop, never pull its
  # front edge straight through the deltoid. Mirror for the other arm.
  let swing=if active:arm.upper[2] else:f.stance.arms[int(side>0)].swing
  let lift=if f.pattern.sliding and not active:ease(0.12,0.86,abs(swing)) else:0'f32
  let clock=side*clamp(swing,-1.35'f32,1.35'f32)*lift
  var across=sin(a+clock)
  var front=cos(a+clock)
  if active:
    # Transport the torso's axes onto the plane perpendicular to the
    # humerus. Elbow roll must not spin the attachment around the chest.
    let radial=cross(arm.axis,arm.upper)*front-arm.axis*across
    let turn=f.stance.turn
    let x=vec3(cos(turn),0,-sin(turn))
    let z=vec3(sin(turn),0,cos(turn))
    let down=cross(x,z)
    let tilt=cross(down,arm.upper)
    let flat=radial-cross(tilt,radial)+cross(tilt,cross(tilt,radial))*(1/
      max(0.001'f32,1+dot(down,arm.upper)))
    across=dot(flat,x)
    front=dot(flat,z)
  let cut=f.pattern
  let lateral=side*across
  let notch=if cut.sliding:0.124*ease(0.36,-0.72,lateral) else:0'f32
  let pitch=if cut.shaped:0.13*ease(-0.25,0.83,lateral) else:0'f32
  let theta=side*(Turn/4-cut.scye*front*(0.98-0.26*lateral+notch-pitch))
  let balance=if cut.shaped:0.19*front*front else:0'f32
  let row=blend(cut.crown,cut.underarm,0.5*(1-lateral))+balance-
    notch*2.2*front*front
  let seam=f.draft(theta,row,-0.55).rawVec3
  let edge=section(endAt).rawVec3
  let tangent=if active:arm.upper*length(edge-seam)
    elif cut.sliding:
      # Limit the slope on the shorter inner arc. Keep elbow creases
      # out of this derivative so they cannot turn the cap inside out.
      let dir=edge-section(endAt-0.64).rawVec3
      dir*min(5.4'f32,1.3*length(edge-seam)/max(0.0001'f32,length(dir)))
    else:(edge-section(endAt-0.7).rawVec3)*(1.9+1.25*lateral)
  let t=k/endAt
  let head=max(0'f32,lateral)
  var reach=vec3(side*(0.044+0.112*head+0.093*min(0'f32,lateral)),
    -0.053-0.084*front*front,0.022*front)
  if cut.shaped and not active:
    reach[0]*=0.70
    reach[1]-=0.006*head
    reach[2]+=0.037*front
  if lift>0:
    let forward=if swing>0:1'f32 else: -1'f32
    let roof=cos(a)*forward
    let outside=side*sin(a)
    # Blend axial travel with outward roll over the head of the humerus.
    # In mid swing the crown still needs both forward and upward support.
    let angle=abs(swing)
    let depart=vec3(side*(0.034+0.148*outside),
      0.202*roof*sin(angle)-0.092*cos(angle)+0.014,
      forward*(0.175*sin(angle)+0.18*roof*cos(angle)))
    reach=reach+(depart-reach)*lift
  let direction=f.stance.pivot(Point[Local](reach)).rawVec3-
    f.stance.pivot(localPoint(0,0,0)).rawVec3
  # A little excess length rolls over the seam. The bias creases run
  # from the armpit towards the outer arm as the elbow swings forward.
  let bias=k+0.92*lateral-0.65*front*swing+0.28*side*front
  let roll=if cut.shaped:0.0009*bell((k-0.54)/0.42) else:0.0018*bell((k-0.45)/0.26)
  let easeFold=if cut.shaped:
      0.0022*crease((k-4.35+side*0.24+1.5*lateral+0.53*swing)/0.41)*
        bell((front-0.77)/0.48)*ease(0.7,-0.3,lateral)
    else:0'f32
  let fullness=roll+easeFold+
    (0.0029+0.0021*swing)*bell((lateral+0.05)/0.79)*(
      crease((bias-1.83)/0.42)+0.8*crease((bias-3.46)/0.55))
  let radial=if active:cross(arm.axis,arm.upper)*cos(a)-arm.axis*sin(a)
    else:vec3(sin(a+f.stance.turn),0,cos(a+f.stance.turn))
  # Keep the ends stitched. The bias gusset opens into a shallow tent
  # as the upper arm abducts, with two smaller folds when compressed.
  let open=if active:clamp(side*arm.upper[0]+0.38*arm.upper[2],0'f32,1'f32)
    else:clamp(0.137+f.stance.arms[int(side>0)].outward+0.24*swing,0'f32,1'f32)
  let insert=cut.shoulder.gusset*0.001*ease(0.25,-0.96,lateral)*sin(PI.float32*t)^2
  let fold=(1-open)*0.37*crease((t-0.44-0.17*front)/0.18)
  let give=vec3(0,-0.19-0.31*open,0)+radial*(0.5*abs(front)+0.65*fold)
  Point[Local](seam+(edge-seam)*(t*t*(3-2*t))+give*insert+
    (direction*(1-t)-tangent*t)*(t*(1-t))+
    radial*(fullness*ease(0,0.36,k)*ease(endAt,endAt-1,k)))


func armSupportPoint(f:Fit,side:int,skin:ArmTissue,a,k:float32,extra=0'f32):Point[Local] =
  # Sample the underside farther along the bone to leave the armpit open.
  # Join the existing articulated elbow and wrist below the muscle bellies.
  # The articulated lower arm has the same dimensions under every
  # garment. Taper the upper allowance into a narrower elbow and cuff.
  template lowerArm:Point[Local] =
    f.plainSleeve(side.float32,a,k,extra*1000)
  if k>=6.5:return lowerArm
  let i=int(side>0)
  let swing=f.stance.arms[i].swing
  let under=ease(0.25,-0.95,side.float32*sin(a+side.float32*swing))
  var u=spline([0.025'f32,0.15,0.28,0.425,0.60,0.81,0.94],k-1)
  if f.pattern.sleeveEase>0:
    # The opening descends from the shoulder to the axilla. Lay the
    # first free course below that line, then spread the taper over
    # the upper arm without reversing any longitudinal yarns.
    let outer=side.float32*sin(a)
    let drop=(f.pattern.underarm-f.pattern.crown)*0.18
    let start=0.055+drop*(1-outer)*0.5
    u+=(start-0.025)*max(0'f32,1-u/0.94)
  else:
    u+=0.22*under*ease(4.8,1,k)
  result=f.size.humeralPoint(f.stance,i,skin,a,u,extra)
  if k>5.38:
    result=lerp(result,lowerArm,ease(5.38,6.5,k))

func guidedSleeve(m:BlockSize,cut:CoatCut,pose:TorsoTrack,reach:SleeveReach,
                  side:int,cloth:SleeveCloth,pattern:CoatPattern,tissue:ArmTrack):SurfaceTrack =
  let sleeveCols=cloth.columns
  let sleeveRows=cloth.rows
  result=func(t:Tick):seq[Point[Local]]=
    let at=Tick(max(0'i64,int64(t)))
    let p=pose(at)
    let active=reach!=nil and (side>0)==reach.left
    let arm=if active:m.reachArm(p,reach,at) else:BentArm()
    let f=fitted(cut,m,p,pattern)
    let skin=if tissue!=nil:tissue(at,int(side>0)) else:ArmTissue()
    result=newSeq[Point[Local]]((sleeveRows+1)*sleeveCols)
    for j in 0..sleeveRows:
      let k=cuffStart+(pattern.sleeveEnd-cuffStart)*j.float32/sleeveRows.float32
      for i in 0..<sleeveCols:
        let a= -Turn*i.float32/sleeveCols.float32
        # For reaches and large turns, rotate the support inside the
        # cap. A short edge in the folded underarm can otherwise collapse
        # when the spine turns. Apply solved travel to the sewn surface
        # in sleeve(), keeping the first ring attached to the moving coat.
        let q=if active:arm.reachingSleeve(a,k)
          elif tissue!=nil:f.armSupportPoint(side,skin,a,k,0.0014)
          elif cloth.armSupport or pattern.sliding:f.plainSleeve(side.float32,a,k)
          else:f.sleeveGuide(arm,side.float32,a,k)
        result[j*sleeveCols+i]=apply(p.collar,q)

proc simulateSleeves(system:var System,rig:DrapeRig,coat:Fabric) =
  # The response particles store relative motion around the directed pose.
  # Both tubes, the wrist and all finger contacts share the coat's clock.
  let reach=rig.reach
  let fraction=(rig.pattern.sleeveEnd-cuffStart)/11
  if fraction<1:
    rig.fabric.rows=max(11,round(rig.fabric.rows.float32*fraction).int)
  let cloth=rig.fabric
  let sleeveCols=cloth.columns
  let sleeveRows=cloth.rows
  if sleeveCols notin 8..64 or sleeveRows notin 11..88 or not (cloth.reserve in 0'f32..1'f32):
    raise newException(ValueError,"Invalid sleeve discretization")
  for side in [-1,1]:
    let idx=int(side>0)
    let active=reach!=nil and (side>0)==reach.left
    let driver=system.responseNode(0.24,640,21)
    rig.arms[idx]=driver
    let guide=guidedSleeve(rig.size,rig.cut,rig.pose,reach,side,cloth,rig.pattern,rig.armTrack)
    rig.guides[idx]=guide
    let initial=guide(Tick(0))
    let inside=rig.pattern.inner
    let paired=rig.armTrack!=nil and inside.sleeves!=ShirtSleeve()
    let gap=if paired:inside.sleeves.gap else:0'f32
    var rest=initial
    var shirtRest:seq[Point[Local]]
    if rig.armTrack!=nil:
      # Cut both tubes on the same relaxed arm, independently of pose zero.
      let p=TorsoPose(collar:identity[Local,Local]())
      let fit=fitted(rig.cut,rig.size,p,rig.pattern)
      let skin=upperArmTissue(rig.size.arm,rig.armTrack(Tick(0),idx).armScale,0,0.24,default(ArmLoads))
      let easeM=if rig.pattern.sleeveEase>0:rig.pattern.sleeveEase*0.001
                elif rig.cut==pullover:0.005'f32 else:0.009'f32
      for j,x in rest.mpairs:
        let k=cuffStart+(rig.pattern.sleeveEnd-cuffStart)*(j div sleeveCols).float32/sleeveRows.float32
        let a= -Turn*(j mod sleeveCols).float32/sleeveCols.float32
        # Release the allowance progressively below the sewn sleeve head.
        let free=ease(1,3,k)
        x=fit.armSupportPoint(side,skin,a,k,blend(0.0014,easeM,free))
        if paired:
          shirtRest.add fit.armSupportPoint(side,skin,a,k,blend(0.0014,inside.sleeves.ease,free))
          # Grade the entire outer course, including the cuff, over the
          # inner fabric. Its thickness is separate from the cut's ease.
          let far=fit.armSupportPoint(side,skin,a+Turn/2,k,blend(0.0014,easeM,free))
          x=Point[Local](x.rawVec3+unit((x-far).rawVec3)*gap)
    proc sew(system:var System,points:seq[Point[Local]],swatch:Swatch,mass:float32):Fabric =
      let pattern=patch(sleeveCols,sleeveRows,proc(u,v:float32):Point[Local]=
        points[round(v*sleeveRows.float32).int*sleeveCols+round(u*sleeveCols.float32).int],true)
      let compliance=cloth.stretch*swatch.stretchScale
      result=system.fabric(pattern,mass=mass*swatch.massScale,stretch=compliance,
        flex=cloth.flex*swatch.flexScale)
      if rig.armTrack!=nil and rig.pattern.sleeveEase>0:
        for row in 1..sleeveRows:
          for col in 0..<sleeveCols:
            let i=row*sleeveCols+col
            let next=(row-1)*sleeveCols+(col+1) mod sleeveCols
            system.connect(result.node(i),result.node(next),compliance,kind=diagonal)
            # Reinforce both grain directions to resist diagonal sawteeth.
            let across=row*sleeveCols+(col+2) mod sleeveCols
            system.connect(result.node(i),result.node(across),0.00006*swatch.flexScale,kind=bending)
            if row>=2:
              system.connect(result.node(i),result.node(i-2*sleeveCols),0.00010*swatch.flexScale,kind=bending)
    var lining:seq[Particle]
    if paired:
      rig.innerArms[idx]=sew(system,shirtRest,inside.cloth,0.058)
      for j in 0..<initial.len:lining.add rig.innerArms[idx].node(j)
    let panel=sew(system,rest,rig.swatch,0.133*fraction)
    rig.sleevePanels[idx]=panel
    var weights,limits,reserve:seq[float32]
    for i in 0..<initial.len:
      let k=cuffStart+(rig.pattern.sleeveEnd-cuffStart)*(i div sleeveCols).float32/sleeveRows.float32
      reserve.add cloth.reserve*ease(2.4,5.6,k)*ease(11.5,8.2,k)
      weights.add ease(1,12,k)
      let free=ease(1,3,k)*ease(12,10.6,k)
      if rig.armTrack!=nil:
        limits.add 0.00035+(0.009+0.007*ease(7,5,k))*free
      else:limits.add 0.00035+0.009*free
    if paired:
      # The shirt slides on the arm. Jacket compression and drag return
      # through the shirt to the same yielding arm driver on each step.
      var innerLimits:seq[float32]
      for travel in limits.mitems:
        innerLimits.add 0.0003+0.42*travel
        travel+=gap
      let inner=rig.innerArms[idx]
      system.drapeOver(inner,guide,initial,clearance=metres(0),travel=metres(0.012),
        friction=0.32*inside.cloth.frictionScale)
      system.followPanel(inner,driver,weights,innerLimits,reserve,cloth.stretchLimit)
    system.drapeOver(panel,guide,initial,clearance=metres(gap),travel=metres(0.019),
      friction=0.24*rig.swatch.frictionScale,lining=lining,exchange=paired)
    system.followPanel(panel,driver,weights,limits,reserve,cloth.stretchLimit)
    if active and reach.contact:
      func zero(t:Tick):Point[Local]=localPoint(0,0,0)
      # Contact actual free forearm particles against coat triangle interiors.
      # Exclude the sewn shoulder. Surface weights transmit load to the arm.
      for j in ((6*sleeveRows+10) div 11)..sleeveRows:
        for col in 0..<sleeveCols:
          inc rig.sleeveGuards
          system.reactiveSphere(coat,zero,metres(if reach.motor!=nil:0.0075 else:0.0055),panel.node(j*sleeveCols+col),0.34)

proc bindDigits(system:var System,rig:DrapeRig,coat:Fabric) =
  let r=rig.reach
  let pose=rig.pose
  if r.motor!=nil:rig.driven=system.bindMotors(r.motor)
  else:
    for finger in 0..4:rig.digits[finger]=system.responseNode(0.015,155,2.25)
  func mount(t:Tick):Pose =
    let at=Tick(max(0'i64,int64(t)))
    pose(at).collar*r.track(at).hand
  func pad(i:int):PathFn =
    result=func(t:Tick):Point[Local]=
      let at=Tick(max(0'i64,int64(t)))
      var q=r.pads[i]
      if r.curls!=nil:
        q=Point[Local](q.rawVec3+r.shapes[r.indices[i]].motion(r.curls(at)))
      apply(pose(at).collar*r.track(at).hand,q)
  if not r.contact:return
  for i in 0..<r.pads.len:
    if r.motor!=nil:
      let chain=rig.driven.chainAt(r.pads[i].rawVec3+vec3(0,0,0.010))
      if chain.len>0:
        system.hingedSphere(coat,mount,r.pads[i],metres(0.0137),rig.arms[int(r.left)],chain,0.56)
        continue
    let skin=if r.curls==nil:FingerShape() else:r.shapes[r.indices[i]]
    system.reactiveSphere(coat,pad(i),metres(0.0142-0.0009*skin.weight),rig.arms[int(r.left)],0.56,
      rig.digits[skin.finger],skin.weight)

func innerDraft(m:BlockSize,shirt:ShirtPiece,a,k:float32):Point[Local] =
  # Cut once on the neutral body, independent of jacket measurements.
  let width=shirt.easeMm
  let basic=patterns[pullover].withPanelEase(width,width-2,width,width-3,width-2)
  let smooth=Fit(pattern:basic,cut:pullover,size:m).patternPoint(a,k)
  let neck=m.torsoPoint(TorsoPose(),a,k,true)+localOffset(0.006*sin(a),0,0.006*cos(a))
  let reduction=shirt.shortenFront*ease(0,0.75,cos(a))*ease(3.5,9,k)
  lerp(neck,smooth,ease(0,3.5,k))+localOffset(0,0.001*reduction,0)

const bibCols=12
const bibRows=16
const bibStart=0.44'f32
const bibSpan=5.9'f32
const bibAngle=0.94'f32

func separateShirt(f:Fit):bool = f.pattern.sliding and f.cut in {tweed,shawl}

func bibCoord(i:int):tuple[a,k:float32] =
  (bibAngle*(1-2*(i mod (bibCols+1)).float32/bibCols.float32),
    bibStart+bibSpan*(i div (bibCols+1)).float32/bibRows.float32)

proc fitShirt(system:var System,neutral:Fit,pose:TorsoTrack,soft,anatomy:bool):Fabric =
  # A light inset under both lapels. The crew neck stays sewn while
  # the lower edge can move with the sternum inside a small allowance.
  let mesh=patch(bibCols,bibRows,proc(u,v:float32):Point[Local]=
    neutral.patternPoint(bibAngle*(1-2*u),bibStart+bibSpan*v))
  result=system.fabric(mesh,mass=0.043,stretch=0.000014,flex=0.006)
  let m=neutral.size
  let cut=neutral.cut
  let pattern=neutral.pattern
  func shirtAt(i:int):PathFn =
    let (a,k)=bibCoord(i)
    result=func(t:Tick):Point[Local]=
      let p=pose(t)
      apply(p.collar,fitted(cut,m,p,pattern).patternPoint(a,k))
  func chest(t:Tick):seq[Point[Local]] =
    let p=pose(t)
    result=newSeq[Point[Local]]((bibCols+1)*(bibRows+1))
    for i,q in result.mpairs:
      let (a,k)=bibCoord(i)
      q=apply(p.collar,m.torsoPoint(p,a,k,soft,anatomy))
  var start=newSeq[Point[Local]](mesh.vertices.len)
  for i,q in start.mpairs:
    let guide=shirtAt(i)
    q=guide(Tick(0))
    if i<=bibCols:system.pin(result.node(i),guide)
    elif i div (bibCols+1)==bibRows or i mod (bibCols+1) in [0,bibCols]:
      system.guideNode(result.node(i),guide,Tick(0),metres(0.008))
  system.drapeOver(result,chest,start,clearance=metres(0.003),travel=metres(0.034),friction=0.36)

func pressurePatch(i:int):tuple[zone:int,weight:float32] =
  let sector=(i mod drapeCols+2) mod drapeCols
  let w=ease(6,7.4,station(i))*ease(9,8,station(i))
  (sector div 5,w*(1-0.16*float32(abs(sector mod 5-2))))

proc prepareDrape*(cut:CoatCut,build:TorsoBuild,track:TorsoTrack,
                   reach:SleeveReach=nil,sleevePhysics=false,sleeveCloth=fittingSleeves,
                   pattern=patterns[cut],support=ShoulderSupport.basic,swatch=Swatch(),
                   grade=TorsoGrade(),actor:BodyTake=nil,feedback=true,under:SurfaceTrack=nil):DrapeRig =
  ## One cursor per performer and take. Gravity acts in the parent's frame.
  ## Pre-roll the first pose for 0.8 s, including any shutter lead-in.
  pattern.validate()
  checkCollar(cut,pattern)
  if pattern.length!=SleeveLength.full and
      (actor==nil or not sleevePhysics or not sleeveCloth.armSupport or reach!=nil):
    raise newException(ValueError,"Short sleeves need a simulated actor with arm support")
  if track==nil or build==TorsoBuild.byCut:
    raise newException(ValueError,"Expected a torso track and explicit body measurements")
  var blockSize=build.graded(grade)
  if actor!=nil and actor.size!=blockSize:raise newException(ValueError,"Actor and garment grade differ")
  blockSize.independent=actor!=nil
  let m=blockSize
  func pose(t:Tick):TorsoPose =
    result=track(Tick(max(0'i64,int64(t))))
    if actor!=nil:result=actor.plan.articulate(result)
    if not (result.breath in 0'f32..1'f32 and result.brace in 0'f32..1'f32) or
        inverse(result.collar).issues.len>0:
      raise newException(ValueError,"Invalid torso pose")
  let facing=m.fittedHips and cut in {tweed,shawl,uniform}
  let wall=if actor==nil:m.abdominalWall(support!=ShoulderSupport.basic) else:Solid()
  func skin(t:Tick):TorsoSurface =
    let p=pose(t)
    if actor!=nil:
      result.points=actor.bodyLayer(t)
      result.abdomen=actor.frames[actor.bracket(t).a].volume
    let start=result.points.len
    result.points.setLen(drapeCols*(drapeRows+1))
    for i in start..<result.points.len:
      let k=station(i)
      let tail=if cut==shawl:ease(9,11,k)*(0.88-0.12*cos(angle(i))) else:0'f32
      result.points[i]=apply(p.collar,m.torsoPoint(p,angle(i),k+tail,
        support!=ShoulderSupport.basic,anatomy=actor!=nil))
    if actor==nil and m.fittedHips:result.abdomen=wall.supportAbdomen(result.points)
  func clothed(t:Tick):seq[Point[Local]] =
    # Reserve room for a trouser waistband and moving upper thighs.
    # Keep the anatomical surface independent from the clearance shell.
    result=skin(t).points
    if not m.fittedHips:return
    let posed=pose(t)
    let lift=posed.thighLift
    # Front canvas and shirt clearance taper into the waistband.
    if facing:
      for i in wallStart..<waistRow*drapeCols:
        let c=max(0'f32,cos(angle(i)))
        let easeZ=0.010*c*c*ease(6,7.4,station(i))*ease(9.25,8.1,station(i))
        result[i]=result[i]+apply(posed.collar,Direction[Local](vec3(0,0,easeZ)))
    if pattern.sleeveEase>0:
      # A front stay spans the hollow under the pectoral. Build its
      # support in the moving collar frame so turning the actor does
      # not turn the stay into a world-space constraint.
      let back=inverse(posed.collar).value
      for col in 0..<drapeCols:
        let stay=if pattern.princess.band>0:0.17'f32 elif pattern.shaped:1'f32 else:0.62'f32
        let w=ease(0.18,0.64,cos(angle(col)))*stay
        if w==0:continue
        var section:array[6..17,Vec3]
        for row in 6..17:
          section[row]=apply(back,result[row*drapeCols+col]).rawVec3
        for row in 7..16:
          # The upper envelope of chords cannot press into the body.
          let p=section[row]
          var depth=p[2]
          for high in 6..<row:
            let a=section[high]
            for low in row+1..17:
              let b=section[low]
              if a[1]>p[1] and b[1]<p[1]:
                depth=max(depth,blend(a[2],b[2],(a[1]-p[1])/(a[1]-b[1])))
          let j=row*drapeCols+col
          result[j]=result[j]+apply(posed.collar,localOffset(0,0,w*(depth-p[2])))
    for i in waistRow*drapeCols..<result.len:
      let k=station(i)
      let a=angle(i)
      let side=sin(a)
      let front=cos(a)
      let rise=ease(8.5,10.8,k)
      let skirt=if cut==shawl:ease(9.75,11,k) else:0'f32
      let bend=ease(0.24,0.80,lift[int(side>0)])*ease(9.45,11,k)*ease(0,0.64,front)
      let easeX=0.004+(if pattern.sleeveEase>0 and under!=nil:0.005 else:0.011)*rise
      let easeZ=0.004+0.009*rise+0.018*skirt+
        max(0'f32,m.lower.depth-0.19)*0.54*rise
      # Use either the estimated seat allowance or the measured support
      # planes below. Combining them adds the same pelvic depth twice.
      let seat=if actor==nil or under!=nil:0'f32 else:max(0'f32,m.lower.depth-0.19)*0.50*rise*ease(0.1,0.77,-front)
      let liftRoom=if actor==nil:0'f32 else:0.032*bend
      result[i]=Point[Local](result[i].rawVec3+vec3(side*easeX,0.052*bend+liftRoom,
        front*easeZ+0.021*bend+liftRoom*0.32-seat))
      if under!=nil:
        let rear=ease(0,-0.68,front)
        let excess=easeZ-0.005
        result[i]=result[i]+localOffset(0,0,-front*excess*rear)
    if under!=nil:
      # Support planes of the live trouser fabric. A sloping vertical
      # window accounts for motion between the coarse weft courses.
      let pants=under(t)
      for i in waistRow*drapeCols..<result.len:
        let n=vec3(sin(angle(i)),0,cos(angle(i)))
        let q=result[i].rawVec3
        var reach=0'f32
        for v in pants:
          let dy=abs(v.y-q[1])
          if dy>0.105:continue
          let distance=dot(v.rawVec3-q,n)-max(0'f32,dy-0.023)
          reach=max(reach,distance+0.008)
        result[i]=Point[Local](q+n*(reach*max(ease(9,10,station(i)),ease(0.5,0.82,min(lift[0],lift[1])))))
      # A back panel hangs between the ribs and the seat. Its straight
      # grain crosses the lumbar hollow instead of following it inward.
      for col in 0..<drapeCols:
        let rear=ease(0,-0.68,cos(angle(col)))
        if rear==0:continue
        let a=result[12*drapeCols+col]
        let b=result[21*drapeCols+col]
        for row in 13..20:
          let j=row*drapeCols+col
          let q=result[j]
          let v=clamp((a.y-q.y)/max(0.001'f32,a.y-b.y),0'f32,1'f32)
          let limit=a.z+(b.z-a.z)*v+0.007
          result[j]=q+localOffset(0,0,-rear*max(0'f32,q.z-limit))
  func anchorAt(i:int):PathFn =
    result=func(t:Tick):Point[Local]=
      let p=pose(t)
      apply(p.collar,fitted(cut,m,p,pattern).patternPoint(angle(i),station(i)))
  let neutral=Fit(pattern:pattern,cut:cut,size:m)
  let width=pattern.coatColumns
  let restMesh=patch(width-ord(pattern.released),drapeRows,proc(u,v:float32):Point[Local]=
    let a=if pattern.released: -openAngle-u*(Turn-2*openAngle) else: -Turn*u
    let k=11*v
    let q=neutral.patternPoint(a,k)
    # Take excess length out of the front pattern across the ribs.
    # Taper to nothing at each side seam. The moving supports retain
    # their full length, so the cloth settles under a small preload.
    let reduction=pattern.shortenFront*ease(0,0.75,cos(a))*ease(3.5,9,k)
    q+localOffset(0,0.001*reduction,0),not pattern.released)
  var system:System
  var inner:Fabric
  var lining:seq[Particle]
  if pattern.layered:
    let shirt=patch(drapeCols,drapeRows,proc(u,v:float32):Point[Local]=
      m.innerDraft(pattern.inner,-Turn*u,11*v),true)
    let yarn=pattern.inner.cloth
    inner=system.fabric(shirt,mass=0.23*yarn.massScale,stretch=0.000012*yarn.stretchScale,flex=0.012*yarn.flexScale)
    for row in 2..drapeRows:
      for col in 0..<drapeCols:
        let j=row*drapeCols+col
        let across=row*drapeCols+(col+2) mod drapeCols
        system.connect(inner.node(j),inner.node(across),0.00009*yarn.flexScale,kind=bending)
        system.connect(inner.node(j),inner.node(j-2*drapeCols),0.00004*yarn.flexScale,kind=bending)
    var start=clothed(Tick(0))
    func seat(i:int):PathFn =
      let q=shirt.vertices[i]
      result=func(t:Tick):Point[Local]=apply(pose(t).collar,q)
    for i in 0..<start.len:
      if i<drapeCols:
        let anchor=seat(i)
        system.pin(inner.node(i),anchor)
        start[i]=anchor(Tick(0))
    system.drapeOver(inner,clothed,start,clearance=metres(0.003),travel=metres(0.032),friction=0.36*yarn.frictionScale)
    for i in 0..<restMesh.vertices.len:lining.add inner.node(pattern.shirtIndexAt(i))
  let cloth=system.fabric(restMesh,mass=[0.64'f32,0.49,0.54,0.74,0.36][cut.ord]*swatch.massScale,
    stretch=0.000004*swatch.stretchScale,flex=[0.009'f32,0.013,0.006,0.008,0.019][cut.ord]*swatch.flexScale)
  if pattern.frontEase>0:
    # Complete the missing bias direction of the triangular fabric.
    # Cross two courses along each grain to carry the facing over the
    # ribs without tying any free particle to the performer.
    let structured=pattern.sleeveEase>0 and pattern.shaped
    let flex=(if structured:0.000015'f32 else:0.00012'f32)*swatch.flexScale
    for row in 2..drapeRows:
      for col in 0..<width:
        let j=row*width+col
        # No bias or bending constraint may sew the two free edges together.
        if not pattern.released or col+1<width:
          system.connect(cloth.node(j),cloth.node((row-1)*width+(col+1) mod width),0.000006*swatch.stretchScale,kind=diagonal)
        if not pattern.released or col+2<width:
          system.connect(cloth.node(j),cloth.node(row*width+(col+2) mod width),flex,kind=bending)
        system.connect(cloth.node(j),cloth.node(j-2*width),flex,kind=bending)
        if structured and row in 9..20 and cos(angle(pattern.shirtIndexAt(j)))>0.15:
          system.connect(cloth.node(j),cloth.node(j-4*width),flex,kind=bending)
  if pattern.princess.band>0:
    # Stabilize the double thickness along the two seam allowances
    # and waist seam. Both still translate with free cloth particles.
    for row in 4..drapeRows:
      let k=row.float32*0.5
      let col=round(m.princessAngle(k)/Turn*width.float32).int
      for j in [col,width-col]:
        system.connect(cloth.node(row*width+j),cloth.node((row-2)*width+j),
          0.000018*swatch.flexScale,kind=bending)
    for i in 0..<width:
      system.connect(cloth.node(18*width+i),cloth.node(18*width+(i+2) mod width),
        0.000012*swatch.flexScale,kind=bending)
  let p=pose(Tick(0))
  var initial=newSeq[Point[Local]](restMesh.vertices.len)
  for slot in 0..<initial.len:
    let i=pattern.shirtIndexAt(slot)
    initial[slot]=apply(p.collar,fitted(cut,m,p,pattern).patternPoint(angle(i),station(i)))
    let armhole=i mod (drapeCols div 2)==drapeCols div 4 and station(i) in 3'f32..4'f32
    if i<drapeCols:system.pin(cloth.node(slot),anchorAt(i))
    elif pattern.released and slot mod width in [0,width-1]:
      # The folded facing is stiffer at the collar and free at the hem.
      system.guideNode(cloth.node(slot),anchorAt(i),Tick(0),metres(0.008+0.022*ease(3,11,station(i))))
    elif armhole:
      system.guideNode(cloth.node(slot),anchorAt(i),Tick(0),metres(pattern.shoulder.travel*0.001))
    elif (facing or (m.fittedHips and cut==pullover)) and station(i) in 5'f32..9.5'f32 and cos(angle(i))>0.60:
      # Front stays on a tailored facing, stretch recovery on a knit.
      # Allow more travel toward the side panels and free hem.
      let side=abs(sin(angle(i)))
      let taper=ease(0.4,0.86,side)+ease(6,4.5,station(i))+ease(8.5,10,station(i))
      let slack=if under!=nil:0.005+0.008*taper
                else:(if facing:0.0065 else:0.009)+0.022*taper
      system.guideNode(cloth.node(slot),anchorAt(i),Tick(0),metres(slack))
    elif under!=nil and station(i) in 4'f32..9'f32:
      # Limit collapse of the side body between armhole and waist. Keep
      # room for sliding near the armhole, and leave the skirt free.
      let freedom=if pattern.shaped and pattern.sleeveEase>0:0.004+0.004*ease(6.5,4,station(i))
                  else:0.007+0.006*ease(6.5,4,station(i))
      system.guideNode(cloth.node(slot),anchorAt(i),Tick(0),metres(freedom))
    elif pattern.sliding and station(i) in 1.5'f32..3.5'f32:
      # A stay spreads the pull over the yoke instead of crumpling the
      # shirt into a horizontal ridge. Let it slide more near the arm.
      let side=abs(sin(angle(i)))
      if side<0.9:
        let mm=pattern.shoulder.stay+side*side*pattern.shoulder.travel
        system.guideNode(cloth.node(slot),anchorAt(i),Tick(0),metres(mm*0.001))
  func supportTrack(t:Tick):seq[Point[Local]] =
    let q=clothed(t)
    if not pattern.released:return q
    result=newSeq[Point[Local]](width*(drapeRows+1))
    for i,v in result.mpairs:v=q[pattern.shirtIndexAt(i)]
  var thickness:seq[Metres]
  if pattern.layered:
    # The button stand runs over two folded facings and the shirt fasteners.
    # Feather the extra thickness at adjacent columns to avoid a sharp rib.
    # A yoke doubles the cloth across the shoulder blades. The coat slides
    # over the hollow of the spine there, so matched points alone let the
    # surface between them touch the shirt.
    for slot in 0..<initial.len:
      let i=pattern.shirtIndexAt(slot)
      let k=station(i)
      let across=cos(angle(i))
      let yoke=0.004*ease(0.55,0.92,-across)*ease(1,2,k)*ease(4.8,3.6,k)
      var stand=0'f32
      if not pattern.released:
        let facing=ease(0.91,1,across)*ease(0.55,1.7,k)*ease(6,4,k)
        stand=facing*(if pattern.inner.style==ShirtStyle.henley:0.010 else:0.006)
      thickness.add metres(0.008+stand+yoke)
  system.drapeOver(cloth,supportTrack,initial,clearance=metres(if pattern.layered:0.008 else:0.005),
    travel=metres(if cut==shawl:0.091 else:0.046),friction=0.28*swatch.frictionScale,lining=lining,clearanceMap=thickness)
  let supported=if pattern.layered:inner else:cloth
  result=DrapeRig(outerShell:cloth,innerShell:inner,size:m,pattern:pattern,swatch:swatch,fabric:sleeveCloth,reach:reach,pose:pose,skin:skin,cut:cut,build:build)
  if pattern.quarterRise>0:result.trousers=under
  if neutral.separateShirt:result.bib=system.fitShirt(neutral,pose,support!=ShoulderSupport.basic,actor!=nil)
  if actor!=nil and feedback:
    # The free layer already contains base acceleration. These relative
    # degrees of freedom receive only the mass-weighted contact impulses.
    result.compliant=true
    func unloaded(t:Tick):Point[Local]=localPoint(0,0,0)
    for zone,node in result.pads.mpairs:
      node=system.responseNode(actor.plan.fat*24,actor.plan.stiffness,actor.plan.damping)
      # Limit local compression against the deeper fascia in the contact
      # solve. Keep excess displacement on the fabric, off the free take.
      system.guideNode(node,unloaded,Tick(0),metres(0.25*actor.plan.fat))
      var weights=newSeq[float32](drapeCols*(drapeRows+1))
      for i,w in weights.mpairs:
        let patch=pressurePatch(i)
        if patch.zone==zone:w=patch.weight
      system.yieldRegion(supported,node,weights)
  if support==ShoulderSupport.responsive:
    result.soft=true
    func socket(i:int):PathFn =
      result=func(t:Tick):Point[Local]=
        let q=pose(t)
        apply(q.collar,q.stance.pivot(m.armCenter(q.stance,i,m.drop)))
    for side in 0..1:
      let node=system.inertialNode(socket(side),0.46,845,20)
      result.tissue[side]=node
      var weights=newSeq[float32](drapeCols*(drapeRows+1))
      for i,w in weights.mpairs:
        let a=angle(i)
        if int(sin(a)>0)==side and (actor==nil or station(i)<=6):w=shoulderWeight(sin(a),cos(a),station(i))
      system.yieldRegion(supported,node,weights)
      if neutral.separateShirt:
        var facing=newSeq[float32]((bibCols+1)*(bibRows+1))
        for i,w in facing.mpairs:
          let (a,k)=bibCoord(i)
          if int(a>0)==side:w=shoulderWeight(sin(a),cos(a),k)
        system.yieldRegion(result.bib,node,facing)
  if reach!=nil:discard m.reachArm(p,reach,Tick(0))
  if sleevePhysics or (reach!=nil and (reach.curls!=nil or reach.motor!=nil)):
    if actor!=nil and sleeveCloth.armSupport and reach==nil:
      result.armTrack=func(t:Tick,side:int):ArmTissue=actor.armAt(t,side)
    system.simulateSleeves(result,cloth)
    if reach!=nil:system.bindDigits(result,cloth)
  elif reach!=nil and reach.contact:
    system.attachReach(reach,m,pose)
  result.sim=system.simulate(settings(stepTicks=drapeStep,iterations=(if result.guides[0]!=nil:22 else:14),damping=7,
    airDensity=0,checkpointSteps=48,maxCheckpoints=40),start=Tick(-38400))

func neckSeat*(s:Stance):NeckSeat =
  result=NeckSeat(turn:s.turn,bank:s.bank,incline:s.incline)
  for i in 0..1:result.lift[i]=0.027*sin(s.shoulders[i].elevation)

proc fitCollars*(rig:DrapeRig,role:Performer,acting:ActingTrack,duration:Tick,
                 neckwear=pressedLinen) =
  ## Share the shoulders with the coat while the neck follows the head.
  let pose=rig.pose
  func seat(t:Tick):NeckSeat=pose(t).stance.neckSeat
  rig.collars=role.prepareCollars(acting,seat,duration,rig.swatch.massScale,rig.swatch.flexScale,
    stand=rig.cut in {uniform,flight,pullover},easeMm=rig.pattern.collarEase)
  if rig.cut==tweed:rig.accessories=prepareNeckwear(neckwear)

proc sampleCollars*(rig:DrapeRig,t:Tick):CollarFrame =
  ## Inspect sub-frame clearance without advancing hands, torso or sleeves.
  if rig.collars==nil:raise newException(ValueError,"Fit the performer collars first")
  let at=Tick(max(0'i64,int64(t)))
  rig.collars.sampleCollars(at,inverse(rig.pose(at).collar).value)

proc jointTrace*(rig:DrapeRig,t:Tick):FingerLoads =
  ## No mesh build. Use fixed ticks to see contact between film frames.
  if rig.reach==nil or rig.reach.motor==nil:
    raise newException(ValueError,"Expected a motor-driven hand")
  rig.driven.readMotors(rig.sim,rig.sim.sample(Tick(max(0'i64,int64(t)))))

func clearQuarters(panel:var seq[Point[Local]],pants:seq[Point[Local]]) =
  # The rounded front can hang below the body's last contact course.
  # Check the moving trouser surface at the actual hem height. Limit
  # each support plane to its own sector so one thigh can pass the other.
  var pushes:array[drapeCols,float32]
  for col in 0..<drapeCols:
    for row in drapeRows-1..drapeRows:
      let first=row*drapeCols
      let q=panel[first+col].rawVec3
      # Follow the actual seam tangent as the pelvis twists. A radial
      # normal from the rest pose overcorrects on the sides of the hips.
      let across=(panel[first+(col+drapeCols-1) mod drapeCols]-
                  panel[first+(col+1) mod drapeCols]).rawVec3
      let normal=unit(vec3(-across[2],0,across[0]))
      let tangent=vec3(normal[2],0,-normal[0])
      for v in pants:
        let delta=v.rawVec3-q
        if abs(delta[1])>0.055:continue
        let lateral=abs(dot(delta,tangent))
        if lateral>0.055:continue
        let travel=dot(delta,normal)+0.006-14*(delta[1]*delta[1]+lateral*lateral)
        pushes[col]=max(pushes[col],travel)
  for col in 0..<drapeCols:
    let lift=max(pushes[col],0.65*max(pushes[(col+1) mod drapeCols],
      pushes[(col+drapeCols-1) mod drapeCols]))
    if lift<=0:continue
    let a=angle(col)
    for row in waistRow+1..drapeRows:
      let i=row*drapeCols+col
      panel[i]=panel[i]+localOffset(sin(a),0,cos(a))*(lift*ease(waistRow.float32,(drapeRows-1).float32,row.float32))

proc sampleBase(rig:DrapeRig,t:Tick):DrapeFrame =
  let at=Tick(max(0'i64,int64(t)))
  let frame=rig.sim.sample(at)
  let p=rig.pose(at)
  let back=inverse(p.collar).value
  let fit=fitted(rig.cut,rig.size,p,rig.pattern)
  let surface=rig.skin(at)
  result=DrapeFrame(size:rig.size,pattern:rig.pattern,swatch:rig.swatch,fabric:rig.fabric,cut:rig.cut,build:rig.build,body:surface.points,abdomen:surface.abdomen,
    report:rig.sim.report("torso",frame))
  let width=rig.pattern.coatColumns
  if rig.pattern.layered:
    result.layers=rig.sim.layerContact(frame,rig.outerShell)
    for i in 0..<drapeCols*(drapeRows+1):
      let q=frame.position(rig.innerShell.node(i))
      result.shirtSurface.add q
      result.shirtOffset.add apply(back,q).rawVec3
  for i in 0..<width*(drapeRows+1):
    result.garment.add frame.position(rig.outerShell.node(i))
  if rig.collars!=nil:result.collars=rig.collars.sampleCollars(at,back)
  if rig.compliant:
    for i,node in rig.pads:result.reactions[i]=frame.position(node).rawVec3
    for i in wallStart..<waistRow*drapeCols:
      let (zone,w)=pressurePatch(i)
      result.body[i]=Point[Local](result.body[i].rawVec3+result.reactions[zone]*w)
  if rig.soft:
    for i,node in rig.tissue:result.shoulderYield[i]=frame.position(node).rawVec3
    for i,q in result.body.mpairs:
      let a=angle(i)
      if rig.size.independent and station(i)>6:continue
      let w=shoulderWeight(sin(a),cos(a),station(i))
      q=Point[Local](q.rawVec3+result.shoulderYield[int(sin(a)>0)]*w)
  if rig.reach!=nil:
    let r=rig.reach
    let live=rig.guides[0]!=nil
    let shift=if live:frame.position(rig.arms[int(r.left)]).rawVec3 else:vec3(0,0,0)
    result.arm=fit.size.reachArm(p,r,at,apply(back,Direction[Local](shift)).rawVec3)
    result.nominal=fit.size.reachArm(p,r,at)
    if r.motor!=nil:
      let model=rig.driven.sampleHand(rig.sim,frame,result.joints)
      result.solved=model.flesh
      for i,name in ["thumbDist","indexDist","middleDist","ringDist","pinkyDist"]:
        result.tips[i]=model.skeleton.bones[model.skeleton.findBone(name)].endPos
    if r.curls!=nil:
      result.shapes=r.shapes
      result.curls=r.curls(at)
      let inverseHand=inverse(p.collar*result.arm.hand).value
      for j in 0..4:
        result.fingerYield[j]=apply(inverseHand,Direction[Local](frame.position(rig.digits[j]).rawVec3)).rawVec3
    for hit in rig.sim.faceHits(frame,0.00002):
      let hand=if live:hit.obstacle>=rig.sleeveGuards else:hit.obstacle<r.pads.len
      if hand:inc result.handContacts
      else:inc result.sleeveContacts
  for idx,guide in rig.guides:
    if guide==nil:continue
    result.wristYield[idx]=frame.position(rig.arms[idx]).rawVec3
    result.driverOffset[idx]=apply(back,Direction[Local](result.wristYield[idx])).rawVec3
    if rig.armTrack!=nil and rig.pattern.inner.sleeves!=ShirtSleeve():
      result.sleeveLayers[idx]=rig.sim.layerContact(frame,rig.sleevePanels[idx])
      for i in 0..<(rig.fabric.rows+1)*rig.fabric.columns:
        let point=frame.position(rig.innerArms[idx].node(i))
        result.shirtArms[idx].add point
        result.innerSleeve[idx].add apply(back,point).rawVec3
    for i,q in guide(at):
      let x=frame.position(rig.sleevePanels[idx].node(i))
      if rig.armTrack!=nil:
        let k=cuffStart+(rig.pattern.sleeveEnd-cuffStart)*(i div rig.fabric.columns).float32/rig.fabric.rows.float32
        result.armSkin[idx].add Point[Local](q.rawVec3+result.wristYield[idx]*ease(1,12,k))
        result.solvedSleeve[idx].add apply(back,x).rawVec3
      result.sleevePoints[idx].add x
      result.sleeveOffset[idx].add apply(back,x-q).rawVec3
  if fit.separateShirt:
    for i in 0..<(bibCols+1)*(bibRows+1):
      let (a,k)=bibCoord(i)
      let x=frame.position(rig.bib.node(i))
      result.shirtFront.add x
      result.shirtOffset.add (apply(back,x)-fit.patternPoint(a,k)).rawVec3
  # Project the free edge above the thigh when the fabric has used up
  # its tangential travel on the hip. Spread the correction over the
  # lower courses so the last one never folds back over its neighbour.
  if rig.size.fittedHips and not rig.size.independent and not rig.pattern.layered:
    for i in waistRow*drapeCols..<result.garment.len:
      let a=angle(i)
      let blend=ease(-0.35,0.35,sin(a))
      let swing=p.thighLift[0]*(1-blend)+p.thighLift[1]*blend
      let lift=ease(0.48,0.81,swing)*ease(0,0.75,cos(a))*ease(9.4,11,station(i))
      let seat=ease(8.92,10.06,station(i))*ease(0.10,0.77,-cos(a))
      let backRoom=max(0'f32,rig.size.lower.depth-0.190)*0.44*seat
      result.garment[i]=Point[Local](result.garment[i].rawVec3+vec3(0,0.031*lift,0.006*lift-backRoom))
  if rig.trousers!=nil:result.garment.clearQuarters(rig.trousers(at))
  for slot,q in result.garment:
    let i=rig.pattern.shirtIndexAt(slot)
    result.offset.add (apply(back,q)-fit.patternPoint(angle(i),station(i))).rawVec3

func wornCut*(frame:DrapeFrame):CoatCut = frame.cut
func wornFabric*(frame:DrapeFrame):Swatch = frame.swatch

func reachedHand*(frame:DrapeFrame):Pose =
  ## Mount the exact hand used in prepareReach beneath the collar transform.
  if frame==nil or frame.arm.side==0:raise newException(ValueError,"No reach on this frame")
  frame.arm.hand

func sleeveProfile*(frame:DrapeFrame,left:bool):seq[float32] =
  ## Material travel relative to the moving support, with its wrist
  ## translation removed. Row major, from cap to cuff, in metres.
  let side=int(left)
  for i,v in frame.sleeveOffset[side]:
    let k=(i div frame.fabric.columns).float32/frame.fabric.rows.float32
    let along=k*((frame.pattern.sleeveEnd-cuffStart)/11)
    result.add length(v-frame.driverOffset[side]*ease(0,1,along))

proc tuckWrist*(frame:DrapeFrame,hand:Mesh):Mesh =
  ## Bend the proximal end of a cast hand into the solved cuff. Rotate around
  ## the wrist and apply the same finger travel used for contact. Preserve
  ## the nail mask and bind coordinates.
  let back=inverse(frame.reachedHand).value
  if frame.shapes.len!=0 and frame.shapes.len!=hand.vertices.len:
    raise newException(ValueError,"Unexpected cast hand")
  let axis=unit(apply(back,Direction[Local](frame.arm.lower)).rawVec3)
  let hinge=cross(vec3(0,1,0),axis)
  let normal=if length(hinge)<1e-6:vec3(1,0,0) else:unit(hinge)
  let angle=arccos(clamp(axis[1],-1'f32,1'f32))
  let pivot=vec3(0,-0.017,0)
  var index=0
  let skin=if frame.solved==nil:hand else:frame.solved
  if skin.uv!=hand.uv:raise newException(ValueError,"Unexpected cast hand topology")
  skin.deform(proc(q:Point[Local],u,v:float32):Point[Local]=
    let i=index
    inc index
    if frame.shapes.len>0 and q.y>=0:
      let shape=frame.shapes[i]
      return Point[Local](q.rawVec3+shape.motion(frame.curls)+frame.fingerYield[shape.finger]*shape.weight)
    let a=angle*ease(-0.004,-0.040,q.y)
    let d=q.rawVec3-pivot
    Point[Local](pivot+d*cos(a)+cross(normal,d)*sin(a)+normal*(dot(normal,d)*(1-cos(a)))))

func cubic(a,b,c,d:Vec3,t:float32):Vec3 {.inline.} =
  let l=(c-a)*0.5'f32
  let r=(d-b)*0.5'f32
  b+(l+((c-b)*3'f32-l*2'f32-r+(l+r-(c-b)*2'f32)*t)*t)*t

func interpolateGrid(offset:seq[Vec3],a,y:float32,cols,steps:int,wrap:static[bool]=true):Vec3 =
  # The seam wraps, the neck and hem do not. Interpolate displacements
  # so authored sub-grid gathers and layer thickness survive the solve.
  let x=when wrap: -a/Turn*cols.float32 else:a
  let i=int(floor(x))
  let j=int(y)
  var rows:array[4,Vec3]
  for r in 0..3:
    let start=clamp(j+r-1,0,steps)*cols
    template at(n:int):Vec3=
      when wrap:offset[start+((i+n) mod cols+cols) mod cols]
      else:offset[start+clamp(i+n,0,cols-1)]
    rows[r]=cubic(at(-1),at(0),at(1),at(2),x-i.float32)
  cubic(rows[0],rows[1],rows[2],rows[3],y-j.float32)

func draft(f:Fit,a,k:float32,extra=0'f32):Point[Local] =
  result=f.patternPoint(a,k,extra)
  if f.drape!=nil:
    let y=clamp(k,0'f32,11'f32)*2
    if f.pattern.released:
      let col=clamp((if a>0:Turn-a else: -a)/Turn*drapeCols.float32-frontCols.float32,
        0'f32,(f.pattern.coatColumns-1).float32)
      return Point[Local](result.rawVec3+interpolateGrid(f.drape.offset,col,y,f.pattern.coatColumns,drapeRows,false))
    result=Point[Local](result.rawVec3+interpolateGrid(f.drape.offset,a,y,drapeCols,drapeRows))

func sleeve(f:Fit,side,a,k:float32):Point[Local] =
  let arm=if f.drape!=nil:f.drape.nominal else:BentArm()
  let idx=int(side>0)
  if f.drape!=nil and f.drape.solvedSleeve[idx].len>0:
    let cloth=f.drape.fabric
    let y=clamp((k-cuffStart)/(f.pattern.sleeveEnd-cuffStart),0'f32,1'f32)*cloth.rows.float32
    let clothPoint=Point[Local](interpolateGrid(f.drape.solvedSleeve[idx],a,y,cloth.columns,cloth.rows))
    if k<=cuffStart:
      let seam=f.sleeveGuide(arm,side,a,0)
      if f.pattern.sleeveEase>0:
        # Roll over the deltoid and leave the cap along the first
        # simulated warp. Bound both tangents on a compressed underarm.
        let delta=(clothPoint-seam).rawVec3
        let span=length(delta)
        let next=interpolateGrid(f.drape.solvedSleeve[idx],a,1,cloth.columns,cloth.rows)
        let warp=next-clothPoint.rawVec3
        let tangent=warp*min(cloth.rows.float32/(f.pattern.sleeveEnd-cuffStart),1.4*span/max(0.00001'f32,length(warp)))
        let head=ease(-0.1,1,side*sin(a))
        let outward=vec3(sin(a+f.stance.turn),0,cos(a+f.stance.turn))
        let start=delta*(1-0.75*head)+outward*(span*head)
        let t=k/cuffStart
        return Point[Local](seam.rawVec3+delta*(t*t*(3-2*t))+
          (start*(1-t)-tangent*t)*(t*(1-t)))
      return lerp(seam,clothPoint,k/cuffStart)
    return clothPoint
  result=f.sleeveGuide(arm,side,a,k)
  if f.drape!=nil and f.drape.sleeveOffset[int(side>0)].len>0:
    let cloth=f.drape.fabric
    let y=clamp((k-cuffStart)/(f.pattern.sleeveEnd-cuffStart),0'f32,1'f32)*cloth.rows.float32
    let d=interpolateGrid(f.drape.sleeveOffset[int(side>0)],a,y,cloth.columns,cloth.rows)
    result=Point[Local](result.rawVec3+d*ease(0,cuffStart,k))

func plainSleeve(f:Fit,side,a,k:float32,allowanceMm= -1'f32):Point[Local] =
  # Smooth joint envelope. Creases in a collision surface would be
  # stamped into every sleeve, even when the yarns are in tension.
  let s=sin(a)
  let c=cos(a)
  let m=f.size
  let upper=m.arm
  let cuff=m.drop+upper
  # Grade all lower-sleeve courses together, retaining the 12 mm cuff ease.
  let lower=(baseForearm+m.forearmDelta+12)/(baseForearm+12)
  let h=spline([m.drop-49,m.drop-42,m.drop-28,m.drop+4,m.drop+upper*0.31,
    m.drop+upper*0.60,cuff-50,cuff-21,cuff,cuff+37*lower,cuff+96*lower,
    cuff+178*lower,cuff+266*lower],k)
  let bulk=[1'f32,0.94,0.965,1.02,0.92][f.cut.ord]
  let r=spline([6'f32,32,49,57,58,52,47,46,46,50,49,40,36],k)
  let i=int(side>0)
  let stance=f.stance
  let arm=stance.arms[i]
  let bend=clamp((h-cuff+58)/116,0'f32,1'f32)
  let angle=arm.swing+(0.24+arm.bend+arm.flexion)*bend
  let above=stance.lag[i][0]
  let joint=stance.lag[i][1]
  let below=stance.lag[i][2]
  let lag=(above+(joint-above)*ease(-53,0,h-cuff)+(below-joint)*ease(0,53,h-cuff))*
    bell((h-cuff)/116)
  let compression=(0.24+arm.bend+arm.flexion)*c
  let elbow=bell((h-cuff+7)/84)*(0.63+0.23*c+0.58*compression)
  let muscle=bell((k-5.12)/0.86)*(3.8*max(0'f32,c)+1.4*s*side)+
    3.2*bell((k-9.72)/1.06)*max(0'f32,0.75*side*s-0.65*c)
  let allowance=f.pattern.shoulder.gusset*0.23*bell((k-5.69)/0.93)
  let shaping=if f.pattern.shaped:6.8*bell((k-5.25)/1.68)+3.4*bell((k-7.96)/1.84) else:0'f32
  let radius=if allowanceMm>=0:
      r+muscle+2.6*elbow+1.4+(allowanceMm-1.4)*ease(12,9,k)*0.37
    else:r*bulk-shaping+muscle+allowance+2.6*elbow
  let center=armCenter(m,stance,i,h)
  let top=spline([-39'f32,-22,-10,-2,0,0,0,0,0,0,0,0,0],k)
  let depth=radius*(1.20-0.195*bend)*c
  let transverse=blend(0.137+arm.outward,arm.carry-0.054-0.91*arm.bend,bend)
  let rise=s*radius*side*sin(transverse)*ease(1,3.3,k)
  let slope=f.slope(side)*bell(k/5)
  let sleeve=Point[Local](center.rawVec3+vec3(s*radius*cos(transverse)+side*top,
    depth*sin(angle)+rise*cos(angle)-slope,depth*cos(angle)-rise*sin(angle))*0.001)
  Point[Local](f.armPivot(i,sleeve).rawVec3+lag*0.001)

func textile(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Rest-space yarns stay fixed when the actor inhales.
  let q=p.varying
  let fleck=noise3(q*653)-0.5
  let warp=sin(4800*(q[0]+0.57*q[2])+0.68*sin(167*q[1]))
  let weft=sin(3960*q[1]+1.7*warp)
  let nap=0.39*fleck+0.145*(noise3(q*163)-0.5)+0.054*weft+0.043*warp
  s.dye=s.dye*(1+nap)
  s.roughness=clamp(s.roughness-0.15*fleck,0'f32,1'f32)
  s.normal=Normal[World](p.normal.rawVec3+vec3(0.043*warp,0.04*weft,0.08*fleck))

type Pattern = proc(f:Fit,u,v:float32):Point[Local] {.closure.}

type
  RestPanel = enum uncached, shellPanel, leftPanel, rightPanel
  PanelBind = object
    pattern:CoatPattern
    size:BlockSize
    nu,nv:int
    wrap:bool
    points:seq[Vec3]

# One neutral pattern per cut and panel per worker. The three named drafts
# close only over side, cut and separateShirt (derived from pattern and cut).
# Arbitrary panel callbacks, including trims, must sample their own rest fit.
var panelBinds {.threadvar.}:array[CoatCut,array[RestPanel,PanelBind]]

proc panel(f:Fit,nu,nv:int,cut:Pattern,wrap=false,part=uncached):Mesh =
  result=patch(nu,nv,proc(u,v:float32):Point[Local]=cut(f,u,v),wrap)
  template cached:untyped=panelBinds[f.cut][part]
  if part!=uncached and cached.nu==nu and cached.nv==nv and cached.wrap==wrap and
      cached.size==f.size and cached.pattern==f.pattern:
    result.varying=cached.points
    return
  let rest=Fit(pattern:f.pattern,cut:f.cut,size:f.size)
  result.varying=newSeqOfCap[Vec3](result.uv.len)
  for st in result.uv:
    result.varying.add cut(rest,st[0],st[1]).rawVec3
  if part!=uncached:
    cached=PanelBind(pattern:f.pattern,size:f.size,nu:nu,nv:nv,wrap:wrap,points:result.varying)

func foulard(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  textile(p,s)
  let q=p.varying
  let x=(q[0]+0.058*q[1])*360
  let y=q[1]*364
  let motif=bell(sin(x-y)/0.34)*bell(sin(x+y)/0.34)
  s.dye=s.dye+vec3(0.226,0.145,0.067)*motif

func ribbed(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  textile(p,s)
  let q = p.varying
  let rib = cos(Turn*(q[0]*276+0.12*sin(78*q[1])+0.46*q[2]))
  s.dye=s.dye*(0.91+0.148*rib)

func herringbone(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  textile(p,s)
  let q = p.varying
  let chevron = abs(arcsin(sin(236*(q[0]+0.45*q[2]))))
  let twill = cos(1780*q[1]+chevron*6)
  let grid = bell(sin(94*q[0]+29*q[2])/0.109)+bell(sin(95*q[1])/0.123)
  s.dye=s.dye*(1+0.079*twill+0.2*grid)

func fabric(dye:Vec3):Finish =
  enamel(dye,0,0.81,sheen=0.19).coated(shader=textile)

func opening(cut:CoatCut,k:float32):float32 =
  if cut==tweed:
    spline([0.95'f32,0.695,0.503,0.388,0.313,0.239,0.171,0.095,0.015],k)
  else:
    spline([1.07'f32,0.775,0.559,0.409,0.271,0.126,0.01],k)

func shirtPoint(g:Fit,a,k,extra:float32):Point[Local] =
  # Bind the visible centre to the open panel, feathering into the
  # coat seam over the last centimetre and into the button stand below.
  let shell=g.draft(a,k,extra)
  if g.drape==nil or g.drape.shirtOffset.len==0:return shell
  let w=ease(0,0.145,opening(g.cut,k)-abs(a))*ease(6.1,4.94,k)
  if w==0:return shell
  let x=clamp((1-a/bibAngle)*0.5,0'f32,1'f32)*bibCols.float32
  let y=clamp((k-bibStart)/bibSpan,0'f32,1'f32)*bibRows.float32
  let delta=interpolateGrid(g.drape.shirtOffset,x,y,bibCols+1,bibRows,false)
  lerp(shell,Point[Local](g.patternPoint(a,k,extra).rawVec3+delta),w)

func dressed(g:Fit):bool = g.drape!=nil and g.drape.collars!=nil

const
  shirtTurn=0.76'f32 # lower the pressed edge on the simulated shirt stand
  coatTurn=0.57'f32
  closure=2.72'f32 # station where the open edges meet the placket

func band(g:Fit,a,v:float32,outer:static bool):Point[Local] =
  let layers=g.drape.collars
  when outer:
    let turn= -a/Turn
    let start=if layers.stand:0 else:rollStart
    let width=neckCols+1-2*start
    let col=(turn-floor(turn))*neckCols-start.float32
    let fold=if g.pattern.quarterRise>0:0.49'f32 else:0'f32
    Point[Local](interpolateGrid(layers.jacket,clamp(col,0'f32,(width-1).float32),
      blend(fold,1,clamp(v,0'f32,1'f32))*rollRows,width,rollRows,false))
  else:
    # Fold a low dress collar back along the measured throat. The tie
    # knot and both points reference this same course of the stand.
    let start=if g.pattern.quarterRise>0:0.04'f32 else:0'f32
    let p=interpolateGrid(layers.shirt,a,blend(start,1,clamp(v,0'f32,1'f32))*neckRows,neckCols,neckRows)
    # The pressed fold wraps around the outside of the simulated stand.
    # Its radius must not consume the skin allowance on the inside.
    let facing=a+0.46*g.stance.turn
    let fold=if g.pattern.turned:shirtTurn else:0'f32
    let lip=(0.0013+0.0009*sin(a)*sin(a))*ease(0.48,0,v-fold)
    Point[Local](p+vec3(sin(facing),0,cos(facing))*lip)

func coatShell(g:Fit,a,k:float32,extra=0'f32):Point[Local] =
  # Ease the yoke into the underside of the solved roll. A fixed rear
  # neckline can otherwise protrude through the roll on a narrow neck.
  let q=g.draft(a,k,extra)
  if g.cut==pullover and g.dressed and k<2.6:
    # Ease a crew neck towards the base of the throat, leaving the
    # simulated stand for high collars and lapels alone.
    let lower=clamp(g.size.drop-207,0'f32,36'f32)*0.001*ease(2.6,0,k)
    # A forward hinge brings the side of the neck into the ribbing.
    # Spread the added room into the yoke before the first shoulder row.
    let facing=a+0.46*g.stance.turn
    let room=0.011*ease(0.10,0.27,g.stance.incline)*ease(2.35,0.84,k)
    return Point[Local](q.rawVec3+vec3(sin(facing)*room,-lower,cos(facing)*room))
  if g.pattern.turned and g.dressed:
    if g.pattern.layered:
      let fold=g.band(a,coatTurn,true)
      let w=ease(0,1.20,k)
      let face=a+0.46*g.stance.turn
      let edge=vec3(sin(face),0,cos(face))*(0.006*sin(w*PI.float32))
      return Point[Local](lerp(fold,q,w).rawVec3+edge)
    if k>=0.78:return q
    return lerp(g.band(a,1,true),q,ease(0,0.78,k))
  if not g.dressed or k>=1.22:return q
  let w=ease(1.22,0,k)*ease(0.72,0.22,cos(a))
  if w==0:return q
  lerp(q,g.band(a,0.82,true),w)

func neck(g:Fit,a,v:float32):Point[Local] =
  if g.dressed:
    let q=g.band(a,(v-0.1)/0.52,false)
    let r=0.0011*ease(0.1,0,v)
    let facing=a+0.46*g.stance.turn
    let lip=Point[Local](q.rawVec3-vec3(r*sin(facing),r,cos(facing)*r))
    let tuck=if g.cut in {shawl,tweed}:1'f32 else:ease(0.75,0.1,cos(a))
    return lerp(lip,g.coatShell(a,0.89,1.8-14*tuck),ease(0.39,1,v))
  # Turn the top edge inward to meet the throat, then flare into the bib.
  let c=cos(a)
  let roll=sin(min(1'f32,v*6)*Turn/4)
  let rib=if g.cut==shawl:0.42*cos(92*a) else:0'f32
  let r=34+21*roll-7*roll*max(0'f32,-c)+rib+2.5*sin(4*a+1.1*v)+0.7*sin(14*a+2*v)
  let dip=(if g.cut in {shawl,tweed}:12'f32 else:4'f32)*max(0'f32,c)
  let lower=g.pattern.canvas.neckDrop*ease(0.87,-0.72,c)
  let top=localPoint(0.001*r*sin(a),-0.001*(94+32*c+lower+dip+(g.size.drop-207)*0.22+21*(1-roll)),
    0.001*((r+6+0.45*dip)*c-21+0.40*lower*roll))
  lerp(g.stance.pivot(top),g.draft(a,0.68,1.8),v*v*v)

func pointDraft(g:Fit,side,u,v:float32):Point[Local] =
  let a=side*(0.143+0.807*u+0.13*v-0.694*u*v)
  let suit=g.pattern.collarRoll>0
  let k=if suit:v*(2.18-1.04*u) else:v*(2.70-1.24*u)
  let seat=if suit:5.6'f32 else:9'f32
  let q=g.shirtPoint(a,k,seat+4.2*bell((u-0.3)/0.44)+1.1*cos(5*v))
  if not g.dressed:return lerp(neck(g,a,0.22),q,v*(2-v))
  let start=g.band(a,if suit:0.08+0.62*ease(0.6,1,u) else:0.08,false)
  let drape=lerp(start,q,v*(1.45-0.45*v))
  let lift=if suit:0.0072*sin(v*Turn/2)*(1-0.65*u)+0.002*sin(u*PI.float32)
           else:0.0055*sin(v*Turn/2)*(1-0.5*u)
  let axis=a+g.stance.turn
  Point[Local](drape.rawVec3+vec3(sin(axis)*lift,lift*0.25,cos(axis)*lift))

func knotDraft(g:Fit,x,y,z:float32):Point[Local] =
  if not g.dressed:
    return g.stance.pivot(localPoint(x,y-0.128-0.00022*(g.size.drop-207),z+0.049))
  let anchor=g.band(0,0,false)
  let axis=g.stance.turn*0.91
  # The lower knot has to clear the rising shirt front on a low stand.
  let depth=0.014+z+(if g.pattern.quarterRise>0:0.004*ease(0,-0.035,y) else:0'f32)
  Point[Local](anchor.rawVec3+vec3(x*cos(axis)+depth*sin(axis),
    y+0.005+x*sin(g.stance.bank),depth*cos(axis)-x*sin(axis)))

func bladeDraft(g:Fit,u,v:float32):Point[Local] =
  func face(t:float32):Point[Local] =
    let k=1.84+6.06*t
    let width=min(opening(g.cut,k),0.081+0.078*t)
    let a=(1-2*u)*width+0.016*sin(t*Turn)
    let dimple=(3.4*cos((u-0.46)*Turn*1.37)-2)*bell((t-0.08)/0.16)
    g.shirtPoint(a,k,7.4+2.9*sin(u*Turn/2)-dimple)
  # Cut a continuous length from the mouth of the knot to the chest.
  # The collar can sit below the top of the bib on a short torso.
  const join=0.34'f32
  if v>=join:return face(v)
  let throat=g.knotDraft(0.009*(1-2*u),-0.032,0.010+0.005*sin(u*Turn/2))
  let endAt=face(join)
  let delta=endAt-throat
  let slope=(face(join+0.02)-endAt)*(join/0.02)
  let t=v/join
  let bow=vec3(sin(g.stance.turn),0,cos(g.stance.turn))*
    (if g.pattern.quarterRise>0:0.017'f32 else:0.004'f32)
  Point[Local](lerp(throat,endAt,t).rawVec3+
    (delta-slope).rawVec3*(t*t*(1-t))+bow*(t*(1-t)*(1-t)))

func deformPiece(g:Fit,p:NeckPiece,u,v:float32,q:Point[Local]):Point[Local] =
  if g.drape==nil or g.drape.neckwear==nil:return q
  let d=interpolateGrid(g.drape.neckwear.offset[p],u*pieceCols[p].float32,
    v*pieceRows[p].float32,pieceCols[p]+1,pieceRows[p],false)
  Point[Local](q.rawVec3+d)

func neckwearGuide(g:Fit,collar:Pose):NeckwearGuide =
  # Reverse the left grid so both shirt points face outwards. Use the
  # same pattern on the render grid, including the fold at the seam.
  for p in NeckPiece:
    for j in 0..pieceRows[p]:
      let v=j.float32/pieceRows[p].float32
      for i in 0..pieceCols[p]:
        let u=i.float32/pieceCols[p].float32
        let q=case p
          of rightPoint:g.pointDraft(-1,u,v)
          of leftPoint:g.pointDraft(1,1-u,v)
          of tieBlade:g.bladeDraft(u,v)
        result[p].add apply(collar,q)

proc sampleDrape*(rig:DrapeRig,t:Tick):DrapeFrame =
  let at=Tick(max(0'i64,int64(t)))
  if rig.accessories==nil:return rig.sampleBase(at)
  if rig.accessories.hung:
    result=rig.sampleBase(at)
    result.neckwear=asCut()
    return
  var current:DrapeFrame
  proc support(key:Tick):NeckwearGuide =
    let pose=rig.pose(key)
    var g=fitted(rig.cut,rig.size,pose,rig.pattern)
    g.drape=rig.sampleBase(key)
    if int64(key)==int64(at):current=g.drape
    g.neckwearGuide(pose.collar)
  let parts=rig.accessories.sampleNeckwear(at,inverse(rig.pose(at).collar).value,support)
  result=if current!=nil:current else:rig.sampleBase(at)
  result.neckwear=parts

proc edge(art:var Sculpture,site:Mount,name:string,line:Curve,
          color:Finish,radius=0.001'f32,steps=56) =
  art.put(site,name,sweep(line,radius,steps,7),color)

func suitLeaf(g:Fit,a,v:float32):Point[Local] =
  # The upper collar is cut on the bias. It rises from the stand,
  # curls outwards, falls over the canvas and turns under at the free edge.
  # Follow the sampled nape at one end and the moving yoke at the other.
  let axis=a+0.46*g.stance.turn
  let radial=vec3(sin(axis),0,cos(axis))
  let start=g.band(a,0.0,true).rawVec3
  let front=ease(-0.24,0.55,cos(a))
  let seat=g.coatShell(a,0.87+0.20*front,0.9).rawVec3
  let spring=g.pattern.collarRoll*0.001
  let t=min(1'f32,v/0.875)
  let under=ease(0.875,1,v)
  let arc=sin(t*PI.float32)
  let rise=0.0036*sin(min(1'f32,t*4)*PI.float32/2)
  let crown=spring*arc*(1.23-0.54*t)
  let height=rise*(1-t)+0.0025*arc+0.0004*t
  let face=start+(seat-start)*(t*t*(1.65-0.65*t))
  let lip=0.002-0.001*t+crown+0.00085*sin(under*PI.float32)
  Point[Local](face+radial*(lip-0.005*under)+vec3(0,height-0.0038*under,0))

proc lapels(art:var Sculpture,site:Mount,f:Fit,coat,shirt,trim:Finish,detail:GarmentDetail) =
  let endAt=if f.cut==tweed:8'f32 else:6'f32
  art.put(site,"bib",f.panel(64,88,proc(g:Fit,u,v:float32):Point[Local]=
    let k=0.46+v*(endAt-0.46)
    let a=(1-2*u)*(opening(g.cut,k)+0.008)
    let panel=g.shirtPoint(a,k,2.4)
    if not g.dressed:return panel
    let shoulder=g.band((1-2*u)*1.21,0.2,false)
    let q=lerp(shoulder,panel,ease(-0.16,1.12,k-0.46))
    if g.cut!=tweed:return q
    # Turn the top of the shirt under the roll, leaving the seam of
    # the pressed points on the outside.
    let axis=a+g.stance.turn
    let tuck=0.0045*ease(1.85,0.46,k)*ease(0.05,0.21,abs(a))
    Point[Local](q.rawVec3-vec3(sin(axis),0,cos(axis))*tuck)),shirt)
  if f.cut==shawl:
    # A double-thickness crew neck follows the shirt underneath the roll.
    let rib:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let a=(1-2*u)*1.06
      let q=if g.dressed:g.band(a,0.06+0.80*v,false) else:neck(g,a,0.38+0.32*v)
      let lip=0.003+0.0027*sin(v*Turn/2)
      let curve=if g.pattern.sliding:0.009*sin(a)*sin(a)-0.002*cos(a) else:0'f32
      let facing=if g.pattern.sliding:a+g.stance.turn else:a
      Point[Local](q.rawVec3+vec3(sin(facing)*lip,0.004-0.009*v+curve,cos(facing)*lip))
    art.put(site,"neckband",f.panel(108,16,rib),shirt)
    art.edge(site,"ribbing",proc(u:float32):Point[Local]=rib(f,u,1),shirt,0.0015)
    if f.pattern.sliding:
      art.edge(site,"neckRoll",proc(u:float32):Point[Local]=rib(f,u,0.15),shirt,0.0022)
  for i in [-1,1]:
    let i=i # closures need their own copy
    let side=i.float32
    let half=site.child("lapel" & $i,identity[Local,Local]())
    let facing:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let k=endAt*v
      let taper=ease(endAt+0.34,endAt-2.88,k)
      let suit=g.pattern.collarRoll>0
      let notchAt=if suit:2.24'f32 else:2.56'f32
      let notch=if g.cut==tweed:0.261*max(0'f32,1-abs(k-notchAt)/0.41) else:0'f32
      let scale=if g.pattern.sleeveEase>0 and g.cut==tweed:0.76'f32 else:1'f32
      let breadth=(if g.cut==tweed:
          0.375+0.215*bell((k-1.82)/1.97)-notch+0.094*bell((k-3.07)/0.49)
        else:0.39+0.301*bell((k-2.1)/1.67))*taper*scale
      let a=side*(opening(g.cut,k)-0.013+u*breadth)
      let roll=g.pattern.roll
      let lift=3.8+(2.35+roll*bell((u-0.29)/0.34))*taper+
        1.7*sin(u*Turn/2)*sin(k*1.36+side)+1.1*bell((u-0.94)/0.045)
      let fold=ease(0.85,1,u)*3.7+ease(0.103,0,u)*3.8
      let breakLine=if suit:
          (0.50*g.pattern.roll*bell((u-0.17)/0.28)*ease(0.03,0.84,k)*ease(7.1,3.7,k)-
          2.1*bell((k-(1.69+0.55*u))/0.075))
        else:0'f32
      let q=g.draft(a,k,lift-fold+breakLine)
      let seam=if g.dressed:g.band(a,0.35,true) else:neck(g,a,0.44)
      lerp(seam,q,ease(-0.19,0.97,k))
    art.put(half,"face",f.panel(28,if f.pattern.collarRoll>0:160 else:100,facing),coat)
    if f.pattern.collarRoll>0:
      art.edge(half,"gorge",proc(u:float32):Point[Local]=
        facing(f,u,(1.69+0.55*u)/endAt),trim,0.00068,48)
    for j in 0..1:
      let t=j.float32
      art.edge(half,"welt" & $j,proc(v:float32):Point[Local]=facing(f,t,v),
        if j==0:coat else:trim,if j==0:0.00185'f32 else:0.00125'f32,100)
      # Close the turned edge against the underlying cloth, also at grazing views.
      art.put(half,"return" & $j,f.panel(4,100,proc(g:Fit,u,v:float32):Point[Local]=
        let q=facing(g,t,v)
        let a=arctan2(q.x,q.z+0.022)
        Point[Local](q.rawVec3-vec3(sin(a),bell((endAt*v-1.5)/2.7),cos(a))*0.017*u)),coat)
    art.edge(half,"pickStitch",proc(v:float32):Point[Local]=
      facing(f,0.916,v*0.91),trim,0.00048,134)
    if f.cut==tweed:
      let point:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
        let p=if i<0:rightPoint else:leftPoint
        g.deformPiece(p,if i<0:u else:1-u,v,g.pointDraft(side,u,v))
      art.put(half,"linen",f.panel(44,38,point),shirt)
      art.edge(half,"turned",proc(u:float32):Point[Local]=point(f,u,1),shirt,0.00135)
      art.edge(half,"press",proc(v:float32):Point[Local]=point(f,0,v),shirt,0.00135)
      if i==1:
        art.edge(half,"buttonhole",proc(v:float32):Point[Local]=
          facing(f,0.54+0.28*v,0.433-0.023*v),trim,0.0013,24)
  # Upper collar turns around the back of the neck into both lapels.
  let roll:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let start=if g.dressed and g.pattern.collarRoll>0:0.973+0.109*v
              elif g.dressed:1.145+0.085*v else:0.985+0.139*v
    let a= -start-u*(Turn-2*start)
    if g.dressed and g.pattern.collarRoll>0:
      return g.suitLeaf(a,v)
    if g.dressed:
      let q=g.band(a,v*1.65,true)
      let axis=a+0.46*g.stance.turn
      let lip=0.002+0.005*sin(Turn*0.5*v)+0.002*ease(0,0.46,cos(a))
      let fold=Point[Local](q.rawVec3+vec3(sin(axis)*lip,0,cos(axis)*lip))
      let finish=g.coatShell(a,0.99,3.4-6*ease(0.82,1,v))
      return lerp(fold,finish,ease(0.14,1,v))
    let q=neck(g,a,0.24+0.76*v)
    let facing=if g.pattern.shaped:a+g.stance.turn else:a
    let rolled=Point[Local](q.rawVec3+vec3(sin(facing),0.6,cos(facing))*0.0036)
    lerp(rolled,g.draft(a,0.96,2.82),v*v*v)
  if f.dressed and f.pattern.collarRoll>0:
    art.put(site,"roll",f.panel(112,32,roll),coat)
    art.edge(site,"rollEdge",proc(t:float32):Point[Local]=roll(f,t,0.875),coat,0.0016,112)
    art.edge(site,"rollStitch",proc(t:float32):Point[Local]=roll(f,t,0.819),trim,0.00043,112)
    # Carry the pale turnover around the neck to the roots of both points.
    let linen:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let a= -0.82-u*(Turn-1.64)
      if not g.dressed:return neck(g,a,0.22+0.44*v)
      let axis=a+0.46*g.stance.turn
      let bulge=0.0028*sin(PI.float32*v)+0.0007
      Point[Local](g.band(a,v,false).rawVec3+vec3(sin(axis)*bulge,0.0012*sin(PI.float32*v),cos(axis)*bulge))
    art.put(site,"turnover",f.panel(128,16,linen),shirt)
  else:
    art.put(site,"roll",f.panel(112,14,roll),coat)
    art.edge(site,"rollEdge",proc(t:float32):Point[Local]=roll(f,t,0),coat,0.0025,96)
  if f.cut==tweed:
    let tieDye=if detail==GarmentDetail.evening:vec3(0.012,0.056,0.064) else:vec3(0.079,0.013,0.009)
    let silk=enamel(tieDye,0,0.66,sheen=0.31).coated(shader=foulard)
    art.put(site,"tie",f.panel(32,75,proc(g:Fit,u,v:float32):Point[Local]=
      g.deformPiece(tieBlade,u,v,g.bladeDraft(u,v))),silk)
    art.put(site,"knot",f.panel(42,24,proc(g:Fit,u,v:float32):Point[Local]=
      let a= -Turn*u
      let t=clamp((v-0.08)/0.84,0'f32,1'f32)
      let roll=sin(t*Turn/2)
      let fold=0.03+0.97*ease(0,0.09,min(v,1-v))
      let width=(17.4-7.0*t+1.6*roll)*fold
      let q=g.knotDraft(0.001*width*sin(a),-0.049*v-0.0015*cos(a)*cos(v*Turn)*fold,
        0.008*v+(0.014+0.003*roll)*cos(a)*fold)
      if g.drape==nil or g.drape.neckwear==nil:return q
      Point[Local](q.rawVec3+g.drape.neckwear.knot*ease(0,0.71,v)),true),silk)

func frontGap(p:CoatPattern,k:float32):float32 =
  if p.released:return blend(p.collarSpread,openAngle,ease(0,2.5,k))
  p.collarSpread*max(0'f32,1-k/closure)/(1+0.28*k)*ease(closure,closure-0.47,k)

proc turnDown(art:var Sculpture,site:Mount,f:Fit,coat,shirt,trim:Finish) =
  # Use the simulated jacket band as the fold and the moving upper
  # panel as the support for the outer leaf. Leave the throat open.
  func angle(g:Fit,u:float32):float32 =
    -g.pattern.collarSpread-u*(Turn-2*g.pattern.collarSpread)
  let stand:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let a=g.angle(u)
    if g.dressed:return g.band(a,blend(coatTurn,1,v),true)
    lerp(g.neck(a,0.35),g.coatShell(a,0,-11),v)
  art.put(site,"stand",f.panel(144,10,stand),coat)
  let leaf:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let start=g.pattern.collarSpread
    let a=g.angle(u)
    let front=ease(1.65,start,min(-a,Turn+a))
    let axis=a+0.46*g.stance.turn
    let radial=vec3(sin(axis),0,cos(axis))
    let root=stand(g,u,0)
    let k=g.pattern.collarFall*(0.024+0.015*front*front)
    let at=a+sin(a)*0.075*front
    let tip=g.draft(at,k,3.4)
    let rise=sin(PI.float32*v)
    let q=lerp(root,tip,v)
    Point[Local](q.rawVec3+radial*(0.001*v+0.009*rise)+vec3(0,0.003*rise,0))
  art.put(site,"turnDown",f.panel(144,22,leaf),coat)
  for i in 0..1:
    art.edge(site,"bound" & $i,proc(u:float32):Point[Local]=leaf(f,u,i.float32),trim,0.0011,144)
    art.edge(site,"point" & $i,proc(v:float32):Point[Local]=leaf(f,i.float32,v),trim,0.0011,36)
    let sign=2*i.float32-1
    art.edge(site,"opening" & $i,proc(v:float32):Point[Local]=
      let k=(if f.pattern.released:11'f32 else:closure)*v
      f.coatShell(sign*f.pattern.frontGap(k),k,0.5),trim,if f.pattern.layered:0.00072 else:0.0014,if f.pattern.released:112 else:42)
  if f.pattern.layered:return
  art.put(site,"inset",f.panel(44,42,proc(g:Fit,u,v:float32):Point[Local]=
    let k=(closure+0.13)*v
    let a=(1-2*u)*(g.pattern.frontGap(k)+0.09)
    let under=g.draft(a,k,-3.2)
    if not g.dressed:return under
    lerp(g.band(a,shirtTurn,false),under,ease(0,1.14,k))),shirt)

proc stand(art:var Sculpture,site:Mount,f:Fit,coat,trim:Finish) =
  let standing:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let a= -0.048-u*(Turn-0.096)
    let y=0.001*(3.8*bell((v-0.18)/0.14)+1.8*sin(a*5))
    if g.dressed:
      let axis=a+0.46*g.stance.turn
      let top=g.band(a,v*1.7,true)
      let rim=Point[Local](top.rawVec3+vec3(0.002*sin(axis),y,0.002*cos(axis)))
      return lerp(rim,g.coatShell(a,0.78,2.1),ease(0.24,1,v))
    let q=lerp(neck(g,a,0.18),g.draft(a,0.71,2),v)
    Point[Local](q.rawVec3+vec3(0.0034*sin(a),y,0.0034*cos(a)))
  art.put(site,"stand",f.panel(140,28,standing),coat)
  for i in 0..1:
    art.edge(site,"bound" & $i,proc(t:float32):Point[Local]=standing(f,t,i.float32),trim,0.0016,128)

proc sewButton(art:var Sculpture,fix:Mount,cut:CoatCut,trim:Finish) =
  let disc=ball(1,24,12)
  let horn=if cut==uniform:enamel(vec3(0.18,0.21,0.22),0.71,0.27)
    else:enamel(vec3(0.081,0.043,0.018),0.36,0.3)
  art.put(fix,"rim",disc,horn,stretch(0.008,0.008,0.003))
  art.put(fix,"inset",disc,trim,moveBy(0,0,0.0021)*stretch(0.0056,0.0056,0.0014))
  for j in [-1,1]:
    art.put(fix,"thread" & $j,disc,horn,
      moveBy(j.float32*0.0015,0,0.0034)*stretch(0.0007,0.0023,0.00054))

proc fastening(art:var Sculpture,site:Mount,f:Fit,coat,trim:Finish) =
  if f.pattern.released:
    for i in [-1,1]:
      let side=i.float32
      let facing:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
        let k=blend(0.68,11,v)
        g.coatShell(side*(g.pattern.frontGap(k)+0.15*u),k,1.7+1.5*sin(PI.float32*u))
      art.put(site,"facing" & $i,f.panel(8,104,facing),coat)
      art.edge(site,"binding" & $i,proc(v:float32):Point[Local]=facing(f,1,v),trim,0.0009,96)
    for i in 0..<7:
      let k=2.95+1.19*i.float32
      let a=f.pattern.frontGap(k)+0.077
      let q=f.draft(a,k,5.4).rawVec3
      let mount=site.child("button" & $i,moveBy(q[0],q[1],q[2])*yaw(radians(a+f.stance.turn)))
      art.sewButton(mount,f.cut,trim)
      art.edge(site,"buttonhole" & $i,proc(t:float32):Point[Local]=
        f.draft(-a+(t-0.5)*0.08,k,3.6),trim,0.0012,10)
    return
  let (start,count)=case f.cut
    of tweed:(7.96'f32,2)
    of shawl:(5.95'f32,4)
    of uniform,flight:((if f.pattern.turned:closure-0.10'f32 else:0.54'f32),7)
    of pullover:return
  let strip:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let k=blend(start,11,v)
    g.draft((0.5-u)*0.17,k,3.5+0.94*cos(Turn*u))
  art.put(site,"placket",f.panel(16,100,strip),coat)
  for i in 0..1:
    art.edge(site,"binding" & $i,proc(v:float32):Point[Local]=strip(f,i.float32,v),
      trim,0.00096,94)
  for i in 0..<count:
    let k=if f.cut in {uniform,flight}:2.95+1.19*i.float32 else:start+0.23+1.32*i.float32
    let q=f.draft(0,k,5.47).rawVec3
    let fix=site.child("button" & $i,moveBy(q[0],q[1],q[2])*yaw(radians(f.stance.turn*ease(0.57,0.224,-q[1]))))
    art.sewButton(fix,f.cut,trim)

proc suitFinish(art:var Sculpture,site:Mount,f:Fit,coat,trim,shirt:Finish,sleeves:bool) =
  for i in [-1,1]:
    let side=i.float32
    let half=site.child("quarter" & $i,identity[Local,Local]())
    # Anchor the welt and turned edge to the same moving warp as the dart.
    let flap:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let k=9.24-0.22*u+0.56*v
      let inset=0.034*ease(0.72,1,v)
      let a=side*(0.34+0.94*u+inset*(1-2*u))
      g.draft(a,k,2.4+2.7*v+1.5*sin(v*Turn/2))
    art.put(half,"flap",f.panel(48,9,flap),coat)
    art.edge(half,"welt",proc(u:float32):Point[Local]=flap(f,u,0),trim,0.0014)
    art.edge(half,"fold",proc(u:float32):Point[Local]=flap(f,u,1),coat,0.0011)
    if not sleeves or f.pattern.cuffShow==0:continue
    # A sewn-in cuff follows the mean direction of the last sleeve rings.
    var axis:Vec3
    for j in 0..<16:
      let a=Turn*j.float32/16
      axis=axis+(f.sleeve(side,a,12)-f.sleeve(side,a,11.3)).rawVec3
    let along=unit(axis)
    let band:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let rim=g.sleeve(side,-Turn*u,12).rawVec3
      let far=g.sleeve(side,-Turn*u+Turn/2,12).rawVec3
      Point[Local](rim-(rim-far)*(0.058+0.057*v)+
        along*blend(-0.008,0.001*g.pattern.cuffShow,v))
    art.put(half,"shirtCuff",f.panel(64,5,band,true),shirt)
    art.edge(half,"shirtEdge",proc(u:float32):Point[Local]=band(f,u,1),shirt,0.001)

proc pocket(art:var Sculpture,site:Mount,f:Fit,coat,trim:Finish) =
  if f.cut==tweed:
    let welt:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let inset=if g.pattern.shaped:0.11*(1-u) else:0'f32
      g.draft(0.864-0.504*u-inset,5.26+0.25*u+0.31*v,
        1.8+2.3*sin(u*Turn/2)+1.68*sin(v*Turn/2))
    art.put(site,"welt",f.panel(44,10,welt),coat)
    art.edge(site,"lip",proc(u:float32):Point[Local]=welt(f,u,0),trim,0.0017)
    art.edge(site,"turn",proc(u:float32):Point[Local]=welt(f,u,0.18),coat,0.0013)
  else:
    # Box pleat, turned sides and a pointed, buttoned flap. All pieces
    # ride on the same material coordinates as the coat underneath.
    let bag:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let x=2*u-1
      let a=(if g.pattern.released:0.745 else:0.529)-0.302*x*(1-0.08*ease(0.79,1,v))
      let row=5.08+1.86*v+0.11*x-0.17*ease(0.74,1,abs(x))*v
      let lip=ease(0,0.08,min(u,1-u))*ease(1,0.94,v)
      let tuck=3.2*ease(0.28,0.21,abs(x))-1.1*bell((abs(x)-0.32)/0.05)
      g.draft(a,row,0.52+lip*(3.7+tuck+1.54*sin(v*Turn/2)))
    let flap:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let x=2*u-1
      let row=4.93+0.11*x+v*(0.69-0.25*abs(x))
      g.draft((if g.pattern.released:0.745 else:0.529)-0.313*x,row,1.25+ease(0,0.42,v)*(7.3+2.8*(1-x*x))+1.5*sin(v*Turn/2))
    art.put(site,"bellows",f.panel(52,42,bag),coat)
    art.put(site,"flap",f.panel(52,18,flap),coat)
    for i in 0..1:
      let side=i.float32
      art.edge(site,"turn" & $i,proc(v:float32):Point[Local]=bag(f,side,v),trim,0.00078)
      art.put(site,"gusset" & $i,f.panel(4,18,proc(g:Fit,u,v:float32):Point[Local]=
        lerp(flap(g,side,v),bag(g,side,0.16*v),u)),coat)
      art.edge(site,"fold" & $i,proc(v:float32):Point[Local]=flap(f,side,v),coat,0.0014)
    art.put(site,"underFlap",f.panel(52,5,proc(g:Fit,u,v:float32):Point[Local]=
      lerp(flap(g,u,1),bag(g,u,0.26),v)),coat)
    art.edge(site,"lip",proc(u:float32):Point[Local]=flap(f,u,1),trim,0.0016)
    art.edge(site,"fell",proc(u:float32):Point[Local]=bag(f,u,1),trim,0.00079)
    let q=flap(f,0.5,0.68).rawVec3
    let fix=site.child("snap",moveBy(q[0],q[1],q[2]+0.001)*
      yaw(radians(0.41+f.stance.turn))*stretch(0.86,0.86,0.86))
    art.sewButton(fix,f.cut,trim)

proc seams(art:var Sculpture,site:Mount,f:Fit,coat,trim:Finish,sleeves:bool,detail:GarmentDetail) =
  for i in [-1,1]:
    let side=i.float32
    let half=site.child("side" & $i,identity[Local,Local]())
    art.edge(half,"shoulder",proc(t:float32):Point[Local]=
      f.coatShell(side*(1.66-0.26*t),0.92+1.91*t,-0.1),coat,0.00048)
    art.edge(half,"dart",proc(t:float32):Point[Local]=
      f.draft(side*(0.674-0.153*bell((t-0.57)/0.39)),5.34+5.65*t,0.02),coat,0.00046,88)
    if sleeves:
      art.edge(half,"sleeveCap",proc(t:float32):Point[Local]=
        f.sleeve(side,-Turn*t,0.065),trim,0.00112,112)
      art.edge(half,"sleeve",proc(t:float32):Point[Local]=
        f.sleeve(side,side*(2.16+0.125*sin(4*t)),1.2+10.77*t),trim,0.0009,128)
    if f.cut in {uniform,flight} and detail!=GarmentDetail.chore:
      let yoke:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
        let a=side*(if g.pattern.released:blend(openAngle,1.262,u) else:0.072+1.19*u)
        g.draft(a,4.28-0.55*u+0.119*v,0.98+0.75*sin(v*Turn/2))
      art.put(half,"yoke",f.panel(64,6,yoke),trim)
      art.edge(half,"stitch",proc(t:float32):Point[Local]=yoke(f,t,0.74),coat,0.00068)
      let strap:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
        let a=side*(1.58+(0.5-u)*(0.44-0.153*v))
        g.draft(a,1.08+1.73*v+0.15*abs(2*u-1),1.11+0.97*sin(u*Turn/2))
      art.put(half,"strap",f.panel(12,32,strap),coat)
      for j in 0..1:
        art.edge(half,"braid" & $j,proc(t:float32):Point[Local]=strap(f,j.float32,t),trim,0.001)
  art.edge(site,"back",proc(t:float32):Point[Local]=
    f.coatShell(Turn/2,0.59+10.4*t,0.38),trim,0.00083,100)

func worsted(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  textile(p,s)
  let q=p.varying
  let rib=cos(1730*(q[0]+q[1]*0.78+q[2]*0.45))
  s.dye=s.dye*(1+0.075*rib)

func coatCloth*(cut:CoatCut,swatch=Swatch()):Finish =
  ## Match posed sleeves to the coat. Supply rest coordinates in mesh.varying.
  if swatch.weight>0:
    let base=enamel(swatch.dye,0,swatch.roughness,sheen=swatch.sheen)
    case swatch.weave
    of SuitWeave.plain:return base.coated(shader=textile)
    of SuitWeave.herringbone:return base.coated(shader=herringbone)
    of SuitWeave.twill:return base.coated(shader=worsted)
  let dye=[vec3(0.056,0.049,0.041),vec3(0.066,0.084,0.047),
    vec3(0.181,0.235,0.279),vec3(0.032,0.046,0.058),vec3(0.24,0.09,0.042)][cut.ord]
  if cut==tweed:fabric(dye).coated(shader=herringbone) else:fabric(dye)

proc knitBands(art:var Sculpture,site:Mount,f:Fit,knit:Finish,sleeves,waistOnly:bool) =
  # Ribbing uses the moving shell and sleeve coordinates, including the
  # simulated folds. Both edges turn back into the underlying cloth.
  let rib=fabric(knit.base*0.78).coated(shader=ribbed)
  art.put(site,"neckband",f.panel(144,24,proc(g:Fit,u,v:float32):Point[Local]=
    let a= -Turn*u
    let rim=if g.dressed:g.band(a,0.86+0.14*v,false) else:g.neck(a,0.18+0.75*v)
    let facing=a+g.stance.turn
    let flex=0.006*ease(0.10,0.27,g.stance.incline)
    let pad=0.002+0.003*sin(v*Turn/2)+flex
    lerp(Point[Local](rim.rawVec3+vec3(sin(facing)*pad,0,cos(facing)*pad)),
      g.coatShell(a,0.88,0.6),ease(0.42,1,v)),true),rib)
  if waistOnly:discard
  elif f.pattern.princess.band>0:
    let detail=fabric(knit.base*0.53)
    let half=f.pattern.princess.band/134
    art.put(site,"waistSeam",f.panel(160,12,proc(g:Fit,u,v:float32):Point[Local]=
      g.coatShell(-Turn*u,8.91+(2*v-1)*half,1.9+1.6*sin(v*Turn/2)),true),detail)
    art.edge(site,"peplum",proc(u:float32):Point[Local]=
      f.coatShell(-Turn*u,10.96,0.7),detail,0.0016,160)
    for side in [-1,1]:
      let sign=side.float32
      for panel in 0..1:
        let start=if panel==0:1.85'f32 else:8.91+half
        let stop=if panel==0:8.91-half else:10.96'f32
        art.edge(site,"princess" & $side & "-" & $panel,proc(u:float32):Point[Local]=
          let k=blend(start,stop,u)
          f.coatShell(sign*f.size.princessAngle(k),k,0.52),detail,0.00093,90)
  else:
    art.put(site,"waistband",f.panel(144,16,proc(g:Fit,u,v:float32):Point[Local]=
      g.draft(-Turn*u,10.32+0.68*v,0.45+2.1*sin(v*Turn/2)),true),rib)
  if sleeves:
    for i in [-1,1]:
      let side=i.float32
      art.put(site,"wristband" & $i,f.panel(84,16,proc(g:Fit,u,v:float32):Point[Local]=
        let a= -Turn*u
        let k=if g.pattern.length==SleeveLength.full:11.42+0.58*v else:g.pattern.sleeveEnd-0.22*(1-v)
        let q=g.sleeve(side,a,k).rawVec3
        let across=g.sleeve(side,a+Turn/2,k).rawVec3
        Point[Local](q+(q-across)*(0.006+0.026*sin(v*Turn/2))),true),rib)

func checkDetail*(cut:CoatCut,detail:GarmentDetail) =
  let valid=case detail
    of GarmentDetail.standard:true
    of GarmentDetail.breton,GarmentDetail.varsity:cut==pullover
    of GarmentDetail.chore:cut==uniform
    of GarmentDetail.field:cut==flight
    of GarmentDetail.evening:cut==tweed
    of GarmentDetail.cardigan:cut==shawl
  if not valid:raise newException(ValueError,"Incompatible garment detail and cut")

func bretonStripe(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Courses are indexed on the pattern, so the bars travel with the yarn.
  let row=p.v*13
  let d=abs(row-floor(row)-0.5)
  let edge=clamp(p.pixelSpan*18,0.012'f32,0.16'f32)
  let stripe=ease(0.22+edge,0.22-edge,d)*ease(3.9,4.1,row)*ease(12.1,11.9,row)
  s.dye=s.dye+(vec3(0.72,0.645,0.492)-s.dye)*stripe
  textile(p,s)

func undershirt(g:Fit,a,k:float32):Point[Local] =
  let q=if g.drape==nil:g.size.innerDraft(g.pattern.inner,a,k)
        else:Point[Local](interpolateGrid(g.drape.shirtOffset,a,2*k,drapeCols,drapeRows))
  if not g.dressed or k>=1.8:return q
  let seat=g.band(a,blend(shirtTurn,1,ease(0,0.76,k)),false)
  let w=blend(k/1.8,ease(0,1.8,k),0.70)
  let facing=a+0.46*g.stance.turn
  let easeOut=sin(PI.float32*w)
  lerp(seat,q,w)+localOffset(0.005*sin(facing),-0.006,0.005*cos(facing))*easeOut

func shirtArm(f:Fit,side:int,a,k:float32):Point[Local] =
  # The shared cap terminates at the first paired course. The knit
  # starts there, without a second bridge across the jacket's armhole.
  if f.drape==nil:return f.plainSleeve(side.float32,a,k)
  let cloth=f.drape.fabric
  let y=clamp((k-cuffStart)/11,0'f32,1'f32)*cloth.rows.float32
  Point[Local](interpolateGrid(f.drape.innerSleeve[int(side>0)],a,y,cloth.columns,cloth.rows))

proc shirtArms(art:var Sculpture,site:Mount,f:Fit,shirt:Finish) =
  let cloth=if f.pattern.inner.style==ShirtStyle.striped:shirt.coated(shader=bretonStripe) else:shirt
  for side in [-1,1]:
    let side=side # closures need their own copy
    if f.drape.innerSleeve[int(side>0)].len==0:continue
    let tube:Pattern=proc(g:Fit,u,v:float32):Point[Local]=g.shirtArm(side,-Turn*u,cuffStart+11*v)
    art.put(site,"shirtArm" & $side,f.panel(84,112,tube,true),cloth)
    let depth=f.pattern.inner.sleeves.cuff
    if depth>0:
      # Project the folded cuff along the last two live courses. Take
      # the mean direction so a local wrinkle cannot turn the hem over.
      let rows=f.drape.fabric.rows
      let width=f.drape.fabric.columns
      let points=f.drape.innerSleeve[int(side>0)]
      var axis:Vec3
      for j in 0..<width:
        axis=axis+(points[rows*width+j]-points[(rows-2)*width+j])
      let along=unit(axis)*depth
      let band:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
        let rim=tube(g,u,1).rawVec3
        let opposite=tube(g,u+0.5,1).rawVec3
        Point[Local](rim+along*v-(rim-opposite)*(0.045*v))
      art.put(site,"shirtCuff" & $side,f.panel(84,5,band,true),shirt)
      art.edge(site,"shirtEdge" & $side,proc(t:float32):Point[Local]=band(f,t,1),shirt,0.001,84)

proc innerPanels(art:var Sculpture,site:Mount,f:Fit,shirt:Finish) =
  const hem=10.45'f32
  let base:Pattern=proc(g:Fit,u,v:float32):Point[Local]=g.undershirt(-Turn*u,hem*v)
  let cloth=if f.pattern.inner.style==ShirtStyle.striped:shirt.coated(shader=bretonStripe) else:shirt
  art.put(site,"shirtBody",f.panel(160,110,base,true),cloth)
  art.edge(site,"shirtHem",proc(t:float32):Point[Local]=base(f,t,1),shirt,0.0011,160)
  if f.pattern.inner.style==ShirtStyle.henley:
    let placket:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
      let k=0.14+4.7*v
      g.undershirt((0.5-u)*blend(0.38,0.14,ease(0,4,k)),k)+localOffset(0,0,0.0015)
    art.put(site,"shirtPlacket",f.panel(10,50,placket),fabric(shirt.base*0.78))
    for i in 0..2:
      let q=placket(f,0.5,0.25+i.float32*0.32).rawVec3
      art.put(site,"shirtButton" & $i,ball(1,16,8),enamel(vec3(0.39,0.33,0.23),0,0.45),
        moveBy(q[0],q[1],q[2]+0.001)*stretch(0.005,0.005,0.002))

proc patchPocket(art:var Sculpture,site:Mount,f:Fit,side,top,height:float32,coat,thread:Finish) =
  # Clip the bottom corners and turn down the mouth. These sewn-on
  # pieces inherit the displacement of the simulated shell.
  let pocket:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    let x=2*u-1
    let a=side*((if g.pattern.released:0.76 else:0.59)+0.32*x)
    let k=top+v*height-0.14*ease(0.83,1,abs(x))*ease(0.89,1,v)
    let depth=1.4+2.4*(1-x*x)*ease(1,0.85,v)+1.7*bell((v-0.06)/0.05)
    g.draft(a,k,depth)
  art.put(site,"patch",f.panel(34,24,pocket),coat)
  art.edge(site,"mouth",proc(u:float32):Point[Local]=pocket(f,u,0),thread,0.0015)
  for i in 0..1:
    art.edge(site,"seam" & $i,proc(v:float32):Point[Local]=pocket(f,0.018+0.964*i.float32,v),thread,0.00076)
  art.edge(site,"base",proc(u:float32):Point[Local]=pocket(f,u,0.985),thread,0.00076)

proc varsityTrim(art:var Sculpture,site:Mount,f:Fit,coat,contrast:Finish,sleeves:bool) =
  let strip:Pattern=proc(g:Fit,u,v:float32):Point[Local]=
    g.draft((0.5-u)*0.18,blend(0.66,10.98,v),4+1.8*sin(PI.float32*u))
  art.put(site,"snapBand",f.panel(12,96,strip),coat)
  let snap=enamel(vec3(0.55,0.49,0.37),0.48,0.28)
  for j in 0..6:
    let q=strip(f,0.5,0.09+0.142*j.float32)
    art.put(site,"snap" & $j,ball(1,20,10),snap,
      moveBy(q.x,q.y,q.z)*stretch(0.007,0.007,0.003))
  for i in [-1,1]:
    let side=i.float32
    let half=site.child("welts" & $i,identity[Local,Local]())
    art.put(half,"pocket",f.panel(6,30,proc(g:Fit,u,v:float32):Point[Local]=
      g.draft(side*(0.91-0.33*v+0.095*u),8.43+1.38*v+0.095*u,2.5+1.6*sin(PI.float32*u))),contrast)
    if sleeves:
      for j in 0..1:
        art.put(half,"stripe" & $j,f.panel(84,6,proc(g:Fit,u,v:float32):Point[Local]=
          let a= -Turn*u
          let k=min(4.42'f32,g.pattern.sleeveEnd-1.12)+j.float32*0.51+0.27*v
          let q=g.sleeve(side,a,k).rawVec3
          let far=g.sleeve(side,a+Turn/2,k).rawVec3
          Point[Local](q+(q-far)*0.012),true),coat)

const sleeveMeridians=84
const sleeveCourses=112

func foldProfile*(panel:Mesh,columns,column:int,span=4):seq[float32] =
  ## Signed relief in metres along one warp of a closed, even-width tube.
  ## Project the midpoint's departure from a chord onto the outward radius.
  ## Sample i is at row i+span. The ends have no centred chord.
  if panel==nil or columns<4 or columns mod 2!=0 or column notin 0..<columns or
      panel.vertices.len mod columns!=0 or span<1 or span>(panel.vertices.len div columns-1) div 2:
    raise newException(ValueError,"Expected a wrapped panel, valid warp and chord span")
  let rows=panel.vertices.len div columns
  let opposite=(column+columns div 2) mod columns
  for row in span..<rows-span:
    let i=row*columns+column
    let q=panel.vertices[i].rawVec3
    let radius=q-panel.vertices[row*columns+opposite].rawVec3
    let diameter=length(radius)
    if diameter<1e-7:raise newException(ValueError,"Collapsed panel course")
    let delta=q-(panel.vertices[i-span*columns].rawVec3+panel.vertices[i+span*columns].rawVec3)*0.5'f32
    result.add dot(delta,radius)/diameter

func capTurns*(sleeve:Mesh):array[sleeveMeridians,float32] =
  ## Largest turn (degrees) along each rendered warp from the sewn edge
  ## through the first two stations. A collapsed segment is a reversal.
  if sleeve==nil or sleeve.vertices.len!=sleeveMeridians*(sleeveCourses+1):
    raise newException(ValueError,"Expected a dressTorso sleeve mesh")
  for col in 0..<sleeveMeridians:
    for row in 1..(sleeveCourses div 6):
      let i=row*sleeveMeridians+col
      let a=(sleeve.vertices[i]-sleeve.vertices[i-sleeveMeridians]).rawVec3
      let b=(sleeve.vertices[i+sleeveMeridians]-sleeve.vertices[i]).rawVec3
      let magnitude=length(a)*length(b)
      let turn=if magnitude<1e-12:180'f32
               else:radToDeg(arccos(clamp(dot(a,b)/magnitude,-1'f32,1'f32)))
      result[col]=max(result[col],turn)

proc dressTorso*(art:var Sculpture,parent:Mount,cut:CoatCut,breath=0'f32,brace=0'f32,
                 collar=identity[Local,Local](),boundCollar=false,sleeves=true,
                 build=TorsoBuild.byCut,stance=Stance(),drape:DrapeFrame=nil,
                 pattern=(if drape==nil:patterns[cut] else:drape.pattern),swatch=Swatch(),
                 detail=GarmentDetail.standard,showShirtArms=false,waistOnly=false) =
  ## Use the same parent as addReaction. The collar transforms the entire
  ## outfit. Omit the resting sleeves when a shot supplies arm targets.
  if not (breath>=0 and breath<=1 and brace>=0 and brace<=1):
    raise newException(ValueError,"Expected breath and brace in [0,1]")
  pattern.validate()
  checkDetail(cut,detail)
  checkCollar(cut,pattern)
  let blockId=if build==TorsoBuild.byCut:houseBlocks[cut] else:build
  if drape!=nil:
    if drape.cut!=cut or drape.build!=blockId or drape.pattern!=pattern:
      raise newException(ValueError,"Drape does not match coat and body")
  let size=if drape==nil:blocks[blockId] else:drape.size
  let f=Fit(pattern:pattern,drape:drape,cut:cut,size:size,stance:stance,breath:breath,brace:brace)
  let cloth=coatCloth(cut,if drape==nil:swatch else:drape.swatch)
  let coat=if detail==GarmentDetail.breton:cloth.coated(shader=bretonStripe) else:cloth
  let sleeveFinish=if detail==GarmentDetail.varsity:fabric(vec3(0.61,0.489,0.308)) else:coat
  let dye=coat.base
  let site=parent.child("tailoring",collar)
  let split=f.separateShirt or pattern.turned
  art.put(parent,if cut==flight:"tunic" else:"coat",f.panel(184,(if waistOnly:108 else:132),proc(g:Fit,u,v:float32):Point[Local]=
    # Tuck the neckline behind the lining, including at oblique angles.
    let k=(if waistOnly:9 else:11)*v
    var a= -Turn*u
    if split:
      # Open the outer shell at the V under the turned lapel. Keep the
      # shoulder columns on their original meridians.
      let gap=if g.pattern.turned:g.pattern.frontGap(k)
        elif cut==tweed:max(0'f32,opening(cut,min(k,8'f32))-0.028)
        else:max(0'f32,opening(cut,min(k,5.94'f32))-0.049)*ease(5.94,4.78,k)
      a+=(2*float32(u>0.5)-1)*gap*ease(0.25,0,min(u,1-u))
    g.coatShell(a,k,if g.pattern.layered:0'f32 else: -11*ease(0.97,0,k)),not split,shellPanel),coat,collar)
  if drape!=nil:
    var report=drape.report
    report.name=art.pieces[^1].id.string
    art.dynamics.add report
  let reveal=showShirtArms and drape!=nil and drape.innerSleeve[0].len>0
  if sleeves:
    for i in [-1,1]:
      let i=i # Closures below need their own copy.
      let side=i.float32
      if reveal:
        # Section the shell at the first simulated ring. Return the
        # facing over the cut so the two exposed edges read as layers.
        art.put(site,"cap" & $i,f.panel(84,12,proc(g:Fit,u,v:float32):Point[Local]=
          g.sleeve(side,-Turn*u,cuffStart*v),true),sleeveFinish)
        art.put(site,"armFacing" & $i,f.panel(84,2,proc(g:Fit,u,v:float32):Point[Local]=
          lerp(g.sleeve(side,-Turn*u,cuffStart),g.shirtArm(i,-Turn*u,cuffStart),v),true),fabric(dye*0.68))
        continue
      art.put(site,"sleeve" & $i,f.panel(sleeveMeridians,sleeveCourses,proc(g:Fit,u,v:float32):Point[Local]=
        g.sleeve(side,-Turn*u,g.pattern.sleeveEnd*v),true,if i<0:leftPanel else:rightPanel),sleeveFinish)
      if drape!=nil and drape.arm.side==i:
        # Turn under the open sleeve edge, then sew on two narrow bands.
        let a=drape.arm
        let cuff=site.child("cuff",identity[Local,Local]())
        let edgeColor=enamel(dye*0.54,0,0.72)
        let facing=patch(84,8,proc(u,v:float32):Point[Local]=
          let section=a.armSection(12)
          let rim=f.sleeve(side,-Turn*u,12).rawVec3
          let radius=rim-section.centre
          Point[Local](section.centre+radius*(1-0.25*v)+
            a.lower*(0.002*sin(v*Turn/2)-0.009*v*v)),true)
        art.put(cuff,"facing",facing,edgeColor)
        for j in 0..1:
          let k=11.84'f32-0.29*j.float32
          art.edge(cuff,"braid" & $j,proc(u:float32):Point[Local]=
            f.sleeve(side,-Turn*u,k),edgeColor,if j==0:0.0012 else:0.002,84)
  let trim=enamel(dye*0.56,0,0.74)
  if cut==pullover:
    art.knitBands(site,f,coat,sleeves,waistOnly)
    if detail==GarmentDetail.varsity:art.varsityTrim(site,f,coat,sleeveFinish,sleeves)
    return
  let shirt=case cut
    of tweed:fabric(if detail==GarmentDetail.evening:vec3(0.68,0.72,0.72) else:vec3(0.419,0.385,0.31))
    of shawl:fabric(if detail==GarmentDetail.cardigan:vec3(0.56,0.45,0.31) else:vec3(0.168,0.136,0.082)).coated(shader=ribbed)
    else:
      if pattern.layered:coatCloth(pullover,pattern.inner.cloth)
      elif detail==GarmentDetail.field and pattern.turned:fabric(vec3(0.046,0.042,0.034)).coated(shader=ribbed)
      else:fabric(dye*0.37)
  if pattern.layered:
    art.innerPanels(site,f,shirt)
    if sleeves and drape!=nil:art.shirtArms(site,f,shirt)
  else:
    art.put(site,"lining",f.panel(192,28,proc(g:Fit,u,v:float32):Point[Local]=
      let a= -Turn*u
      if g.pattern.turned and g.dressed:
        return lerp(g.band(a,blend(shirtTurn,1,v),false),g.draft(a,0.93,-6),ease(0.35,1,v))
      let q=neck(g,a,v)
      # The rear knit turns under the coat collar at the nape.
      if g.dressed or (g.cut!=shawl and not g.pattern.shaped):return q
      let tuck=if g.pattern.shaped:0.009*ease(0.32,-0.32,cos(a))*ease(0.12,0.52,v)
        else:0.005*ease(0.15,-0.36,cos(a))*ease(0.22,0.64,v)
      Point[Local](q.rawVec3-vec3(sin(a+g.stance.turn),0,cos(a+g.stance.turn))*tuck),true),shirt)
  if f.dressed:
    art.edge(site,"shirtFold",proc(t:float32):Point[Local]=
      f.band(-Turn*t,if pattern.turned:shirtTurn else:0'f32,false),shirt,0.0009,128)
  if pattern.turned:art.turnDown(site,f,coat,shirt,trim)
  elif cut in {shawl,tweed}:art.lapels(site,f,coat,shirt,trim,detail)
  else:art.stand(site,f,coat,trim)
  if boundCollar:
    art.edge(site,"piping",proc(t:float32):Point[Local]=
      neck(f,-Turn*t,0.22),trim,0.0052,144)
  art.seams(site,f,coat,trim,sleeves and not reveal,detail)
  art.fastening(site,f,coat,trim)
  if pattern.quarterRise>0 and not waistOnly:
    art.suitFinish(site,f,coat,trim,shirt,sleeves and not reveal)
  if detail in {GarmentDetail.chore,GarmentDetail.field}:
    for i in [-1,1]:
      art.patchPocket(site.child("hipPocket" & $i,identity[Local,Local]()),f,i.float32,8.03,2.22,coat,trim)
  if detail==GarmentDetail.chore:
    art.patchPocket(site.child("breast",identity[Local,Local]()),f,1,4.94,1.98,coat,trim)
  elif cut!=shawl:art.pocket(site,f,coat,trim)

func handMount(endAt,axis:Vec3,left:bool,hang:float32):Pose =
  if hang notin 0'f32..1'f32 or length(axis)<0.99:
    raise newException(ValueError,"Invalid wrist direction or hang")
  # With a raised, vertical sleeve the two directions can cancel.
  # Use the forward arc in that case to keep the socket well defined.
  let down=if hang==0:axis
           elif axis[1]>0.99999:vec3(0,cos(PI.float32*hang),sin(PI.float32*hang))
           else:unit(axis*(1-hang)+vec3(0,-hang,0))
  let side=if left:1'f32 else: -1'f32
  # Orient the palm inwards and the thumb forwards. The cast hand
  # grows along +Y, with its wrist crease 17 mm behind its origin.
  moveBy(endAt[0],endAt[1],endAt[2])*pitch(radians(arctan2(down[2],down[1])))*
    roll(radians(-arcsin(clamp(down[0],-1'f32,1'f32))))*
    yaw(radians(-side*1.46))*stretch(side,1,1)*moveBy(0,0.022,0)

func wristMount*(anchors:HandAnchors,left=false,hang=0'f32):Pose =
  handMount(anchors.wrist[int(left)],anchors.axis[int(left)],left,hang)

func cuffMount*(frame:DrapeFrame,left=false,hang=0'f32):Pose =
  ## Measure the fabric edge in the parent frame. Average whole courses
  ## to avoid tracking a single ripple around the sleeve.
  ## Hang blends the hand toward vertical while preserving the cuff centre.
  if hang notin 0'f32..1'f32:raise newException(ValueError,"Invalid wrist hang")
  if frame==nil:raise newException(ValueError,"Missing sleeve frame")
  if frame.sleeveLength!=SleeveLength.full:raise newException(ValueError,"Use skeletal wrists for short sleeves")
  let points=frame.sleevePoints[int(left)]
  let width=frame.fabric.columns
  if width<1 or points.len<3*width:
    raise newException(ValueError,"A wrist socket needs a simulated sleeve")
  func centre(ring:int):Vec3 =
    let stop=points.len-ring*width
    for i in stop-width..<stop:result=result+points[i].rawVec3
    result=result*(1'f32/width.float32)
  let endAt=centre(0)
  let axis=unit(endAt-centre(2))
  handMount(endAt,axis,left,hang)
