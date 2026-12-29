## Calibre is a root property. Posing the face cannot reroll a follicle.
import std/strutils
import sculpt/[casting,cinema,groom]
import ../../examples/outskirts/binding

const grade=fibreGauge(35,110,0.2,0.25)
fibreType sampleHair,grade

static:
  doAssert compiles(block:
    fibreType valid, fibreGauge(40,80,0.5,0.2))
  doAssert not compiles(block:
    fibreType inverted, fibreGauge(110,35,0.5,0.2))
  doAssert not compiles(block:
    fibreType missing, default(FibreGauge))
  doAssert not compiles(block:
    fibreType thickTip, fibreGauge(50,90,1.4,0.1))

block gauge:
  let a=sampleHair(0,0.5,0.14)
  let b=sampleHair(1,0.5,0.36)
  doAssert abs(a.rRoot-17.5e-6)<1e-10 and abs(b.rRoot-55e-6)<1e-10
  doAssert abs(b.rTip-11e-6)<1e-10 and a==grade.strandAt(0,0.5,0.14)
  doAssert sampleHair(1,0,0).rRoot<sampleHair(1,1,0).rRoot
  var caught=false
  try:discard sampleHair(NaN,0,0)
  except ValueError:caught=true
  doAssert caught
  echo "PASS diameter to radius conversion, taper, static and runtime checks"

block attachments:
  var fibre=sampleHair(1,0.5,0.14)
  fibre.points= @[vec3(0,0,0),vec3(0,0.01,0),vec3(0,0.02,0)]
  let pinned=fibre
  fibre.freeSegments=1
  let mixed=buildCurveMesh([pinned,fibre])
  doAssert mixed.curveMotion == @[4..5]
  for bad in [-1,3]:
    fibre.freeSegments=bad
    var caught=false
    try:discard buildCurveMesh([fibre])
    except ValueError:caught=true
    doAssert caught
  mixed.curveMotion.add 5..6
  var caught=false
  try:mixed.validate()
  except ValueError:caught=true
  doAssert caught
  echo "PASS mixed pinned and free curve packing and invalid attachments"

proc posed(actor:CastFace,e:Expression):Sculpture =
  result.stillFaces=true
  result.addCastHead(root(),actor,e,worldPoint(0,0,1))

block growth:
  var beards=0
  for actor in company:
    let rest=actor.posed(expression())
    let engaged=actor.posed(expression(blink=0.88,concern=0.56,smile=0.28,jaw=0.24))
    let again=actor.posed(expression())
    var brows,tufts,water:int
    for j,part in rest.pieces:
      let id=part.id.string
      let a=part.mesh
      let b=engaged.pieces[j].mesh
      doAssert engaged.pieces[j].id.string==id
      if id.startsWith("/tear"):
        doAssert a.triangles==b.triangles and a.vertices!=b.vertices
        for p in b.vertices:doAssert isFinite(p.rawVec3)
        inc water
      if id notin ["/brows","/stubble","/hair","/babyHairs"]:continue
      doAssert a.curveVertices==again.pieces[j].mesh.curveVertices
      doAssert a.curveSegments==b.curveSegments and a.varying==b.varying
      var fine=1'f32
      var heavy=0'f32
      var roots=0
      var r=0'f32
      for k,p in a.curveVertices:
        doAssert p[3]>0 and p[3]==b.curveVertices[k][3]
        if a.varying[k][1]==0:
          inc roots
          r=p[3]
          fine=min(fine,r)
          heavy=max(heavy,r)
        elif a.varying[k][1]==1:
          doAssert p[3]<r
      doAssert heavy>fine*1.6 and roots>100
      case id
      of "/brows":
        inc brows
        doAssert a.curveVertices!=b.curveVertices
      of "/stubble":
        inc beards
        doAssert a.curveVertices!=b.curveVertices
        let fit=actor.role.anatomy
        for k in countup(0,a.curveVertices.high,3):
          let p=a.curveVertices[k]
          let line=fit.side[ord(p[0]>fit.mouth[0])].lipSection(p[0])
          if line.extent<0.94 and p[2]>line.depth-0.004:
            doAssert p[1]<line.bottom or p[1]>line.top
      else:inc tufts
    doAssert brows==1 and tufts==2 and water==2
  doAssert beards>=2
  echo "PASS five identities, blink edges, taper ranges, lip clearance and deterministic replay"
