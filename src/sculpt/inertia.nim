## Fitted skeletal mass quadrature. Lengths are in actor metres before stage
## placement. Symmetric pairs share a specification, never a runtime pose.
import std/[macros,math]
import ./skeletaldynamics
import ../../cg/modeling_centroidal_momentum_nim/src/centroidal_momentum_lib
export skeletaldynamics,centroidal_momentum_lib

type
  MassRegion* {.pure.} = enum pelvis,trunk,head,upperArm,forearm,hand,thigh,shin,foot
  SegmentMass* = object
    fraction,along,width,depth:float64
  MassPlan* = array[MassRegion,SegmentMass]
  BodyCloud* = array[15*6,MassPoint]

func segmentMass*(fraction,along,width,depth:float64):SegmentMass =
  ## Fraction per segment, proximal-to-distal centre, transverse full sizes.
  if not (fraction>0 and fraction<1 and along in 0.0..1.0 and
          width>0 and width<1 and depth>0 and depth<1):
    raise newException(ValueError,"Invalid segment mass or dimensions")
  SegmentMass(fraction:fraction,along:along,width:width,depth:depth)

func checkedMass*(plan:MassPlan):MassPlan =
  var total=0.0
  for part,s in plan:
    if s.fraction<=0:raise newException(ValueError,"Missing mass for " & $part)
    total+=s.fraction*(if part>=MassRegion.upperArm:2.0 else:1.0)
  if abs(total-1)>1e-9:raise newException(ValueError,"Segment fractions must total one")
  plan

macro massPlan*(body:untyped):untyped =
  ## Each row declares fraction, centre, width and depth in enum-independent order.
  var entries:array[MassRegion,NimNode]
  for row in body:
    if row.kind notin {nnkCall,nnkCommand} or row.len!=5:
      error("Expected region fraction, centre, width, depth",row)
    var known=false
    for part in MassRegion:
      if row[0].eqIdent($part):
        known=true
        if entries[part]!=nil:error("Repeated mass region " & $part,row)
        entries[part]=newCall(bindSym"segmentMass",row[1],row[2],row[3],row[4])
        entries[part].copyLineInfo(row)
    if not known:error("Unknown mass region",row)
  let values=newNimNode(nnkBracket)
  for part,node in entries:
    if node==nil:error("Missing mass region " & $part,body)
    values.add node
  result=quote do:
    block:
      const parts:MassPlan=`values`
      const spec=checkedMass(parts)
      spec
  when defined(showMassExpansion):echo result.repr

# Explicit design estimates, adjustable independently of wardrobe.
const actorMass* = massPlan:
  pelvis   0.140, 0.50, 0.30, 0.21
  trunk    0.320, 0.54, 0.31, 0.20
  head     0.080, 0.56, 0.16, 0.19
  upperArm 0.028, 0.44, 0.09, 0.09
  forearm  0.016, 0.43, 0.07, 0.07
  hand     0.006, 0.48, 0.08, 0.04
  thigh    0.115, 0.43, 0.14, 0.15
  shin     0.050, 0.43, 0.10, 0.10
  foot     0.015, 0.44, 0.09, 0.06

func massCloud*(w:WalkBeat,style:WalkStyle,build:TorsoBuild,kg:float64,
                plan=actorMass):BodyCloud =
  ## Six equal weights exactly reproduce a box's principal second moments:
  ## two weights per axis at ±dimension/2, giving variance dimension²/12.
  if not (kg>0 and kg<Inf):raise newException(ValueError,"Invalid body mass")
  discard plan.checkedMass
  var index=0
  template link(region:MassRegion,start,finish,across:Vec3) =
    block:
      let m=plan[region]
      let a=start
      let along=finish-a
      let normal=unit(cross(along,across))
      let lateral=unit(cross(normal,along))
      let c=a+along*m.along.float32
      for axis in [along,lateral*m.width.float32,normal*m.depth.float32]:
        for sign in [-0.5,0.5]:
          result[index].kg=m.fraction*kg/6
          for j in 0..2:result[index].at[j]=c[j].float64+sign*axis[j].float64
          inc index
  let p=w.gait.pelvis
  let s=w.stance
  let r=s.armJoints(build,style.grade,false)
  let l=s.armJoints(build,style.grade,true)
  let shoulder=w.lift+(r[0]+l[0])*0.5
  let wide=l[0]-r[0]
  let hip=w.gait.legs[1].hip-w.gait.legs[0].hip
  let up=vec3(0,1,0)
  let x=vec3(1,0,0)
  let waist=p+up*0.105
  link(MassRegion.pelvis,p-up*0.075,waist,hip)
  link(MassRegion.trunk,waist,shoulder,wide)
  link(MassRegion.head,shoulder,w.lift+up*0.1,wide)
  for i,joints in [r,l]:
    let a=w.lift+joints[0]
    let b=w.lift+joints[1]
    let c=w.lift+joints[2]
    link(MassRegion.upperArm,a,b,wide)
    link(MassRegion.forearm,b,c,wide)
    link(MassRegion.hand,c,c+unit(c-b)*0.165,wide)
    let leg=w.gait.legs[i]
    link(MassRegion.thigh,leg.hip,leg.knee,x)
    link(MassRegion.shin,leg.knee,leg.ankle,x)
    let shoe=leg.footMount(i==1)
    let heel=apply(shoe,localPoint(0,-ankleHeight+0.034,-heelReach)).rawVec3
    let toe=apply(shoe,localPoint(0,-ankleHeight+0.034,toeReach)).rawVec3
    link(MassRegion.foot,heel,toe,x)

func regionalMomentum*(a,b:BodyCloud,dt:float64):array[MassRegion,Spatial] =
  ## Add orbital and spin contributions in one common mass-centre frame.
  ## Use the same cloud ordering as massCloud. Sum paired limbs by region.
  let q=centroidal(a,b,dt)
  for i,p in b:
    let segment=i div 6
    let region=MassRegion(if segment<3:segment else:3+(segment-3) mod 6)
    var r,v:Spatial
    for j in 0..2:
      r[j]=p.at[j]-q.centre[j]
      v[j]=(p.at[j]-a[i].at[j])/dt-q.velocity[j]
    for j in 0..2:
      let k=(j+1) mod 3
      let l=(j+2) mod 3
      result[region][j]+=p.kg*(r[k]*v[l]-r[l]*v[k])
