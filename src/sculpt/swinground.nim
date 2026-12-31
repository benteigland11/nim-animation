## Catch hold of something, swing round it and let go as something else. A machine that is
## moving too fast to stop grabs what is in its way, digs its feet in, and is whipped round to
## face the way it came. It folds while it hangs on, and is on its wheels when it lets go.
##
## Two bodies on a road, joined by an arm. The one that holds on turns itself with its feet:
## what the road gives them, and no more, whips it round. What it holds is dragged by the hand,
## scrubs sideways on its own tyres, and is flung when the hand opens. Neither path is drawn.
##
##   let s=swingRound(start,frame,velocity,spin,18_000,van,arm=2.4,hold=1.1,faces=him,outline)
##   s.roll      ## A `Tumble`: its frame, and how much of the change is behind it.
##   s.tow(t)    ## Where the thing it holds is, until it lets go.
import std/math
import ./[compose,brawl,tumblefold]
from ../mesh/rig import quatFromAxisAngle,quatToAffine

type
  Held* = object
    at*:Pose           ## Middle of it, on its wheels.
    velocity*:Vec3
    spin*:float32      ## Radians a second about up.
    size*:Vec3
    mass*:float32
    grip*:Vec3         ## Where the hand is, in its own frame.
    base*,track*:float32 ## Between its axles, and between its wheels.
  Swing* = object
    roll*:Tumble
    letGo*:float32
    load*:Held         ## As it was let go of.
    paths:seq[Pose]
    pulls:seq[float32]
const tick=1'f32/480

