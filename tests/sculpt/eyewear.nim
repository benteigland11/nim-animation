## Check rigid fit in the head frame and on a moving face.
import sculpt/[eyewear,contacts,acting]
import ../../examples/outskirts/principals

for actor in Player:
  let role=castList[actor].role
  let fit=fitSpectacles(role)
  doAssert fit.centres[0][0] < fit.centres[1][0]
  for i in 0..1:
    doAssert abs(fit.centres[i][1]-role.eyes[i][1]+0.005)<0.001
    doAssert abs(fit.centres[i][0]-role.eyes[i][0]) < fit.radii[0]*0.45
  for index,pose in [expression(),expression(blink=1,smile=0.65)]:
    var art:Sculpture
    let site=root().child("head",moveBy(0.31,-0.22,0.55)*yaw(radians(0.75*index.float32)))
    art.put(site,"face",role.perform(pose,levels=2),enamel(vec3(0.5,0.3,0.2)))
    art.wearSpectacles(site,fit)
    proc gap(part:string):float32 =
      art.closestSurfaces("/head/face","/head/"&part).gap.toFloat32
    for side in ["0","1"]:
      doAssert gap("rim"&side)>0.0005 and gap("lens"&side)>0.001
      doAssert gap("pad"&side)<0.0002
      doAssert gap("arm"&side) in 0.00005'f32..0.0006'f32
      for joint in ["support","hinge"]:
        doAssert art.closestSurfaces("/head/rim"&side,"/head/"&joint&side).gap.toFloat32<0.0001
      doAssert art.closestSurfaces("/head/rim"&side,"/head/bridge").gap.toFloat32<0.0001
    doAssert gap("bridge")>0.001
    var count=0
    for p in art.pieces:
      if p.finish.program.glsl!=nil:
        var s:SurfaceResponse
        p.finish.program.host(ShadingPoint(facing:1),s)
        doAssert abs(s.opacity-0.007)<1e-6
        p.finish.program.host(ShadingPoint(facing:0),s)
        doAssert s.opacity==1
        inc count
    doAssert count==2
  echo "PASS ",actor," lens clearance, nose pads, hinges, ear clearance and paired coverage"

for drop in [-1'f32,13'f32]:
  var refused=false
  try:discard fitSpectacles(vale,dropMm=drop)
  except ValueError:refused=true
  doAssert refused
