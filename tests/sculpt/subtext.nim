## New muscle controls and the casting path used by the senior principals.
import std/strutils
import sculpt/[subtext,cinema]
import ../../examples/outskirts/[players,principals,tovin]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block ranges:
  rejected expression().accent(1.1,(wideR,0.1'f32))
  rejected expression().accent(1,(outerR,NaN.float32))
  let spoken = expression(jaw=0.24,concern=0.9)
  let layered = spoken.accent(0.5,(innerR,0.56'f32),(innerL,-0.4'f32),(outerL,0.62'f32))
  doAssert layered[partLips]==spoken[partLips] and layered[innerR]==1
  doAssert abs(layered[innerL]-0.7)<1e-6 and layered[outerR]==0
  echo "PASS a signed unilateral accent preserves the underlying jaw action"

block movement:
  for role in [castList[edrinVale].role,castList[corinDace].role,castList[avenSolt].role,tovinRell.role]:
    let rest=role.perform(expression(),levels=0)
    for unit in Muscle:
      doAssert role.supports(unit),$unit
      var pose:Expression
      pose[unit]=0.47
      let posed=role.perform(pose,levels=0)
      doAssert rest.varying==posed.varying and rest.uv==posed.uv
      var peak=0'f32
      for i,p in posed.vertices:
        doAssert isFinite(p.rawVec3)
        peak=max(peak,length(p.rawVec3-rest.vertices[i].rawVec3))
      doAssert peak>1e-6,$unit
    let shut=expression(blink=1)
    let wide=shut.accent(1,(wideL,1'f32),(wideR,0.73'f32))
    doAssert role.perform(shut).vertices==role.perform(wide).vertices
    doAssert role.perform(expression(),levels=0).vertices==rest.vertices
  echo "PASS all 34 muscles move all four faces, stable bind coordinates and blink priority"

block archived:
  let mesh=static(staticRead("../../examples/outskirts/vale.mesh"))
  let data=static(staticRead("../../examples/outskirts/vale.acting"))
  let pos=data.find($wideL & " ")
  doAssert pos>0
  let old=readPerformer(mesh,data[0..<pos])
  doAssert old.supports(breatheR) and not old.supports(wideL)
  doAssert old.perform(expression()).vertices==vale.perform(expression()).vertices
  rejected old.perform(expression().accent(1,(wideL,0.5'f32)))
  rejected readPerformer(mesh,data[0..<data.find($outerR & " ")])
  echo "PASS legacy fourteen-channel binding, explicit refusal of unavailable or truncated controls"

block look:
  let a=worldPoint(-0.4,-0.13,1)
  let b=worldPoint(0.54,0.1,1.1)
  let shift=shiftFocus(a,b,0.1,lag=0.15)
  rejected shiftFocus(a,b,0,lag= -1)
  rejected shiftFocus(a,b,0,saccade=0)
  rejected shiftFocus(a,worldPoint(0,0,-1),0)
  let first=shift.directLook(vale,Tick(-900),expression())
  let endPose=shift.directLook(vale,Tick(44000),expression())
  let eyeOnly=shift.directLook(vale,Tick(9600),expression())
  doAssert eyeOnly.body.head==first.body.head and first.body.head!=endPose.body.head
  doAssert length(eyeOnly.mark.rawVec3-b.rawVec3)<1e-6
  doAssert shift.directLook(vale,Tick(9600),expression()).body==eyeOnly.body
  echo "PASS gaze leads the head and replays out of order"

  # A nearby prop below eye level should not force a bow.
  let down=worldPoint(0.48,-0.42,0.67)
  let low=shiftFocus(a,down,0.1)
  let lateTick=Tick(44000)
  let regular=low.directLook(vale,lateTick,expression())
  let quiet=low.directLook(vale,lateTick,expression(),pitchShare=0.2)
  let level=low.directLook(vale,lateTick,expression(),pitchShare=0)
  doAssert low.directLook(vale,lateTick,expression(),pitchShare=1)==regular
  doAssert regular.mark==quiet.mark and quiet.mark==level.mark
  func angles(p:ActingPose):EyeLine =
    let f=apply(p.body.head,Direction[Local](vec3(0,0,1)))
    lineTo(vec3(0,0,0),f.rawVec3)
  doAssert abs(angles(level).pitch)<1e-4
  doAssert abs(angles(quiet).pitch-0.2*angles(regular).pitch)<1e-4
  doAssert abs(angles(quiet).yaw-angles(regular).yaw)<1e-4
  doAssert abs(angles(regular).pitch)>15
  for value in [-0.01'f32,1.1,NaN]:
    rejected low.directLook(vale,lateTick,expression(),pitchShare=value)
  echo "PASS a low glance preserves eye aim and yaw while scaling head pitch"

  let behind=worldPoint(0.16,0.07,0.89)
  let tracking=shift.pursue(behind)
  let late=tracking.directLook(vale,Tick(44000),expression())
  let delayed=shiftFocus(a,behind,0.1,lag=0.15).directLook(vale,Tick(44000),expression())
  doAssert late.mark==endPose.mark and late.body.head==delayed.body.head
  doAssert late.body.head!=endPose.body.head
  doAssert tracking.directLook(vale,Tick(-900),expression())==first
  doAssert tracking.directLook(vale,Tick(44000),expression())==late
  doAssert shift.pursue(b).directLook(vale,Tick(44000),expression())==endPose
  rejected shift.pursue(worldPoint(0,0,0.09))
  rejected shift.pursue(worldPoint(0,NaN,1))
  echo "PASS moving eyes track the current sample while the head trails behind"

block surface:
  for player in Player:
    var art:Sculpture
    art.addCastHead(root(),player,expression(),worldPoint(0,-0.1,1))
    var eyes,skin,hair:int
    for p in art.pieces:
      var response=SurfaceResponse(dye:p.finish.base)
      var point=ShadingPoint(local:localPoint(0,0,0.01431),view:worldDirection(0,0,1),
        normal:Normal[World](vec3(0,0,1)),worldToLocal:identity[World,Local]())
      case p.id.string
      of "/eye0","/eye1":
        p.finish.shader(point,response)
        doAssert response.specularFromIor and response.coat<0.08 and response.emission==vec3(0,0,0)
        inc eyes
      of "/face":
        for k in countup(0,p.mesh.vertices.high,11):
          point.varying=p.mesh.varying[k]
          point.local=p.mesh.vertices[k]
          point.u=p.mesh.uv[k][0]
          point.v=p.mesh.uv[k][1]
          response=SurfaceResponse(dye:p.finish.base)
          p.finish.shader(point,response)
          doAssert isFinite(response.dye) and response.roughness in 0.28'f32..0.93'f32
          for v in response.dye:doAssert v>=0
        inc skin
      of "/hair":
        p.finish.shader(point,response)
        doAssert response.emission==vec3(0,0,0)
        inc hair
      else:discard
    doAssert eyes==2 and skin==1 and hair==1
  echo "PASS all player defaults use soft eye reflections, finite dry skin and non-emitting hair"

block continuity:
  # The wide meshes and the close-up cages must agree before expressions.
  proc compareBase(role:Performer,mesh:string) =
    let rows=mesh.splitLines()
    doAssert parseInt(rows[0])==role.restCount
    for i in 0..<role.restCount:
      let coords=rows[i+1].splitWhitespace()
      for axis in 0..2:
        doAssert abs(role.restPoint(i)[axis]-parseFloat(coords[axis]).float32)<1e-7
  compareBase(vale,static(staticRead("../../examples/outskirts/vale.mesh")))
  compareBase(corin,static(staticRead("../../examples/outskirts/corin.mesh")))
  echo "PASS wide and close-up positions match for every Vale and Corin control point"

block independentBrows:
  proc browRoots(e:Expression):array[2,seq[float32]] =
    var art:Sculpture
    art.addCastHead(root(),edrinVale,e,worldPoint(0,0,1),fineHair=false)
    for piece in art.pieces:
      if piece.id.string=="/brows":
        for k in countup(0,piece.mesh.curveVertices.high,4):
          let point=piece.mesh.curveVertices[k]
          result[ord(point[0]>0)].add point[1]
  let neutral=browRoots(expression())
  for side,channel in [innerR,innerL]:
    let lifted=browRoots(expression().accent(0.8,(channel,1'f32)))
    for i in 0..1:
      doAssert neutral[i].len>100 and neutral[i].len==lifted[i].len
      var change=0'f32
      for k,y in neutral[i]: change=max(change,abs(lifted[i][k]-y))
      if side==i:doAssert change>0.002
      else:doAssert change<0.0001
  echo "PASS unilateral brow lifts leave the opposite brow in place"