func across(a,b:Vec3):float32=a[2]*b[0]-a[0]*b[2] ## The turn about up that a push `b` at `a` gives.
func whirl(w:float32,r:Vec3):Vec3=vec3(w*r[2],0,-w*r[0])
func flat(v:Vec3):Vec3=vec3(v[0],0,v[2])
func shifted(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func headed(a:float32):Pose=spin(0,a*180/PI.float32,0)
func apart(a,b:float32):float32 =
  ## The short way from one heading to another, radians.
  result=(b-a) mod (2*PI.float32)
  if result>PI.float32:result-=2*PI.float32
  if result< -PI.float32:result+=2*PI.float32
func headingOf(p:Pose):float32 =
  ## The turn about up that leaves the least tilt over.
  let c=p.cols
  arctan2(c[2][0]-c[0][2],c[0][0]+c[2][2])

proc swingRound*(start:float32,at:Pose,velocity,spins:Vec3,mass:float32,load:Held,arm,hold:float32,faces:Vec3,
                 outline:Outline,shoulder=vec3(0,0,0.8),part=0.42'f32,grip=0.8'f32,tyres=1.2'f32,shove=4'f32,
                 upright=0.55'f32,closing=0.6'f32,stance=1.7'f32,lifts=0.3'f32,catches=0.12'f32,longest=4'f32):Swing =
  ## It has hold of `load` at `start`, moving and turning as given. It hangs on for `hold`
  ## seconds, through `part` of its change, and shoves off at `shove` metres a second. Then it
  ## finishes the change in `closing` seconds and turns its nose to `faces`. `upright` is how
  ## long it takes to get its feet under it, `stance` how wide it stands on them. Its hands
  ## close `catches` seconds in, and nothing pulls before that.
  const steps=40
  var clouds:seq[seq[Vec3]]
  var middles:seq[Vec3]
  for i in 0..steps:
    clouds.add outline(i.float32/steps)
    if clouds[^1].len==0 or clouds[^1].len!=clouds[0].len:raise newException(ValueError,"An outline must keep its points")
    var q=vec3(0,0,0)
    for v in clouds[^1]:q=q+v*(1/clouds[^1].len.float32)
    middles.add q
  # Its middle moves as it folds, and does not jitter with the corners it is read from.
  for pass in 0..2:
    let was=middles
    for i in 1..<steps:middles[i]=(was[i-1]+was[i]*2+was[i+1])*0.25'f32
  let turn0=shifted(at.translationPart* -1)*at
  let yaw0=turn0.headingOf
  let tilt=headed(-yaw0)*turn0
  let sway=vec3(spins[0],0,spins[2])
  var here=at.point(middles[0])
  var go=velocity
  var (yaw,turning)=(yaw0,spins[1])
  let away0=shifted(load.at.translationPart* -1)*load.at
  var (there,drift)=(load.at.translationPart,flat(load.velocity))
  var (theirs,wheeling)=(away0.headingOf,load.spin)
  let slope=headed(-theirs)*away0
  let level=there[1]
  let (own,his)=(mass*(1.6'f32*1.6'f32),load.mass*(load.size[0]*load.size[0]+load.size[2]*load.size[2])/12)
  var (way,aloft,still,swung,hauled)=(0'f32,0'f32,0'f32,0'f32,0'f32)
  var rounds:seq[float32]
  var frames:seq[Pose]
  var slaps:seq[Slap]
  var first= -1'f32
  for i in 0..int(longest/tick):
    let t=i.float32*tick
    let holding=t<hold
    # Two strokes with a stop between them, while the load comes on to its arms.
    way=if holding:part*(0.72'f32*smoothstep(0,0.42'f32*hold,t)+0.28'f32*smoothstep(0.68'f32*hold,hold,t))
        else:lerp(part,1'f32,smoothstep(0,1,(t-hold)/closing))
    let place=way*steps
    let k=min(int(place),steps-1)
    let w=place-k.float32
    let middle=middles[k]*(1-w)+middles[k+1]*w
    # What is left of the way it was going over when it caught hold.
    let over=length(sway)
    let falling=if over>1e-4:quatToAffine[Local,Local](quatFromAxisAngle(sway*(1/over),(over*t*(1-0.5'f32*min(1'f32,t/upright))).float64).value) else:moveBy(0,0,0)
    let turned=headed(yaw)*(headed(-yaw0)*falling*headed(yaw0)*tilt).settle(moveBy(0,0,0),smoothstep(0,upright,t))
    var low=0'f32
    var under=vec3(0,0,0)
    for n in 0..clouds[k].high:
      let r=turned.point(clouds[k][n]*(1-w)+clouds[k+1][n]*w-middle)
      if r[1]<low:(low,under)=(r[1],r)
    # Once it has caught hold it is hauled down on to its feet, and stays on them.
    let down=here[1]+low<=0.012 or t>=catches
    if down:
      if go[1]< -1.2 and aloft>0.02:slaps.add Slap(t:start+t,speed: -go[1],at:vec3(here[0]+under[0],0,here[2]+under[2]))
      here[1]= -low
      go[1]=0
      aloft=0
    else:
      aloft+=tick
      go[1]-=gravity*tick
    if i mod 2==0:
      frames.add shifted(here)*turned*shifted(middle* -1)
      rounds.add way
      # Its tail comes up off the road under the pull.
      let up=lifts*smoothstep(catches,catches+0.25'f32,t)*(1-smoothstep(hold-0.2'f32,hold,t))
      let nose=arcsin(clamp(up/load.size[2],0'f32,0.3'f32))*180/PI.float32
      result.paths.add moveBy(there[0],lerp(there[1],level,smoothstep(0,0.3,t))+up/2,there[2])*headed(theirs)*slope.settle(spin(nose*(if load.grip[2]<0:1'f32 else: -1'f32),0,0),smoothstep(0,0.35,t))
      result.pulls.add hauled/(2*tick)
      hauled=0
    let onTyres=smoothstep(0.6'f32,0.95,way)
    let bite=lerp(grip,tyres,onTyres)
    if down:
      let speed=length(flat(go))
      if speed>1e-3:go=go-flat(go)*(min(bite*gravity*tick,speed)/speed)
    # Its feet turn it to face what it holds, and then where it is going.
    let hand=headed(theirs).point(load.grip)
    let sight=if holding:there+hand-here else:faces-here
    var off=yaw.apart(arctan2(sight[0],sight[2]))
    if abs(turning)>0.8 and off*turning<0 and abs(off)>1.05:off+=2*PI.float32*(if turning>0:1'f32 else: -1'f32)
    let most=bite*gravity*mass*stance/own # Radians a second, every second.
    let wanted=(if off<0: -1'f32 else:1'f32)*min(sqrt(1.3'f32*most*abs(off)),8*abs(off))
    if down:turning+=clamp(wanted-turning,-most*tick,most*tick)
    # Each of its load's tyres holds the road as well as it can.
    for a in [-0.5'f32,0.5]:
      for b in [-0.5'f32,0.5]:
        let r=headed(theirs).point(vec3(a*load.track,0,b*load.base))
        let v=drift+whirl(wheeling,r)
        let speed=length(v)
        if speed<1e-3:continue
        let light=if holding and (b*load.grip[2]>0):0.35'f32 else:1'f32 # The end it has hold of.
        let j=v*(-min(0.75'f32*gravity*tick*load.mass/4*light,speed*load.mass/4)/speed)
        drift=drift+j*(1/load.mass)
        wheeling+=across(r,j)/his
    # The arm. It never lets the two come further apart, and it shortens as it pulls.
    let caught=holding and t>=catches
    if caught and first<0:first=length(flat(there+hand-here-headed(yaw).point(shoulder)))
    let reach=lerp(first,arm,smoothstep(catches,min(catches+0.35'f32,hold),t))
    for pass in 0..3:
      let mine=headed(yaw).point(shoulder)
      if caught:
        let gap=flat(there+hand-here-mine)
        let long=length(gap)
        if long>1e-3:
          let n=gap*(1/long)
          let v=dot(drift+whirl(wheeling,hand)-go-whirl(turning,mine),n)
          let (a,b)=(across(mine,n),across(hand,n))
          let need= -(v+clamp((long-reach)*9,-5'f32,7'f32))/(1/mass+1/load.mass+b*b/his+a*a/own)
          let j=clamp(need,-6.0e5'f32*tick,6.0e5'f32*tick)
          go=go-n*(j/mass)
          turning-=across(mine,n)*j/own
          drift=drift+n*(j/load.mass)
          wheeling+=across(hand,n)*j/his
          hauled+=abs(j)
      # Neither goes through the other.
      for a in [-1.5'f32,0,1.5]:
        for b in [-0.33'f32,0,0.33]:
          let p=headed(yaw).point(vec3(0,0,a*lerp(0.5'f32,1'f32,way)))
          let q=headed(theirs).point(vec3(0,0,b*load.size[2]))
          let d=flat(there+q-here-p)
          let deep=1.12'f32+load.size[0]/2-length(d)
          if deep<=0:continue
          let n=unit(d)
          let v=dot(drift+whirl(wheeling,q)-go-whirl(turning,p),n)
          let need=min(deep*8,3'f32)-v
          if need<=0:continue
          let j=need/(1/mass+1/load.mass+pow(across(q,n),2)/his+pow(across(p,n),2)/own)
          go=go-n*(j/mass)
          turning-=across(p,n)*j/own
          drift=drift+n*(j/load.mass)
          wheeling+=across(q,n)*j/his
    if holding and t+tick>=hold:
      # It shoves off.
      let n=unit(flat(there+hand-here))
      let j=shove*load.mass
      go=go-n*(j/mass)
      drift=drift+n*shove
      wheeling+=across(hand,n)*j/his*0.5'f32
      result.letGo=start+t+tick
      result.load=load
      result.load.velocity=drift
      result.load.spin=wheeling
    here=here+go*tick
    yaw+=turning*tick
    swung+=turning*tick
    if holding:
      there=there+drift*tick
      theirs+=wheeling*tick
    still=(if not holding and way>0.999 and abs(turning)<0.3 and abs(off)<0.1 and down:still+tick else:0'f32)
    if still>0.02:
      frames[^1]=moveBy(here[0],0,here[2])*headed(yaw)*moveBy(-middles[^1][0],0,-middles[^1][2])
      rounds[^1]=1
      result.load.at=result.paths[min(result.paths.high,int((result.letGo-start)/tick/2))]
      result.paths.setLen min(result.paths.len,int((result.letGo-start)/tick/2)+1)
      result.roll=tracked(start,rounds,frames,slaps,flat(go),abs(swung)*180/PI.float32)
      return
  raise newException(ValueError,"It never comes to face that way. Give it longer, or better grip")

func along(s:Swing,t:float32,n:int):tuple[k:int,u:float32] =
  let q=clamp((t-s.roll.start)/(2*tick),0'f32,(n-1).float32)
  result.k=min(int(q),max(0,n-2))
  result.u=q-result.k.float32
func tow*(s:Swing,t:float32):Pose =
  ## Where the thing in its hand is.
  let (k,u)=s.along(t,s.paths.len)
  s.paths[k].settle(s.paths[k+1],u)
func pull*(s:Swing,t:float32):float32 =
  ## Newtons on the hand, for sparks and groans. Nothing once it has let go.
  if t<s.roll.start or t>=s.letGo:return 0
  let (k,u)=s.along(t,s.pulls.len)
  lerp(s.pulls[k],s.pulls[k+1],u)
