from ./dynamics import SurfaceTrack
## Compile a casting choice into an immutable garment specification.
import std/macros
import ./tailoring
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export tailoring

type
  FitStyle* = enum tailored, closeFit, relaxedFit
  Garment* = object
    cut*:CoatCut
    pattern*:CoatPattern
    cloth*:Swatch
    support*:ShoulderSupport
  Costume*[Actor:enum] = object
    wearer*:Actor
    garment*:Garment

const
  charcoalWool* = suiting(vec3(0.034,0.041,0.054),SuitWeave.twill,
    weight=0.92,flex=1.12,roughness=0.76,sheen=0.24)
  midnightSerge* = suiting(vec3(0.021,0.046,0.085),SuitWeave.twill,
    weight=1.08,flex=0.85,roughness=0.72,sheen=0.27)

func garment*(cut:CoatCut,pattern=patterns[cut],cloth=Swatch(),
              support=ShoulderSupport.basic):Garment =
  checkCollar(cut,pattern)
  Garment(cut:cut,pattern:pattern,cloth:cloth,support:support)

func costumeFor*[A:enum](actor:A,wear:Garment,fit=tailored,fabric=wear.cloth,
                         physics=wear.support):Costume[A] =
  ## Pattern ease is in millimetres per side. The wearer's own measurements
  ## enter when preparing the take. Keep the canvas and sleeve allowances.
  var p=wear.pattern
  let add=case fit
    of tailored:0'f32
    of closeFit: -4'f32
    of relaxedFit:6'f32
  p=p.withCollarEase(clamp(p.collarEase+0.25*add,0'f32,5'f32))
  p.chestEase+=add
  p.waistEase+=1.5*add
  p.skirtEase+=add
  discard coatPattern(p.chestEase,p.waistEase,p.skirtEase,p.crown,p.underarm,p.scye,p.roll)
  Costume[A](wearer:actor,garment:garment(wear.cut,p,fabric,physics))

func costumeFor*[A:enum](actor:A,wear:Garment,fit:FitProfile,fabric=wear.cloth,
                         physics=wear.support):Costume[A] =
  Costume[A](wearer:actor,garment:garment(wear.cut,wear.pattern.withFitProfile(fit),fabric,physics))

template refit*[A:enum](choice:static[Costume[A]],fit:static[FitProfile]):Costume[A] =
  ## Apply the same named fit to an existing costumed actor at compile time.
  const fitted=costumeFor(choice.wearer,choice.garment,fit)
  fitted

template panelCut*[A:enum](choice:static[Costume[A]],
    chest,waist,hem,front,blade,shortenFront:static[int]):Costume[A] =
  ## Recut a wardrobe item in millimetres without changing the wearer,
  ## cloth, shoulder support, canvas, collar or armhole.
  const recut=block:
    var look=choice
    look.garment.pattern=look.garment.pattern.withPanelEase(
      chest.float32,waist.float32,hem.float32,front.float32,blade.float32,shortenFront.float32)
    look
  recut

macro dress*(actor,body:untyped):untyped =
  ## One wear line. Optional fit, fabric and physics in any order.
  result=directiveCall(bindSym"costumeFor",body,["wear"],["fit","fabric","physics"],actor)
  # A bare support mode in this scope can share a name with an acting cue.
  for i in 2..<result.len:
    let arg=result[i]
    if arg[0].eqIdent("physics") and arg[1].kind==nnkIdent:
      for mode in ShoulderSupport:
        if arg[1].eqIdent($mode):
          arg[1]=newDotExpr(bindSym"ShoulderSupport",arg[1])

func castWardrobe*[A:enum](choices:varargs[Costume[A]]):array[A,Costume[A]] =
  ## Check coverage once and bind by actor ID, regardless of declaration order.
  var assigned:array[A,bool]
  for choice in choices:
    let who=choice.wearer
    if assigned[who]:raise newException(ValueError,"Two costumes for " & $who)
    assigned[who]=true
    result[who]=choice
  for who,hasCostume in assigned:
    if not hasCostume:raise newException(ValueError,"Missing costume for " & $who)

proc prepareDrape*[A:enum](choice:Costume[A],builds:array[A,TorsoBuild],track:TorsoTrack,
                           reach:SleeveReach=nil,sleevePhysics=true,
                           sleeves=fittingSleeves,grade=TorsoGrade(),actor:BodyTake=nil,feedback=true,under:SurfaceTrack=nil):DrapeRig =
  ## Each call starts a fresh solver. No actor or simulation state lives in a preset.
  let spec=choice.garment
  prepareDrape(spec.cut,builds[choice.wearer],track,reach,sleevePhysics,sleeves,
    spec.pattern,spec.support,spec.cloth,grade,actor,feedback,under)
