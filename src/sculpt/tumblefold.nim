## Change shape by moving. A body that is already falling, thrown or rolling goes on
## turning over the ground while it folds, and lands as the new shape. One frame turns,
## and every part folds inside it, so nothing slides through the air to its place.
##
## The roll is worked out, not animated. Give an outline that changes with how far round
## it has come: the body speeds up as it tucks, the road drags it over, it climbs its own
## corners, drops off them, slaps down and rocks to rest on its wheels.
import std/[math,algorithm]
import ./[compose,brawl,spread]
from ./vehicle_shell import matrixToQuat
from ../mesh/rig import Quat,quatFromAxisAngle,quatToAffine

type
  Outline* = proc(round:float32):seq[Vec3]
    ## Corners of the shape, in the frame that turns, once it has gone this share of the
    ## way round. Keep their order.
  Slap* = object
    ## A corner that came down.
    t*,speed*:float32   ## Speed is into the ground, metres a second.
    at*:Vec3
  Tumble* = object
    start*,stop*:float32 ## It stops when it has come to rest the right way up.
    slaps*:seq[Slap]
    velocity*:Vec3      ## How it leaves, along the ground.
    turned*:float32     ## Degrees it went round.
    push*:float32       ## Radians a second it had to add with its own arms.
    rounds:seq[float32] ## How far round it is, 0 to 1. Never goes back.
    frames:seq[Pose]

const tick=1'f32/240

func rotated(p:Pose):Pose =
  let q=p.translationPart
  moveBy(-q[0],-q[1],-q[2])*p
func turnOf(axis:Vec3,angle:float32):Pose =
  let q=quatFromAxisAngle(axis,angle.float64)
  quatToAffine[Local,Local](when compiles(q.value):q.value else:q)

