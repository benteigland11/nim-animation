## Anatomical sections through the posed triangles, in actor-local metres.
import sculpt/[procession,trace]
import ./passage, ./principals
from ./ensemble import builds

type Section* = object
  quad*,trouser*,shoulder*,sockRadius*:float32

proc radius(mesh:Mesh,origin,direction:Vec3):float32 =
  var scene:Sculpture
  scene.put(root(),"section",mesh,enamel(vec3(0.5,0.5,0.5),0,1))
  var world=scene.build()
  defer:world.close()
  let hit=trace(addr world,origin,direction,0,0.25)
  hit.dist

proc sectionAt*(rig:Walker,n:int):Section =
  let t=Tick(n*2000)
  let beat=rig.beatAt(t)
  let front=beat.gait.legs[0]
  let back=beat.gait.legs[1]
  let body=lowerBody(beat,rig.sampleDrape(t),rig.tissue.sampleLegs(t))
  let centre=front.knee+(front.hip-front.knee)*0.34
  let anterior=unit(cross(vec3(1,0,0),front.hip-front.knee))
  result.quad=radius(body.surface,centre,anterior)
  result.trouser=radius(body.trouserShell,centre,anterior)
  var art:Sculpture
  art.addWalker(avenSolt,t,rig)
  let socket=beat.stance.reachSpan(builds[avenSolt],left=true,grade=styles[avenSolt].grade).socket
  var shoe:Affine[World,Local]
  for p in art.pieces:
    if p.id.string=="/avenSolt/foot1/sole":shoe=inverse(p.toWorld).value
  for p in art.pieces:
    case p.id.string
    of "/avenSolt/tailoring/sleeve1":
      # Recover the upper-arm direction from the free sleeve just above
      # the elbow. Measure towards the front of the rotated upper arm.
      var axis:Vec3
      for i,uv in p.mesh.uv:
        if abs(uv[1]-0.5)<0.001:axis=axis+(p.mesh.vertices[i].rawVec3-socket)
      axis=unit(axis)
      let roof=unit(cross(axis,vec3(1,0,0)))
      result.shoulder=radius(p.mesh,socket+axis*0.080,roof)
    of "/avenSolt/foot1/sock":
      let local=back.footMount(true)
      let up=unit(back.knee-back.ankle)
      for v in p.mesh.vertices:
        let point=apply(local,apply(shoe,apply(p.toWorld,v))).rawVec3
        let d=point-back.ankle
        if d[1]>0.02:result.sockRadius=max(result.sockRadius,length(d-up*dot(d,up)))
    else:discard

when isMainModule:
  import ./actions
  let rig=rehearsal(avenSolt)
  echo "frame,quad_mm,trouser_mm,shoulder_mm,sock_radius_mm"
  for n in 0..<frames:
    let s=rig.sectionAt(n)
    echo n,",",s.quad*1000,",",s.trouser*1000,",",s.shoulder*1000,",",s.sockRadius*1000
