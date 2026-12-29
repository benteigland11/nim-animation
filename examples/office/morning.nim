## The Unasked, V3, lines 622–658. Morning in Vale's office.
import sculpt/staging
import ../outskirts/[principals,passage]
from ../outskirts/ensemble import builds

type
  Role* = enum Vale, Corin
  Item* = enum broth, volume, journals, pod
  Angle* = enum doorway, service, library, pickup, fingers, carryWide, window, street, reaction, returnDesk
  Morning* = StagePlan[Role,Item,Angle]

const
  approachLead* = 1.50
  windowHold* = 2.18
  castId*:array[Role,Player] = [edrinVale,corinDace]
  south=3.141593'f32
  west= -south/2
  shelf=stageMark(vec3(-0.22,0,1.275),south)
  door=stageMark(vec3(0.57,0,2.13),south)
  corner* = vec3(0.14,0.826,0.70)
  shelfTop* = vec3(-0.22,0.799,0.875)
  stack* = vec3(0.14,0.88,0.475)
  windowCentre* = stageMark(vec3(0,0,-1.19),south)
  deskEnd* = vec3(0.21,0,0.06)
  aisle = roundPast(deskEnd,south)
  glass=stageMark(vec3(0.57,0,-1.19),south)
  gate* = vec3(0,-4,-9)

func roleAt(a:Role,m:StageMark,route:RouteMode):StageRole =
  let who=castId[a]
  StageRole(style:styles[who].withGait(manners[who]),build:builds[who],mark:m,routeMode:route)

func morning*(cup=corner,stillness=3.0,reverse=0.0,
              vessel=propFeel(0.46,hot=true),manner=HandlingStyle.instinctive,hold=takeCradle,opening=0.68'f32,walking=true,coverage=true,
              singleAngle=false,route=RouteMode.dynamic,aroundDesk=true,
              valeProfile=actorProfile(61,Temperament.stern),lookOutside=windowHold,
              lines:seq[ActorLine[Role]]= @[],phoneReverse=0.0):Morning =
  let curved=aroundDesk and walking and route!=RouteMode.marked
  let bend=if curved:aisle else:CornerPass()
  let destination=if curved:windowCentre else:glass
  let serve=stageMark(vec3(cup[0]+0.397,0,cup[2]),west)
  let stoppedGrip=case hold
    of cradleLeft,takeCradle,takeHandle:leftHandle
    of cradleRight:rightHandle
    else:hold
  let servingGrip=if walking:rightHandle else:stoppedGrip
  directScene(Role,Item,Angle):
    castAt Vale, roleAt(Vale,shelf,route), valeProfile
    castAt Corin, roleAt(Corin,door,route), actorProfile(59).actingAs(RoleStyle.perceptive)
    reading lines
    Vale.carries volume, width=0.16, feel=propFeel(2.4,flatSides=true)
    Corin.carries broth, servingGrip, feel=vessel
    resting journals, stack+vec3(0.03,0,0.02), width=0.196
    resting pod, gate-vec3(0,0,13)

    cutTo doorway
    Vale.notices volume
    Corin.walkTo serve
    cutTo service, -0.45
    labelBeat "serve"
    Corin.looksAt cup
    Corin.setsDown broth, cup
    Corin.straightens journals, stack
    Corin.looksAt shelf.floor+vec3(0,1.68,0)
    Corin.nods()
    cutTo library
    Corin.exitTo stageMark(door.floor,0)

    Vale.setsDown volume, shelfTop
    Vale.notices broth
    if walking:
      Vale.walkTo stageMark(vec3(glass.floor[0],0,shelf.floor[2]),south)
      # Pick up the turn out of the shelves before the reaching stride.
      cutTo pickup, (if route==RouteMode.marked:0.0 else: -approachLead)
      labelBeat "lift"
      Vale.takesAlong broth, destination, manner=manner, around=bend
      if coverage and not singleAngle:
        cutOnGrip broth, fingers, -0.37
        cutOnGrip broth, carryWide, 0.52
      if not singleAngle:
        cutTo window, -0.70
    else:
      Vale.walkTo stageMark(vec3(serve.floor[0],0,shelf.floor[2]),south)
      Vale.walkTo serve.openToward(glass,if hold==bothHands:0'f32 else:opening)
      cutTo pickup, -0.35
      labelBeat "lift"
      Vale.picksUp broth, hold, manner=manner
      Vale.looksAt vec3(0,1.4,-3)
      cutTo window
      Vale.walkTo glass
    labelBeat "glint"
    Vale.notices pod
    raw:
      if phoneReverse>0:stage.cutTo(reaction,phoneReverse)
    # Preserve the reference timing of the marked and stopped studies.
    pauseFor (if walking and route!=RouteMode.marked:lookOutside else:0.68)
    cutTo street, reverse
    pod.travelsTo gate, 3.2
    cutTo reaction
    labelBeat "silence"
    Vale.feels feeling(Emotion.nervous,0.44), stillness.float32
    pauseFor stillness
    cutTo returnDesk
    Vale.walkTo (if walking:serve.openToward(destination,0.46) else:serve), around=bend
    Vale.looksAt cup
    labelBeat "return"
    Vale.setsDown broth, cup
    pauseFor 0.80