func wayRound*(a,b:Pose,spin:Vec3):tuple[axis:Vec3,angle:float32] =
  ## The single turn from one attitude to another that carries on the way the body is
  ## already spinning, however much further that is. Radians, up to a full turn.
  let q=matrixToQuat(b.rotated*a.rotated.invert)
  var v=vec3(q.x.float32,q.y.float32,q.z.float32)
  let s=length(v)
  if s<1e-5:return (unit(if length(spin)>1e-5:spin else:vec3(1,0,0)),0'f32)
  result.axis=v*(1/s)
  result.angle=2*arctan2(s,q.w.float32)
  if result.angle<0:result.angle+=2*PI.float32
  if dot(result.axis,spin)<0:result=(result.axis* -1,2*PI.float32-result.angle)

proc tumble*(start:float32,at:Pose,velocity,spin:Vec3,lands:Pose,outline:Outline,
             grip=0.45'f32,shove=0.25'f32,longest=2.6'f32,hardest=12'f32,lift=1e6'f32):Tumble =
  ## Take over a moving body at `start`: its frame, its speed and its spin in radians a
  ## second. It ends on level ground at zero, the way up and heading `lands` has, wherever
  ## it has rolled to. If the spin it came with is not enough it pushes off with its limbs
  ## in the first `shove` seconds, no harder than it must. `lift` is the most it may leave
  ## the road with, metres a second, when it vaults over a corner. Something heavy crushes
  ## what it stands on and stays down: 1 to 2. Without it a fast roll bounds like a ball.
  let (axis,angle)=at.wayRound(lands,spin)
  let first=at.rotated
  let own=first.invert.aim(axis)
  type Moment=tuple[middle:Vec3,reach:float32]
  func about(cloud:seq[Vec3]):Moment =
    ## Middle of the shape, and the mean square distance of it from the axle.
    for q in cloud:result.middle=result.middle+q*(1/cloud.len.float32)
    for q in cloud:
      let d=q-result.middle
      let along=dot(d,own)
      result.reach+=(dot(d,d)-along*along)/cloud.len.float32
  const steps=20
  var shapes:seq[tuple[cloud:seq[Vec3],mass:Moment]]
  for i in 0..steps:
    let cloud=outline(i.float32/steps.float32)
    if cloud.len==0 or i>0 and cloud.len!=shapes[0].cloud.len:raise newException(ValueError,"An outline must keep its points")
    shapes.add (cloud,cloud.about)
  proc roll(kick:float32):tuple[m:Tumble,done:bool] =
    ## One try. Sequential impulses on a rigid body with one axle, at 240 a second.
    var m=Tumble(start:start,push:kick,turned:angle*180/PI.float32)
    var middle=at.point(shapes[0].mass.middle)
    var go=velocity
    var spun=dot(spin,axis)*shapes[0].mass.reach # Angular momentum for each kilogram.
    var (theta,far,aloft,still)=(0'f32,0'f32,0'f32,0'f32)
    for i in 0..int(longest/tick):
      let t=start+i.float32*tick
      far=max(far,clamp(theta/angle,0'f32,1'f32))
      let place=far*steps
      let k=min(int(place),steps-1)
      let w=place-k.float32
      let mass:Moment=(shapes[k].mass.middle*(1-w)+shapes[k+1].mass.middle*w,lerp(shapes[k].mass.reach,shapes[k+1].mass.reach,w))
      let turn=turnOf(axis,theta)*first
      m.rounds.add far
      m.frames.add moveBy(middle[0],middle[1],middle[2])*turn*moveBy(-mass.middle[0],-mass.middle[1],-mass.middle[2])
      if t<start+shove:spun+=kick*mass.reach*tick/shove
      go[1]-=gravity*tick
      var down:seq[tuple[r:Vec3,deep:float32]]
      for n in 0..shapes[k].cloud.high:
        let r=turn.point(shapes[k].cloud[n]*(1-w)+shapes[k+1].cloud[n]*w-mass.middle)
        if middle[1]+r[1]<0.01:down.add (r,-(middle[1]+r[1]))
      var hit:Slap
      for pass in 0..5:
        for c in down:
          let lever=cross(axis,c.r)
          let v=go+lever*(spun/mass.reach)
          # Come up out of the ground, do not jump out of it.
          let need=min(c.deep*6,1.5'f32)-v[1]
          if need<=0:continue
          let up=need/(1+lever[1]*lever[1]/mass.reach)
          if pass==0 and -v[1]>hit.speed:hit=Slap(t:t,speed: -v[1],at:vec3(middle[0]+c.r[0],0,middle[2]+c.r[2]))
          go[1]+=up
          spun+=up*lever[1]
          var slip=vec3(v[0],0,v[2])
          let fast=length(slip)
          if fast>1e-3:
            slip=slip*(1/fast)
            let along=dot(lever,slip)
            let drag=min(grip*up,fast/(1+along*along/mass.reach))
            go=go-slip*drag
            spun-=drag*along
      if down.len>0:go[1]=min(go[1],lift)
      if down.len==0:aloft+=tick
      else:
        if hit.speed>1.2 and aloft>0.02:m.slaps.add hit
        aloft=0
      middle=middle+go*tick
      theta+=spun/mass.reach*tick
      if theta>angle+0.6 or theta< -0.8:return (m,false)
      still=(if abs(theta-angle)<0.06 and abs(spun/mass.reach)<0.25 and abs(go[1])<0.3:still+tick else:0'f32)
      if still>0.05:
        m.stop=t
        m.velocity=vec3(go[0],0,go[2])
        # The last degree or two is suspension.
        let level=lands.rotated
        let base=mass.middle
        let (last,low)=(m.frames[^1],moveBy(middle[0],0,middle[2])*level*moveBy(-base[0],0,-base[2]))
        let n=min(m.frames.high,int(0.18'f32/tick))
        for j in 0..n:
          let u=smoothstep(0,1,j.float32/n.float32)
          let f=m.frames.high-n+j
          m.frames[f]=m.frames[f]*moveBy(0,0,0).settle(last.invert*low,u)
          m.rounds[f]=lerp(m.rounds[f],1'f32,u)
        return (m,true)
    (m,false)
  var kick=0'f32
  var best=0'f32
  while kick<=hardest:
    let (m,done)=roll(kick)
    if done:return m
    best=max(best,m.rounds[^1])
    kick+=0.1'f32
  raise newException(ValueError,"It only rolls " & $int(best*100) & "% of the way. Give it more speed, or an outline that tucks tighter")

func tracked*(start:float32,rounds:seq[float32],frames:seq[Pose],slaps:seq[Slap],velocity:Vec3,turned:float32):Tumble =
  ## A change worked out some other way, 240 frames a second, to read back like any other.
  if frames.len<2 or frames.len!=rounds.len:raise newException(ValueError,"A frame for every share, and two at least")
  Tumble(start:start,stop:start+(frames.len-1).float32*tick,rounds:rounds,frames:frames,slaps:slaps,velocity:velocity,turned:turned)

proc grounded*(m:var Tumble,low:proc(t:float32):float32,every=1'f32/60,since=0'f32) =
  ## Puts the lowest point of what is drawn on the road, from `since` seconds in. `low` says
  ## how high that is. An outline is never quite the shape, and this takes out what is left:
  ## up at once where it is in the road, and down gently where it hangs over it. `low` is asked
  ## in copies of the program, side by side, so it may only read.
  let count=int((m.stop-m.start)/every)+1
  let (start,stop)=(m.start,m.stop)
  var off=spread(count+1,proc(i:int):float32= -low(min(stop,start+i.float32*every)))
  func near(v:seq[float32],i,wide:int,most:bool):float32 =
    var n=0
    result=if most: -1e9'f32 else:0'f32
    for k in max(0,i-wide)..min(v.high,i+wide):
      if most:result=max(result,v[k])
      else:
        result+=v[k]
        inc n
    if not most:result/=n.float32
  var high,smooth=newSeq[float32](count+1)
  for i in 0..count:high[i]=off.near(i,3,true)
  for i in 0..count:smooth[i]=max(off[i],high.near(i,3,false))
  for i,f in m.frames.mpairs:
    let s=min(i.float32*tick/every,count.float32-0.001'f32)
    let k=int(s)
    f=moveBy(0,lerp(smooth[k],smooth[k+1],s-k.float32)*smoothstep(-0.001,since,i.float32*tick),0)*f

type Ride* = object
  ## How far a whole body goes up, or down, to rest on whatever of it is lowest.
  start*,stop*:float32
  every:float32
  up*:seq[float32]
proc rides*(low:proc(t:float32):float32,start,stop:float32,down=false,ease=0.08'f32,every=1'f32/48):Ride =
  ## A machine that changes shape standing still can swing a panel lower than its feet. Lift
  ## that panel alone and it comes off its leg. This lifts all of it, from the lowest point of
  ## what is drawn. `down` also lowers it where it hangs over the road. Nothing moves outside
  ## the window, and what is in the road at its ends stays there: open it a little early.
  ## `low` is asked in copies of the program, so it may only read.
  if stop<=start or every<=0:raise newException(ValueError,"A ride needs time")
  let count=max(2,int(ceil((stop-start)/every)))
  result=Ride(start:start,stop:stop,every:(stop-start)/count.float32,up:newSeq[float32](count+1))
  var high=newSeq[float32](count+1)
  let every=result.every
  let off=spread(count+1,proc(i:int):float32 =
    let y=low(start+i.float32*every)
    if down: -y else:max(0'f32,-y))
  for i in 0..count:
    high[i]=off[i]
    for k in max(0,i-1)..min(count,i+1):high[i]=max(high[i],off[k])
  for i in 0..count:
    var (sum,n)=(0'f32,0)
    for k in max(0,i-1)..min(count,i+1):
      sum+=high[k]
      inc n
    let s=i.float32*result.every
    # Down only by degrees, and never by a jump at the ends.
    let share=smoothstep(0,ease,s)*(if down:1'f32 else:smoothstep(0,ease,stop-start-s))
    result.up[i]=(if i==count and down:off[i] else:sum/n.float32)*share
func at*(r:Ride,t:float32):float32 =
  ## Metres up at a second. None outside its window.
  if r.up.len==0 or t<=r.start or t>=r.stop:return 0
  let s=(t-r.start)/r.every
  let k=min(int(s),r.up.high-1)
  lerp(r.up[k],r.up[k+1],s-k.float32)

func roundAt*(m:Tumble,t:float32):float32 =
  ## The share of the turn behind it. Drive the folding with this.
  if t<=m.start:return 0
  if t>=m.stop:return 1
  let s=(t-m.start)/tick
  let k=min(int(s),m.rounds.high-1)
  lerp(m.rounds[k],m.rounds[k+1],min(1'f32,s-k.float32))

func hangs*(m:Tumble,slow=0.25'f32):float32 =
  ## The longest it balances: seconds in a row turning slower than `slow` of the whole way
  ## a second, before it is nearly over. Pick a landing, or a throw, that keeps this short.
  let k=int(0.1'f32/tick)
  var run=0'f32
  for i in k..m.rounds.high:
    if m.rounds[i]>0.93:break
    run=(if m.rounds[i]-m.rounds[i-k]<slow*0.1'f32:run+tick else:0'f32)
    result=max(result,run)

func at*(m:Tumble,t:float32):Pose =
  ## The frame that turns. Put the old shape and the new one in it.
  let s=clamp((t-m.start)/tick,0'f32,m.frames.high.float32)
  let k=min(int(s),m.frames.high-1)
  m.frames[k].settle(m.frames[k+1],s-k.float32)

func silhouette*(a:Sculpture,give=0.012'f32,around=9):seq[Vec3] =
  ## What a drawn shape would roll on: its outermost point each way, always in the same
  ## order, so two stages of a change can be blended. Give is the share of it that may
  ## stick out further, for aerials and door edges that would not hold it up.
  var cloud:seq[tuple[at:Vec3,size:float32]]
  var whole=0'f32
  for p in a.pieces:
    if p.mesh.vertices.len==0:continue
    var (lo,hi)=(p.mesh.vertices[0].rawVec3,p.mesh.vertices[0].rawVec3)
    for v in p.mesh.vertices:
      let q=v.rawVec3
      for k in 0..2:
        lo[k]=min(lo[k],q[k])
        hi[k]=max(hi[k],q[k])
    let at=p.toWorld
    let size=length(at.apply(localPoint(hi[0],hi[1],hi[2])).rawVec3-at.apply(localPoint(lo[0],lo[1],lo[2])).rawVec3)
    for i in 0..7:
      cloud.add (at.apply(localPoint((if (i and 1)>0:hi[0] else:lo[0]),(if (i and 2)>0:hi[1] else:lo[1]),(if (i and 4)>0:hi[2] else:lo[2]))).rawVec3,size)
      whole+=size
  if cloud.len<8:raise newException(ValueError,"Nothing to roll")
  var out0=newSeq[float32](cloud.len)
  var reach:seq[tuple[d:float32,i:int]]
  for ring in 0..around div 2:
    let high= -1+2*(ring.float32+0.5)/(around div 2+1).float32
    for k in 0..<around:
      let a=(k.float32+0.5'f32*(ring mod 2).float32)*Turn/around.float32
      let flat=sqrt(1-high*high)
      let way=vec3(flat*cos(a),high,flat*sin(a))
      # Only the few outermost points matter, so weigh the cloud in thin layers first and
      # sort no deeper than the layer that settles it.
      var (near,far)=(1e30'f32,-1e30'f32)
      for i,q in cloud:
        out0[i]=dot(q.at,way)
        near=min(near,out0[i])
        far=max(far,out0[i])
      var layers:array[256,float32]
      let thin=255/max(far-near,1e-9'f32)
      for i,q in cloud:layers[int((far-out0[i])*thin)]+=q.size
      var (deep,held)=(0,0'f32)
      while deep<255 and held<whole*give*1.01'f32:
        held+=layers[deep]
        inc deep
      var found=false
      for depth in [deep,255]:
        reach.setLen 0
        for i in 0..cloud.high:
          if int((far-out0[i])*thin)<=depth:reach.add (out0[i],i)
        reach.sort(SortOrder.Descending)
        var past=0'f32
        for r in reach:
          past+=cloud[r.i].size
          if past>=whole*give:
            result.add cloud[r.i].at
            found=true
            break
        if found:break

func spinBetween*(a,b:Pose,seconds:float32):Vec3 =
  ## Radians a second between two attitudes a moment apart.
  let way=a.wayRound(b,vec3(0,0,0))
  let turn=if way.angle>PI.float32:way.angle-2*PI.float32 else:way.angle
  way.axis*(turn/seconds)
