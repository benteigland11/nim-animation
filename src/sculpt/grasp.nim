## A round grasp for the measured HM08 hand. Socket coordinates are in metres.
import ./handrig
import ../../cg/modeling_sphere_contact_nim/src/sphere_contact_lib
export handrig

func ballSocket*(radius=metres(0.036)):Pose =
  ## Translate the hand so the held sphere is at the local origin.
  ## +Y follows the fingers, +Z faces into the palm's grip.
  let r=radius.toFloat32
  if not (r>=0.034 and r<=0.038):
    raise newException(ValueError,"Expected a sphere radius of 34 to 38 mm")
  moveBy(0.006,-0.070,-(0.018+r))

func roundPose*(c:float32,size=0'f32):HumanHandPose =
  ## Joint targets before surface contact, also used by relaxed stage hands.
  var p=defaultHumanHandPose()
  let thumb=ease(0.04,1,c)
  let index=ease(0,0.93,c)
  let middle=ease(0,0.90,c)
  let ring=ease(0.05,0.96,c)
  let little=ease(0.12,1,c)
  p.thumbMeta=joint(9+thumb*(26-5*size),12-thumb*(9-2*size),7)
  p.thumbProx=joint(4+7*thumb)
  p.thumbDist=joint(5+thumb*16)
  p.indexProx=joint(2+index*13.5,-5-index*3.85,-5.5)
  p.indexMid=joint(18+index*(20.7-size*4))
  p.indexDist=joint(9+index*14)
  p.middleProx=joint(1+middle*15.4,1+2.6*middle,6.7)
  p.middleMid=joint(16+middle*(24.6-size*4))
  p.middleDist=joint(8+middle*20.4)
  p.ringProx=joint(3+ring*11.5,1+ring*6.66,4)
  p.ringMid=joint(21+ring*(17.4-size*4))
  p.ringDist=joint(10+ring*12)
  p.pinkyProx=joint(6+little*15.2,4+little*8,-9.4+4*max(0'f32,size))
  p.pinkyMid=joint(22+little*(12.6-size*4))
  p.pinkyDist=joint(12+little*5.6)
  p

proc ballGrip*(closure:float32,radius=metres(0.036),levels=2,offset=vec3(0,0,0)):HandModel =
  ## Approach with closure 0. Settle the socket over the object before
  ## closing. Offset locates the object relative to the socket during approach.
  ## Keep it attached to the object's pose through the lift.
  if not (closure>=0 and closure<=1):
    raise newException(ValueError,"Expected closure between 0 and 1")
  let socket=ballSocket(radius)
  let r=radius.toFloat32
  let p=roundPose(closure,(r-0.036)*500)
  result=castHand(p,levels)
  let centre=offset-socket.translationPart
  result.flesh=result.flesh.deform(proc(pt:Point[Local],u,v:float32):Point[Local] =
    let hit=sphereContact(pt.rawVec3,centre,r,maxCompression=0.005)
    if hit.gap < -0.005:
      raise newException(ValueError,"Blocked grip. Approach with the palm open before closing")
    Point[Local](hit.point))

type GripPhrase* = object
  ## Three rig poses, checked once rather than silently clamped per frame.
  rest,spread,closed:HumanHandPose

proc gripPhrase*(rest,spread,closed:HumanHandPose):GripPhrase =
  ## Declare as a const for NimVM validation against the generated bone limits.
  for pose in [rest,spread,closed]:discard solve(pose,clampLimits=false)
  GripPhrase(rest:rest,spread:spread,closed:closed)

func gripAt*(phrase:GripPhrase,ready,seat:float32):HumanHandPose =
  ## Unroll the rig's actual joint fields. Independent aperture and closure
  ## allow a hand to prepare while moving, then close at the prop.
  if ready notin 0'f32..1'f32 or seat notin 0'f32..1'f32:
    raise newException(ValueError,"Invalid hand phrase phase")
  result=phrase.rest
  template approach(target:HumanHandPose,weight:float32)=
    for _,a,b in fieldPairs(result,target):
      a.flex+=(b.flex-a.flex)*weight
      a.spread+=(b.spread-a.spread)*weight
      a.twist+=(b.twist-a.twist)*weight
  approach(phrase.spread,ready)
  approach(phrase.closed,seat)

type BarrelAngles* = array[17,float32]

func barrelPose*(q:BarrelAngles):HumanHandPose =
  ## HM08 ceramic wrap. Thumb base flex/spread/twist and two hinges,
  ## followed by three flexion angles per finger from index to little.
  ## Share the exact same joint mapping with the offline fitter.
  result=defaultHumanHandPose()
  result.thumbMeta=joint(q[0],q[1],q[2])
  result.thumbProx=joint(q[3])
  result.thumbDist=joint(q[4])
  template digit(base,mid,tip:untyped,first:static[int],spread,twist:float32) =
    result.base=joint(q[first],spread,twist)
    result.mid=joint(q[first+1])
    result.tip=joint(q[first+2])
  digit(indexProx,indexMid,indexDist,5,-7,-5)
  digit(middleProx,middleMid,middleDist,8,0,4)
  digit(ringProx,ringMid,ringDist,11,5,4)
  digit(pinkyProx,pinkyMid,pinkyDist,14,9,-6)
