## Loose armour. Blows and footfalls run through a machine and every small plate
## shakes on its mounts for a few frames after, each at its own pitch. ILM's giant
## robot animators keep such a layer, called jank, on top of the performance.
## The shaking comes from what the simulated bodies really did, so a plate stays
## quiet until something hits it, and the biggest blow shakes it most.
import std/[math,tables]
import ./compose
import ./[brawl,ragdoll]
from ../mesh/rig import quatToAffine,quatFromAxisAngle
import ../../cg/modeling_inertial_response_nim/src/inertial_response_lib

const pitches=[4.5'f32,6.5,9,12]    ## Hertz. Large panels take the low ones.
type
  Shake=array[6,float32]           ## Metres of lag, then radians.
  Jank* = object
    ## Every body's answer at every pitch, sampled 120 times a second.
    take:RagdollTake
    build:Build
    rows:array[Limb,array[4,seq[Shake]]]
    height:float32

func shiftTo(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func onWorld(p:Pose):Affine[World,World] =
  let c=p.cols
  fromColumns[World,World](c[0],c[1],c[2],c[3])
func twist(a,b:Pose):Vec3 =
  ## Small world rotation from a to b, radians.
  for k in 0..2:
    var e=vec3(0,0,0)
    e[k]=1
    result=result+cross(a.aim(e),b.aim(e))*0.5'f32

proc jank*(r:RagdollTake,b:Build,damping=0.11'f32):Jank =
  ## Read one machine's take. Damping is the share of critical: 0.05 rings like a
  ## bell, 0.3 barely moves.
  if not (damping in 0.02'f32..1'f32):raise newException(ValueError,"Jank damping runs 0.02 to 1")
  result.take=r
  result.build=b
  result.height=b.height
  const rate=120
  const fine=8
  let n=int(r.seconds*rate)
  for l in Limb:
    var where:seq[Pose]
    for i in 0..n:where.add r.bodyAt(b.id(l),i.float32/rate)
    for k,hz in pitches:
      let w=2*PI.float32*hz
      let spring=inertialSpring(1,w*w,2*damping*w)
      var x,v:Shake
      result.rows[l][k]= @[x]
      for i in 1..<n:
        let (p0,p1,p2)=(where[i-1].translationPart,where[i].translationPart,where[i+1].translationPart)
        let (t0,t1)=(twist(where[i-1],where[i]),twist(where[i],where[i+1]))
        for s in 1..fine:
          for c in 0..5:
            let (before,middle,after)=if c<3:(p0[c]-p1[c],0'f32,p2[c]-p1[c]) else:(-t0[c-3],0'f32,t1[c-3])
            v[c]=spring.relativeSpeed(x[c],v[c],before,middle,after,1/rate,1/(rate*fine))
            x[c]+=v[c]/(rate*fine)
        result.rows[l][k].add x
      result.rows[l][k].add x

func lagAt*(j:Jank,l:Limb,pitch:int,t:float32,arm=vec3(0,0,0)):Vec3 =
  ## How far a plate on body l trails its mount, metres, `arm` from the body's middle.
  let rows=j.rows[l][pitch]
  let s=clamp(t*120,0'f32,rows.high.float32)
  let k=min(int(s),max(0,rows.high-1))
  let u=s-k.float32
  var x:Shake
  for c in 0..5:x[c]=rows[k][c]+(rows[min(k+1,rows.high)][c]-rows[k][c])*u
  vec3(x[0],x[1],x[2])+cross(vec3(x[3],x[4],x[5]),arm)

func hashed(s:string):uint32 =
  result=2166136261'u32
  for c in s:result=(result xor uint32(ord(c)))*16777619'u32
  result=result xor (result shr 13)
  result*=0x5bd1e995'u32
  result=result xor (result shr 15)

proc extent(m:Mesh):tuple[middle:Vec3,size:float32] =
  var lo=vec3(1e9,1e9,1e9)
  var hi=lo*(-1'f32)
  for v in m.vertices:
    let p=v.rawVec3
    for k in 0..2:
      lo[k]=min(lo[k],p[k])
      hi[k]=max(hi[k],p[k])
  ((lo+hi)*0.5,length(hi-lo))

type Plates* = object
  ## Sizes of a machine's pieces before any pose, measured again only when a piece gets a
  ## new shape. Nothing here may depend on which moment was asked for first: a frame has to
  ## come out the same alone as in the middle of a film.
  seen:Table[string,tuple[like:tuple[n:int,a,b,c:Vec3],middle:Vec3,size:float32]]

proc rattle*(a:var Sculpture,first:int,j:Jank,plates:var Plates,t:float32,loose=1'f32,travel=0.011'f32) =
  ## Shake the machine dressed into `a.pieces[first..^1]` at t seconds of its take.
  ## `travel` is how far a mount lets go, as a share of height. A plate moves up to
  ## that and no further however hard the blow. Pieces longer than a fifth of the
  ## machine are its frame and stay put.
  if loose<=0:return
  let most=travel*j.height*loose
  for i in first..<a.pieces.len:
    let id=a.pieces[i].id.string
    if id notin j.build.wears or a.pieces[i].mesh.vertices.len==0:continue
    let to=a.pieces[i].toWorld
    let n=a.pieces[i].mesh.vertices.len
    template corner(k:int):Vec3=a.pieces[i].mesh.vertices[k].rawVec3
    let like=(n,corner(0),corner(n div 2),corner(n-1))
    if id notin plates.seen or plates.seen[id].like!=like:
      let e=a.pieces[i].mesh.extent
      plates.seen[id]=(like,e.middle,e.size)
    let c=to.cols
    let scale=pow(abs(dot(vec3(c[0][0],c[0][1],c[0][2]),cross(vec3(c[1][0],c[1][1],c[1][2]),vec3(c[2][0],c[2][1],c[2][2])))),1/3'f32)
    let middle=plates.seen[id].middle
    # Rounded past what turning it does to the last digits, so a plate never changes size.
    let size=plates.seen[id].size*(round(scale*4096)/4096)
    if size>j.height*0.2 or size<j.height*0.006:continue
    let seed=id.hashed
    let l=j.build.wears[id]
    let rank=size/(j.height*0.2'f32)
    let pitch=clamp(int((1-rank)*3)+int(seed and 1),0,pitches.high)
    let at=to.apply(localPoint(middle[0],middle[1],middle[2])).rawVec3
    # Its own mounts: some bolts are tight, some are not.
    let give=0.35'f32+0.65'f32*((seed shr 4) and 255).float32/255
    let lag=j.lagAt(l,pitch,t,at-j.take.bodyAt(j.build.id(l),t).translationPart)
    let far=length(lag)
    if far<most*0.004:continue
    let move=lag*(give*most/(most+far))
    # Bolted along one edge, it flaps as much as it slides.
    let edge=unit(vec3(((seed shr 12) and 63).float32-31.5,((seed shr 18) and 63).float32-31.5,((seed shr 24) and 63).float32-31.5))
    let axis=cross(edge,unit(move))
    let tilt=if length(axis)<1e-3:moveBy(0,0,0)
             else:quatToAffine[Local,Local](quatFromAxisAngle(unit(axis),min(0.16'f32,1.3'f32*length(move)/size).float64).value)
    let shaken=shiftTo(at+move*0.6'f32)*tilt*shiftTo(at*(-1'f32))
    a.pieces[i].toWorld=compose(shaken.onWorld,to)

# ---------------------------------------------------------------------------
# Generic Pose-Driven 6-DOF Panel/Rig Rattle (no brawl/RagdollTake required)
# ---------------------------------------------------------------------------

type
  GenericRattleTrack* = object
    ## Pre-integrated 6-DOF inertial spring rattle track driven by any `poseAt(tSec): Pose`.
    tStart*, tEnd*: float32
    hz*: int
    maxOffsetM*, maxTiltRad*: float32
    poseAt*: proc(tSec: float32): Pose {.closure.}
    shakes*: seq[Shake] ## [dx, dy, dz (m), rx, ry, rz (rad)] at `hz` samples/s

func softClampVec(v: Vec3, limit: float32): Vec3 {.inline.} =
  if limit <= 0'f32: return vec3(0'f32, 0'f32, 0'f32)
  let mag = length(v)
  if mag <= 1e-7'f32: return vec3(0'f32, 0'f32, 0'f32)
  v * (limit * tanh(mag / limit) / mag)

proc genericRattle*(
    poseAt: proc(tSec: float32): Pose,
    tStart, tEnd: float32,
    freqHz = 11.0'f32,
    damping = 0.32'f32,
    maxOffsetM = 0.025'f32,
    maxTiltRad = 0.14'f32,
    hz = 120
): GenericRattleTrack =
  ## Integrate ILM-style 6-DOF inertial panel rattle directly from ANY world/parent `poseAt(tSec)`
  ## (vehicles, aircraft doors, elevator cabs, rigid mechanisms) without importing `brawl`.
  if poseAt == nil:
    raise newException(ValueError, "genericRattle requires a non-nil poseAt callback")
  if not (isFinite(tStart) and isFinite(tEnd) and tEnd > tStart):
    raise newException(ValueError, "genericRattle requires finite tEnd > tStart")
  if not (isFinite(freqHz) and freqHz > 0'f32 and isFinite(damping) and damping in 0.02'f32..2.0'f32):
    raise newException(ValueError, "genericRattle requires freqHz > 0 and damping in 0.02..2.0")
  if not (isFinite(maxOffsetM) and maxOffsetM >= 0'f32 and isFinite(maxTiltRad) and maxTiltRad >= 0'f32):
    raise newException(ValueError, "genericRattle requires finite nonnegative maxOffsetM and maxTiltRad")
  if hz < 10 or hz > 2400:
    raise newException(ValueError, "genericRattle requires hz in 10..2400")

  const fine = 8
  let dur = tEnd - tStart
  let n = max(2, int(ceil(dur * float32(hz))))
  let dt = 1.0'f32 / float32(hz)
  let subDt = dt / float32(fine)
  var where = newSeq[Pose](n + 1)
  for i in 0 .. n:
    let t = min(tEnd, tStart + float32(i) * dt)
    where[i] = poseAt(t)

  let w = 2.0'f32 * PI.float32 * freqHz
  let spring = inertialSpring(1.0'f32, w * w, 2.0'f32 * damping * w)
  var x, v: Shake
  result = GenericRattleTrack(
    tStart: tStart,
    tEnd: tEnd,
    hz: hz,
    maxOffsetM: maxOffsetM,
    maxTiltRad: maxTiltRad,
    poseAt: poseAt,
    shakes: newSeqOfCap[Shake](n + 1),
  )
  result.shakes.add x
  for i in 1 ..< n:
    let (p0, p1, p2) = (where[i - 1].translationPart, where[i].translationPart, where[i + 1].translationPart)
    let (t0, t1) = (twist(where[i - 1], where[i]), twist(where[i], where[i + 1]))
    for s in 1 .. fine:
      for c in 0 .. 5:
        let (before, middle, after) =
          if c < 3: (p0[c] - p1[c], 0'f32, p2[c] - p1[c])
          else: (-t0[c - 3], 0'f32, t1[c - 3])
        v[c] = spring.relativeSpeed(x[c], v[c], before, middle, after, dt, subDt)
        x[c] += v[c] * subDt
    result.shakes.add x
  result.shakes.add x

func sampleRattleOffset*(track: GenericRattleTrack, tSec: float32): tuple[offset: Vec3, tiltRad: Vec3] =
  ## Sample the soft-clamped translational lag (metres) and rotational rattle vector (radians) at `tSec`.
  if track.shakes.len == 0:
    return (vec3(0'f32, 0'f32, 0'f32), vec3(0'f32, 0'f32, 0'f32))
  let s = clamp((tSec - track.tStart) * float32(track.hz), 0'f32, float32(track.shakes.high))
  let k = min(int(s), max(0, track.shakes.high - 1))
  let u = s - float32(k)
  var raw: Shake
  let nextIdx = min(k + 1, track.shakes.high)
  for c in 0 .. 5:
    raw[c] = track.shakes[k][c] + (track.shakes[nextIdx][c] - track.shakes[k][c]) * u
  let offset = softClampVec(vec3(raw[0], raw[1], raw[2]), track.maxOffsetM)
  let tilt = softClampVec(vec3(raw[3], raw[4], raw[5]), track.maxTiltRad)
  (offset, tilt)

proc sampleRattle*(track: GenericRattleTrack, tSec: float32): Pose =
  ## Sample the full shaken `Pose` (exact `poseAt(tSec)` plus damped 6-DOF inertial overshoot/tilt).
  let tc = clamp(tSec, track.tStart, track.tEnd)
  let basePose =
    if track.poseAt != nil: track.poseAt(tc)
    else: moveBy(0'f32, 0'f32, 0'f32)
  let (move, rot) = track.sampleRattleOffset(tc)
  let p = basePose.translationPart
  let rotMag = length(rot)
  let tiltPose =
    if rotMag > 1e-6'f32:
      quatToAffine[Local, Local](quatFromAxisAngle(rot * (1.0'f32 / rotMag), rotMag.float64).value)
    else:
      moveBy(0'f32, 0'f32, 0'f32)
  shiftTo(p + move) * tiltPose * shiftTo(p * (-1.0'f32)) * basePose
