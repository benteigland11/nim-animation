## Gears rotate in the XY plane, driven from one angle on the scene clock.
import ./forms
import ../../cg/modeling_gear_crank_nim/src/gear_crank_lib
export forms, GearCrank, gearCrank, crankAt, CrankSample

proc spurRim*(teeth:int,pitchModule,bore,thickness:float32,
              backlash=0'f32,flankSteps=5,bevel=0'f32):Mesh =
  ## Annular 20-degree involute profile in metres, centred about Z=0.
  ## The bore is a radius. Tooth zero is centred on local +X.
  let outline=spurOutline(teeth,pitchModule.float64,flankSteps,backlash.float64)
  if not (thickness>0 and isFinite(thickness) and bore>0 and
          bore<(teeth.float32/2-1.25)*pitchModule):
    raise newException(ValueError,"Invalid gear width or bore")
  # Shrink and narrow the two face profiles only. Keep the involute at
  # working depth unchanged so the same pitch and phase still apply.
  if not (bevel>=0 and bevel*2<thickness and bevel<=pitchModule*0.16):
    raise newException(ValueError,"Invalid tooth bevel")
  let smaller=pitchModule-bevel/(teeth.float32/2+1)
  if bore>=(teeth.float32/2-1.25)*smaller:
    raise newException(ValueError,"Bevel reaches the bore")
  let inset=if bevel==0:outline else:spurOutline(teeth,smaller.float64,flankSteps,
    min(0.25*smaller.float64,backlash.float64+bevel.float64*1.8))
  let mesh=Mesh()
  proc face(a,b,c,d:Vec3) =
    let normal=Normal[Local](unit(cross(b-a,c-a)))
    let k=int32(mesh.vertices.len)
    for p in [a,b,c,d]:
      mesh.vertices.add localPoint(p[0],p[1],p[2])
      mesh.normals.add normal
      mesh.uv.add [p[0],p[1]]
    mesh.triangles.add [k,k+1,k+2]
    mesh.triangles.add [k,k+2,k+3]
  let dz=vec3(0,0,thickness)
  for i,p in inset:
    let k=(i+1) mod inset.len
    let q=inset[k]
    let a=vec3(p[0].float32,p[1].float32,-0.5*thickness)
    let b=vec3(q[0].float32,q[1].float32,-0.5*thickness)
    if bevel==0:face(a,b,b+dz,a+dz)
    else:
      let c=vec3(outline[i][0].float32,outline[i][1].float32,a[2]+bevel)
      let d=vec3(outline[k][0].float32,outline[k][1].float32,b[2]+bevel)
      let mid=vec3(0,0,thickness-2*bevel)
      face(a,b,d,c)
      face(c,d,d+mid,c+mid)
      face(c+mid,d+mid,b+dz,a+dz)
    # Root-to-base segments lie on a radius and have zero projected cap area.
    if abs(p[0]*q[1]-p[1]*q[0])<1e-12*float64(pitchModule)*pitchModule.float64:continue
    let x=unit(vec3(a[0],a[1],0))*bore-dz*0.5
    let y=unit(vec3(b[0],b[1],0))*bore-dz*0.5
    face(y,x,x+dz,y+dz)
    face(a+dz,b+dz,y+dz,x+dz)
    face(b,a,x,y)
  mesh.validate()
  mesh
