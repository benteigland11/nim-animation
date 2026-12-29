## Inspect the actual welded surface used in the unloaded walk.
import std/tables
from sculpt/groom import raycastMesh
import sculpt/[recovery,anatomyview,contacts]
import ../../examples/outskirts/[principals,passage,arm_pass,steady,regain,unified_study]
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import closePairs

static:
  doAssert not compiles(fitNeck(TorsoGrade(),10))
  doAssert not compiles(fitNeck(TorsoGrade(),590))
  doAssert TorsoGrade().fitNeck(380)==TorsoGrade().withNeckGirth(380)

proc closed(mesh:Mesh) =
  mesh.validate()
  var edges=initCountTable[(int32,int32)]()
  for f in mesh.triangles:
    for j,id in f:edges.inc((id,f[(j+1) mod 3]))
  for e,n in edges:
    doAssert n==1 and edges[(e[1],e[0])]==1
  doAssert mesh.vertices.len-edges.len div 2+mesh.triangles.len==2

# Measure the rendered surface in a moving thoracic frame. Sample the
# collar ridge against its neighbours, the chest against the midline and
# the shoulder cap against the narrower arm below it, on both sides.
proc relief(mesh:Mesh,section:TorsoSection,bones:TrunkBones) =
  let centre=section.body[4*drapeCols].rawVec3
  let across=unit(section.body[12*drapeCols+30].rawVec3-section.body[12*drapeCols+10].rawVec3)
  let front=unit(cross(across,bones.spine[^1]-bones.spine[0]))
  let up=cross(front,across)
  proc span(p,axis:Vec3):float32 =
    let hit=raycastMesh(addr mesh,mesh.triangles,p+axis*0.20,axis*(-1))
    doAssert hit.hit
    dot(hit.pos-p,axis)*1000
  proc depth(x,y:float32):float32=span(centre+(across*x+up*y)*0.001,front)
  let sternum=depth(0,-68)
  for side,arm in bones.arm:
    let x=55*(2*side.float32-1)
    let clavicle=depth(x,6)-0.5*(depth(x,26)+depth(x,-14))
    let pec=depth(x,-68)-sternum
    let dir=unit(arm[1]-arm[0])
    let cap=span(arm[0]+dir*0.034,bones.armOutward[side])-
      span(arm[0]+dir*0.135,bones.armOutward[side])
    doAssert clavicle in 3'f32..12'f32, "Clavicle relief mm " & $clavicle
    doAssert pec in 8'f32..24'f32, "Pectoral relief mm " & $pec
    doAssert cap in 0'f32..24'f32, "Lateral deltoid relief mm " & $cap
    echo "Relief mm ",side," ",clavicle," ",pec," ",cap

for who in Player:
  let take=armPass(who,walkingIntent(manners[who]))
  let rig=steadyBody(who,take,frameCount=durationFrames)
  doAssert rig.wardrobe==nil and rig.pants==nil
  let role=castList[who].role
  var topology:seq[array[3,int32]]
  var originalContacts=0
  var minHandGap=1'f32
  for n in 52..103:
    let t=Tick(n*2000)
    let note=rig.actingAt(t)
    let profile=rig.actor.torsoSection(t).thoraxProfile
    for row in [6,8]:
      let d=profile[row]
      doAssert 0.5*(d.pectoralR+d.pectoralL)-d.sternum>1
      doAssert d.spine-0.5*(d.bladeR+d.bladeL)>1
    # Measure skin to hand without the trouser guard or sleeve correction.
    let sample=rig.free.sampleHuman(t)
    var art:Sculpture
    let clay=enamel(vec3(0.28,0.50,0.55))
    art.walkingHands(root(),sample.beat,sample.hands,clay,trouserGuard=false)
    let legs=lowerBody(sample.beat,rig.actor.torsoSection(t),rig.tissue.sampleLegs(t))
    art.put(root(),"legs",legs.surface,clay)
    for i in 0..1:
      let gap=art.surfaceGap("/hand" & $i & "/flesh","/legs").toFloat32
      minHandGap=min(minHandGap,gap)
      doAssert gap>0, $who & " hand " & $i & " at frame " & $n
    if n==103:echo who," unguarded hand gap mm ",minHandGap*1000
    let mesh=rig.free.studySkin(t,role,note)
    if n in [52,64,76,88,103]:mesh.relief(rig.actor.torsoSection(t),rig.actor.bonesAt(t))
    if n==52:
      mesh.closed()
      topology=mesh.triangles
    doAssert mesh.triangles==topology
    var points:seq[Vec3]
    for v in mesh.vertices:points.add v.rawVec3
    let hits=closePairs(points,mesh.triangles,0)
    if hits.len>0:
      # Some source lips touch. Permit only original head faces whose
      # three positions and indices are exactly unchanged by the join.
      let head=role.studyCage(note.body.face,role.reactionMotion(note.body,note.crown))
      let offset=points.len-head.vertices.len
      var source=initTable[array[3,int32],bool]()
      for f in head.triangles:source[f]=true
      for hit in hits:
        for k in [hit.faceA,hit.faceB]:
          var f=mesh.triangles[k]
          for id in f.mitems:id-=offset.int32
          doAssert f in source,$who & " new contact at frame " & $n & " face " & $k
          for id in f:
            doAssert points[id+offset]==apply(note.body.head,head.vertices[id]).rawVec3
      originalContacts+=hits.len
  # Revisit an off-grid shutter sample after the last frame.
  let t=Tick(152073)
  var art:Sculpture
  art.studyHuman(root(),t,rig.free,role,rig.actingAt(t))
  var found=false
  for part in art.pieces:
    if string(part.id)=="/surface":
      found=true
      doAssert part.mesh.triangles==topology
    doAssert string(part.id)!="/head"
  doAssert found
  echo who," 52 closed frames, no new intersections, original face contacts ",originalContacts

# Follow the entire planted transfer, including the anterior axillary
# fold under arm elevation and the crease at the flexed elbow.
block:
  let rig=rehearse(edrinVale)
  for n in 0..<studyLength:
    let t=Tick(n*2000)
    let skin=rig.free.studySkin(t,vale,rig.actingAt(t))
    if n==0:skin.closed()
    if n in [26,49,66]:
      # Sample outwards from the lifted humerus. The swept cap must
      # retain the middle deltoid even where the axilla is relaxed.
      let bones=rig.actor.bonesAt(t)
      let arm=bones.arm[1]
      let lateral=bones.armOutward[1]
      let anchor=arm[0]+(arm[1]-arm[0])*0.17
      let hit=raycastMesh(addr skin,skin.triangles,anchor+lateral*0.2,lateral*(-1))
      let radius=rig.actor.armAt(t,1).skinRadius(0.17,0,1)
      let ratio=dot(hit.pos-anchor,lateral)/radius
      doAssert hit.hit and ratio in 0.88'f32..1.20'f32, "Lifted deltoid " & $ratio
      echo "Frame ",n," lateral radius / muscle envelope ",ratio
    var points:seq[Vec3]
    for p in skin.vertices:points.add p.rawVec3
    let hits=closePairs(points,skin.triangles,0)
    doAssert hits.len==0,"Transfer frame " & $n & " crossing " & $hits[0]
  echo "Vale clear through ",studyLength," reach, lift and return frames"
