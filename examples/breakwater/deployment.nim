## Linkage tracks in the moving cab frame. Positive pitch raises the boom.

import sculpt/motion
from sculpt/industrial import RamStroke,ramStroke,ramTravel,seatKick,ramSeated
import ./blocking
export blocking

# All stops use the same source clock as the solved hinges. The drive
# seats positively. Only its support or attached load takes the shock.
func ram*(first,last:int):RamStroke =
  ramStroke(seconds(first.float32/24),seconds(last.float32/24))
func throwAt*(r:RamStroke,f:float32):float32=r.ramTravel(seconds(f/24))
func kick*(r:RamStroke,f:float32,hz=3.4'f32,loss=10'f32):float32 =
  r.seatKick(seconds(f/24),hz,loss)
func seats*(r:RamStroke,a,b:float32):bool=r.ramSeated(seconds(a/24),seconds(b/24))

# Keep the actor's motion in blocking. The rams below only move hardware
# in a parent frame. One compiled bank per side feeds image and foley.
func armorDrives(side:RigSide):auto =
  let lag=if side==port:7 else:0
  var ribs:array[4,RamStroke]
  for i in 0..3:
    let start=96+5*i+lag
    ribs[i]=ram(start,start+[3,11,4,14][i])
  # Fan open from the top of each pipe. A lower collar can only set
  # down once the one above it has finished travelling.
  var collars:array[2,array[5,RamStroke]]
  for pipe in 0..1:
    var at=98+lag+pipe*10
    for i,duration in [3,6,2,8,3]:
      collars[pipe][i]=ram(at,at+duration)
      at+=duration
  var guards:array[2,array[4,RamStroke]]
  for row in 0..1:
    for j,duration in [14,4,9,3]:
      let at=114+lag+row*6+4*j
      guards[row][j]=ram(at,at+duration)
  (ribs:ribs,collars:collars,guards:guards, mantle:ram(141+lag,148+lag), sleeve:ram(129+lag,132+lag*2),
   knee:ram(102+lag,119-lag), shin:ram(113+lag,117+lag*2))

const
  # Inner light creeps up while the short-travel corner snaps shut.
  glassLift* = [ram(45,60),ram(49,57),ram(44,50)]
  glassClear* = ram(51,60)
  glassTurn* = ram(51,61)
  glassTraverse* = [ram(61,68),ram(62,70)]
  glassDock* = ram(70,78)
  drives* = [port:armorDrives(port),starboard:armorDrives(starboard)]
  visorLift* = ram(131,141)
  opticIndex* = [ram(134,139),ram(147,154),ram(179,186),ram(210,215)]
  ankleLock* = ram(185,197)

func glassFrame*(f,s:float32):float32 =
  if s<0:f-1 else:f

type
  Derrick* = object
    bearing*,rail*:Pose
    stages*:array[3,Pose]
    unlock*,spread*,draw*,tip*:float32

func socketAt*(p:Pose,x,y,z:float32):Vec3=p.apply(localPoint(x,y,z)).rawVec3

func ribRail*(cab:Pose,side:RigSide):tuple[base,seat:Vec3] =
  # Hoses, plate catches and sound follow the same run below the well.
  let s=side.signOf
  (vec3(s*0.488,-0.214,0.367),cab.socketAt(s*0.846,-0.566,0.941))

func ribPivot*(cab:Pose,side:RigSide,index:int):Vec3 =
  let (base,seat)=cab.ribRail(side)
  base+(seat-base)*(0.15+0.21*index.float32)

func key(frame:int,value:float32):motion.Cue[float32] =
  cue(seconds(frame.float32/24),value,smoother)

const
  # The outer sleeve clears the arm before the outrigger rolls forward.
  # Each stage runs to its own end stop. Tip, fan and pitch keep
  # separate schedules so the whole boom never eases as one piece.
  telescope* = [ram(56,62),ram(69,85),ram(90,95)]
  raiseBoom* = [ram(55,71),ram(78,84),ram(92,101)]
  nozzle* = ram(96,110)
  dropBoom* = ram(112,119)
  hoist=track(key(101,0),key(113,-19),key(124,-7),key(138,-12))
  fan=track(key(62,0),key(90,29),key(108,61),key(122,41),key(138,49))
  seat=track(key(94,0),key(110,1.0),key(120,0.78),key(134,0.94))

func boomFrame*(f:float32,side:RigSide):float32 =
  if side==port:f-4 else:f

func derrick*(f:float32,side:RigSide):Derrick =
  let s=side.signOf
  let local=boomFrame(f,side)
  let t=seconds(local/24)
  result.unlock=phase(local,44,56)
  for ram in telescope:result.draw+=ram.throwAt(local)/3
  result.spread=seat.at(t)
  result.tip=nozzle.throwAt(local)
  let yieldAngle=9*pulse(f,195,201,210)-3*pulse(f,205,211,224)+
    39*ankleLock.kick(f-(if side==port:1.5'f32 else:0'f32),3.7,7)
  # Let the first boom clear the shoulder while the other is still
  # nested. After the step the search heads sweep, then fold home in turn.
  let check=if side==port:local-6 else:local
  let search=pulse(check,208,223,241)
  let uncage=dropBoom.throwAt(local)+0.52*dropBoom.kick(local)-phase(local,123,133)
  var pitchDrive=0'f32
  for i,ram in raiseBoom:
    pitchDrive+=[28'f32,34,21][i]*(ram.throwAt(local)+0.72*ram.kick(local,3.6,9))
  let a=pitchDrive+hoist.at(t)-yieldAngle+14*uncage+11*search
  let r=fan.at(t)+s*6*pulse(f,150,179,217)-11*uncage-16*search
  let root=vec3(s*(1.015+0.365*result.unlock+0.30*result.spread),
                1.009-0.56*result.spread,-1.07+0.38*result.spread)
  result.bearing=root.shift*rz(-s*r)
  result.rail=result.bearing*rx(a)
  for i in 0..2:
    let j=i.float32
    # Add individual sleeve travel along the rail. The outer stage
    # inherits the inner slide and keeps going after that motor stops.
    var slide=0'f32
    for k in 1..i:slide+=telescope[k].throwAt(local)
    if i>0:slide/=j
    # The three channels sit on parallel nested rails.
    result.stages[i]=result.rail*moveBy(0,j*0.148,-0.71-j*(1.292-0.95*slide-0.273*search-0.18*uncage))*
        rx(-j*14*result.spread)*ry(-s*j*12*result.spread)
