import std/[unittest,math]
import terrain_contact

var points:seq[SupportVertex]
var masses:seq[MassPoint]
for i in 0..10:
  for j in 0..2:
    for k in 0..3:
      let p=[(i.float64-5)/10,(j.float64-1)/3,(k.float64-1.5)/1.5]
      points.add SupportVertex(offset:p,owner:points.len)
      masses.add MassPoint(kg:1,at:p)
let body=rigidCloud(centroidal(masses,masses,1),points)

suite "Passive mesh contacts":
  test "bank and level support match exhaustive vertices across the crease":
    let ground=bankFloor(0.42,1.3)
    for i in 0..90:
      let state=body.seated(ground,i.float64*PI/45,0.1+0.027*i.float64,0.0)
      let hit=body.lowest(state,ground)
      check abs(hit.gap)<1e-10
      for p in points:
        let q=state.axes.rotateBy(p.offset)
        let gap=state.centre[1]+q[1]-ground.elevation(state.centre[0]+q[0])
        check gap>= -1e-10
        if p.owner==hit.owner:check abs(gap)<1e-10
  test "free flight does not turn an inverted body upright":
    let ground=bankFloor(0)
    var s=body.seated(ground,PI,0,0)
    s.centre[1]+=2
    for i in 0..<100:
      let hit=body.stepContact(s,ground,0.001,0.7)
      check hit.normalImpulse==0
    check abs(s.velocity[1]+0.981)<1e-10
    check s.axes[1][1]< -0.99999
  test "gravity drop dissipates energy and returns to rest":
    let ground=bankFloor(0)
    var s=body.seated(ground,0,0,0)
    s.centre[1]+=1
    let initial=body.energy(s)
    var peak=0.0
    for i in 0..<2000:
      peak=max(peak,body.stepContact(s,ground,0.001,0.72).normalImpulse)
      check body.lowest(s,ground).gap>= -1e-9
    check peak>0 and body.energy(s)<initial
    check s.velocity.magnitude<0.01
    check abs(s.centre[1]-1/3)<0.001
  test "invalid data and singular inertia fail closed":
    expect ValueError:discard bankFloor(-0.5)
    expect ValueError:discard rigidCloud(Momentum(kg:10),points)
    expect ValueError:discard rigidCloud(centroidal(masses,masses,1),@[])
    var s=body.seated(bankFloor(0),0,0,0)
    expect ValueError:discard body.stepContact(s,bankFloor(0),0,0.5)
    expect ValueError:discard body.stepContact(s,bankFloor(0),0.001,-1)

suite "Reaction motor":
  test "opposite angular impulses in flight, no propulsion and a hard torque cap":
    let floor=bankFloor(0)
    let h=hingeDrive([0.0,0,0],[2.0,0,0],60,3)
    var pair=body.seatedPair(body,h,floor,0,0,0)
    pair.body.centre[1]+=4
    pair.arm.centre[1]+=4
    var peak=0.0
    for i in 0..<200:
      let r=body.stepHinge(body,pair,h,1,floor,0.001,0.5)
      check r.body.normalImpulse+r.arm.normalImpulse==0
      peak=max(peak,abs(r.motorImpulse))
    check pair.angle>0
    check abs(peak-0.06)<1e-10
    check abs(pair.body.velocity[1]+1.962)<1e-10
    for k in 0..2:
      check abs(pair.body.angular[k]+pair.arm.angular[k])<1e-8
      check abs(pair.body.centre[k]-pair.arm.centre[k])<1e-8
  test "arbitrary axis, offset anchor and both floor contacts":
    let floor=bankFloor(0.2)
    let h=hingeDrive([0.5,0,0.75],[0.4,0.7,-1.0],220,5.5)
    var pair=body.seatedPair(body,h,floor,1.2,0.2,0)
    for i in 0..<350:
      discard body.stepHinge(body,pair,h,1,floor,0.001,0.6)
      let a=pair.body.axes.rotateBy(h.pivot)
      let b=pair.arm.axes.rotateBy(h.pivot)
      for k in 0..2:
        check abs(pair.arm.centre[k]+b[k]-pair.body.centre[k]-a[k])<1e-9
      check body.lowest(pair.arm,floor).gap>= -1e-9
      check body.lowest(pair.body,floor).gap>= -1e-9
  test "reject a missing axis or negative motor budget":
    expect ValueError:discard hingeDrive(default(Spatial),default(Spatial),40,1)
    expect ValueError:discard hingeDrive(default(Spatial),[1.0,0,0],-1,1)

suite "Shape change before a plant":
  test "internal spin turns the carrier without creating momentum":
    var s=body.seated(bankFloor(0),0,0,0)
    s.centre[1]+=5
    var m=centroidal(masses,masses,1)
    m.angular[2]=m.inertia[2][2]
    for i in 1..100:
      let hit=s.stepStroke(m,[],1,0.001,0.001,0.6,0.0)
      check hit.normalImpulse==0
      check s.angular.magnitude==0
    check abs(s.axes[0][1]+sin(0.1))<1e-9
    check abs(s.velocity[1]+0.981)<1e-9
  test "a moving contact drives the chassis, even from rest":
    var s=BodyState(axes:rollBasis(0),centre:[0.0,1,0])
    let m=centroidal(masses,masses,1)
    let p=StrokeVertex(first:[0.0,-0.999,0],last:[0.0,-1,0],owner:21)
    let hit=s.stepStroke(m,[p],1,0.001,0.001,0.6,0.0)
    check hit.hit.owner==21
    check abs(s.velocity[1]-1.0)<1e-8
    check hit.normalImpulse>m.kg
  test "releasing a pin preserves the spin and orbital velocity":
    var all:seq[MassPoint]
    var pair:array[2,RigidCloud]
    for i in 0..1:
      var child=masses
      for p in child.mitems:p.at[0]+=2*i.float64-1
      all.add child
      pair[i]=rigidCloud(centroidal(child,child,1),points)
    let m=centroidal(all,all,1)
    let state=BodyState(axes:rollBasis(0),velocity:[0.0,1,0],angular:m.inertia[2])
    let s=pair[0].unlockPair(pair[1],m,state)
    check abs(pair[0].spinRate(s.body)[2]-1)<1e-9
    check abs(pair[1].spinRate(s.arm)[2]-1)<1e-9
    check abs(s.body.velocity[1])<1e-9
    check abs(s.arm.velocity[1]-2)<1e-9
    expect ValueError:discard pair[0].unlockPair(pair[0],m,state)
