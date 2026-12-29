## Measure the moving tissue and its covering independently. Keep every
## sample along the front, including the adjacent meridians at the closure.
import std/[os,strutils]
import sculpt/procession
import ./principals, ./passage
from ./actions import rehearsal

proc meshRecess(who:Player,rig:Walker,t:Tick):float32 =
  # Average the two opening edges at each height in the seat frame.
  var art:Sculpture
  art.addWalker(who,t,rig)
  let prefix="/" & $who & "/"
  var back:Affine[World,Local]
  var found=false
  for part in art.pieces:
    if part.id.string==prefix & "seat":
      back=inverse(part.toWorld).value
      found=true
  if not found:raise newException(ValueError,"Missing seat frame")
  var profile:array[3,Vec3]
  var count:array[3,int]
  for part in art.pieces:
    if part.id.string!=prefix & "coat":continue
    for i,v in part.mesh.vertices:
      let uv=part.mesh.uv[i]
      if uv[0]!=0 and uv[0]!=1:continue
      for j,k in [6'f32,8,9]:
        if abs(11*uv[1]-k)>0.0001:continue
        profile[j]=profile[j]+apply(back,apply(part.toWorld,v)).rawVec3
        inc count[j]
  for j,v in profile.mpairs:
    if count[j]==0:raise newException(ValueError,"Missing front section")
    v=v*(1'f32/float32(count[j]))
  let (top,mid,low)=(profile[0],profile[1],profile[2])
  1000*(low[2]+(top[2]-low[2])*(mid[1]-low[1])/(top[1]-low[1])-mid[2])

let args=commandLineParams()
if args.len>2 or (args.len==2 and args[1]!="actions"):
  quit "abdomen_check [edrinVale|corinDace|avenSolt] [actions]"
let who=if args.len==0:avenSolt else:parseEnum[Player](args[0])
let rig=if args.len==2:rehearsal(who) else:prepareWalk(who,streetClothes,manners[who])
echo "actor,frame,predicted_ratio,volume_ratio,min_cell,max_cell,travel_mm,column,station,body_mm,coat_mm,mesh_belly_mm"
for n in 0..<frames:
  let frame=rig.sampleDrape(Tick(n*2000))
  let a:AbdomenStats=frame.abdomen
  let mesh=if n mod 4==0: $meshRecess(who,rig,Tick(n*2000)) else:""
  for col in -3..3:
    for row,r in frame.abdominalProfile(col):
      echo who,",",n,",",a.predictedRatio,",",a.totalRatio,",",a.minRatio,",",
        a.maxRatio,",",a.travelMm,",",col,",",6+row.float32*0.5,",",r.bodyMm,",",r.coatMm,",",
        (if col==0 and row==4:mesh else:"")
