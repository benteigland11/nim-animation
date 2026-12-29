## Walk a supporting actor past a mark at an absolute time. The visible
## performance is framed above the waist behind a booth, sill or parapet.
import std/math
import ./[procession, subtext]

type
  Crossing* = object
    mark: Point[World]
    heading, speed, at: float32
    style: WalkStyle
  Passer* = object
    face: CastFace
    cut: CoatCut
    build: TorsoBuild
    cloth: Swatch

func crossAt*(mark:Point[World], heading:Radians, seconds,speed:float32,
              style:WalkStyle):Crossing =
  ## Heading zero walks along +Z. Speed is actual metres per second.
  ## Mark the floor, not the eye. Validate constant cues before building faces.
  let angle = heading.toFloat32
  if not (isFinite(mark.rawVec3) and isFinite(angle) and isFinite(seconds) and
          isFinite(speed) and speed>0):
    raise newException(ValueError,"Expected a finite walking cue and positive speed")
  discard style.walkBeat(0)
  Crossing(mark:mark,heading:angle,speed:speed,at:seconds,style:style)

func crossingAt*(cue:Crossing,t:Tick):tuple[site:Pose,step:WalkBeat] =
  ## Signed travel keeps the same phase on either side of a cut.
  let distance = (int64(t).float32/48000 - cue.at)*cue.speed
  result.step = cue.style.walkBeat(distance)
  let p = cue.mark.rawVec3
  result.site = moveBy(p[0],p[1],p[2])*yaw(radians(cue.heading))*result.step.placement

proc passer*(face:CastFace,cut:CoatCut,build:TorsoBuild,cloth:Swatch):Passer =
  if face==nil or build==TorsoBuild.byCut:
    raise newException(ValueError,"Expected a cast face and explicit torso build")
  Passer(face:face,cut:cut,build:build,cloth:cloth)

proc walkPast*(art:var Sculpture,name:string,actor:Passer,cue:Crossing,t:Tick,
               turn=0'f32,down=0.025'f32) =
  ## The lower body drives weight transfer but stays hidden by set geometry.
  ## Full-length views need addStride, walkingHands and a fitted drape.
  let (placement,step) = cue.crossingAt(t)
  let site = root().child(name,placement)
  let phase = step.gait.phase
  let aim = worldPoint(3*sin(turn),-3*down,3*cos(turn))
  let look = shiftFocus(aim,aim,0,follow=0).directLook(actor.face.role,t,expression(),
    Reaction(breath:0.3+0.16*sin(phase*0.32)),yawOffset=turn+0.015*sin(phase),
    pitchOffset=down+0.012*sin(2*phase),bank=0.016*cos(phase))
  let pose = step.carryStep(look,actor.build)
  let body = pose.body
  art.dressTorso(site,actor.cut,body.response.breath,body.response.brace,body.collar,
    build=actor.build,stance=step.stance,swatch=actor.cloth)
  let mark = site.worldPoint(Point[Local](aim.rawVec3+step.lift))
  art.addCastHead(site.child("cast",body.head),actor.face,body.face,mark,
    teeth=false,motion=actor.face.role.reactionMotion(body,pose.crown))
