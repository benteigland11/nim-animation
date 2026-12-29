## Compare a moving lower body with its rigid control at the same joint pose.
import sculpt/procession
import ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib

proc skinGap*(skin,shell:Mesh):Clearance =
  # The upper edge is sewn to the exact waist. Check all other cloth
  # triangles against the entire body, including the opposite leg.
  var body,wool:seq[Vec3]
  var faces:seq[array[3,int32]]
  for p in skin.vertices:body.add p.rawVec3
  for p in shell.vertices:wool.add p.rawVec3
  let waist=body.len-2*drapeCols
  for i in 0..<body.len:
    if i>=waist:doAssert body[i]==wool[i]
    else:doAssert dot(wool[i]-body[i],skin.normals[i].rawVec3)>0
  for f in shell.triangles:
    if max(f[0],max(f[1],f[2]))<waist:faces.add f
  meshClearance(body,skin.triangles,wool,faces)

when isMainModule:
  import std/[os,strutils]
  import ./principals, ./passage
  if paramCount()!=1 or paramStr(1) notin ["0","1","2"]:quit "layer_check 0|1|2"
  let who=Player(parseInt(paramStr(1)))
  let rig=prepareWalk(who,streetClothes,manners[who])
  echo "actor,frame,gap_mm,body_peak_mm,wool_peak_mm,right_glute,right_quad,right_ham,right_calf,right_adductors,left_glute,left_quad,left_ham,left_calf,left_adductors"
  for n in 0..<frames:
    let t=Tick(n*2000)
    let pose=rig.style.steps(t)
    let frame=rig.sampleDrape(t)
    let sample=rig.tissue.sampleLegs(t)
    let body=lowerBody(pose,frame,sample)
    let shell=body.trouserShell
    let control=lowerBody(pose,frame)
    let still=control.trouserShell
    let gap=skinGap(body.surface,shell)
    doAssert gap.distance>0, "Contact at frame " & $n & " " & $gap
    var peak,transfer:float32
    for i,p in body.surface.vertices:
      peak=max(peak,length(p.rawVec3-control.surface.vertices[i].rawVec3))
      transfer=max(transfer,length(shell.vertices[i].rawVec3-still.vertices[i].rawVec3))
    var row= @[$who,$n,$(gap.distance*1000),$(peak*1000),$(transfer*1000)]
    for left in [false,true]:
      for load in sample.muscleLoad(left):row.add $load
    echo row.join(",")
