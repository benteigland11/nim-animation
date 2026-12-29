## Two walkers in rear three-quarter view. All garments are evaluated in body space.
import std/[math,strutils]
import sculpt/stride
import ./basin

proc headMesh(data:string):Mesh =
  var m = Mesh()
  var count = 0
  for line in data.splitLines:
    if line.len==0: continue
    if count==0:
      count = parseInt(line)
      continue
    let a = line.splitWhitespace
    if m.vertices.len<count:
      m.vertices.add localPoint(parseFloat(a[0]),parseFloat(a[1]),parseFloat(a[2]))
      m.uv.add [0'f32,0'f32]
      m.normals.add Normal[Local](vec3(0,1,0))
    else:
      m.triangles.add [parseInt(a[0]).int32,parseInt(a[1]).int32,parseInt(a[2]).int32]
  deform(m,proc(p:Point[Local],u,v:float32):Point[Local]=p)

func twill(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let v = p.local.rawVec3
  let a = noise3(v*13)
  let b = noise3(v*63)
  let rim = pow(1-p.facing,4)
  s.dye = s.dye*(0.74+0.19*a+0.19*b+0.29*rim)
  s.normal = Normal[World](p.normal.rawVec3+vec3(a-0.5,b-0.5,0)*0.047)

func fibre(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let v = p.local.rawVec3
  let a = noise3(vec3(v[0]*315,v[1]*36,(v[2]+0.27*v[1])*150))
  s.dye = s.dye*(0.17+2.8*a*a)

template baked(file:static string):Mesh =
  const data = staticRead(file)
  headMesh(data)

let
  heads = [baked("vale.mesh"),baked("corin.mesh")]
  hair = [baked("vale-hair.mesh"),baked("corin-hair.mesh")]
  skin = enamel(vec3(0.39,0.174,0.093),0,0.58)
  pants = enamel(vec3(0.034,0.033,0.04),0,0.83).coated(shader=twill)
  leather = enamel(vec3(0.045,0.022,0.013),0,0.44)
  sole = enamel(vec3(0.014,0.011,0.009),0,0.82)
  shoe = blockMesh(vec3(0.109,0.094,0.273),metres(0.041),5)
  tread = blockMesh(vec3(0.113,0.032,0.276),metres(0.014),3)

type Ring* = array[4,float32] # height, half width, half depth, center z
proc cloth*(profile:seq[Ring],sway,phase,lean:float32):Mesh =
  patch(56,(profile.len-1)*4,proc(u,v:float32):Point[Local] =
    let a = u*Turn
    let t = v*float32(profile.high)
    let i = min(int(t),profile.high-1)
    let f = t-i.float32
    var r:Ring
    for k in 0..3:
      let l = profile[max(0,i-1)][k]
      let m = profile[i][k]
      let n = profile[i+1][k]
      let o = profile[min(profile.high,i+2)][k]
      r[k] = m+0.5*f*((n-l)+f*((2*l-5*m+4*n-o)+f*(3*(m-n)+o-l)))
    let hem = (1-v)^3
    let y = r[0]+hem*0.012*sin(a*4+phase)
    let ripple = (0.005+0.007*hem)*sin(a*9+v*3+sin(6*v+a*2))+
      0.004*sin(a*15-v*5)+0.005*sin(y*56+4*cos(3*a)+phase*0.5)*ease(0.45,0.03,abs(y-0.21))
    let x = sin(a)*(r[1]+ripple)+hem*sway
    let z = cos(a)*(r[2]+ripple)+r[3]-y*lean+hem*0.047*sin(phase+3*x)
    localPoint(x,y,z),true)

proc trouser(leg:LegPose,side:float32):Mesh =
  patch(24,42,proc(u,v:float32):Point[Local] =
    let a = u*Turn
    let lo = leg.ankle+(leg.knee-leg.ankle)*(2*v)
    let hi = leg.knee+(leg.hip-leg.knee)*(2*v-1)
    let q = lo+(hi-lo)*ease(0.43,0.57,v)
    let wrinkle = 0.006*sin(71*v+3*sin(2*a+v*6)+side)*max(ease(0.3,0,v),ease(0.22,0,abs(v-0.49)))
    let r = 0.068+0.016*ease(0.42,0.71,v)-0.035*ease(0.73,0.98,v)+0.004*cos(6*a+v*3)+wrinkle
    localPoint(q[0]+sin(a)*r,q[1]+0.028,q[2]+cos(a)*r*1.12),true)

proc actor*(art:var Sculpture,site:Mount,pose:WalkPose,corin:bool,look:float32):Mount {.discardable.} =
  ## Return the animated crown mount for hats and other headwear.
  let id = ord(corin)
  let wide = if corin: 1.00'f32 else: 0.893'f32
  let lean = if corin: 0.047'f32 else: 0.149'f32
  let dye = if corin: vec3(0.157,0.073,0.031) else: vec3(0.198,0.183,0.155)
  let wool = enamel(dye,0,0.89).coated(shader=twill)
  let edge = enamel(dye*0.62,0,0.79).coated(shader=twill)
  let grey = if corin: vec3(0.061,0.042,0.031) else: vec3(0.24,0.243,0.227)
  let locks = enamel(grey,0,0.64).coated(shader=fibre)
  for i,leg in pose.legs:
    let side = i.float32*2-1
    let ankle = leg.ankle
    assembly art,site:
      group "leg" & $i,moveBy(0,0,0):
        part "trouser",trouser(leg,side),pants
        group "foot",moveBy(ankle[0],ankle[1],ankle[2])*yaw(radians(-side*0.07))*pitch(radians(leg.pitch)):
          part "boot",shoe,leather,moveBy(0,-0.012,-0.063)
          part "sole",tread,sole,moveBy(0,-0.067,-0.063)
          part "ankle",ball(1,16,10),leather,fit(0,0.023,0,0.052,0.095,0.074)
  let p = pose.pelvis
  let body = site.child("coat",moveBy(p[0],p[1],0)*yaw(radians(pose.twist*0.83))*
    roll(radians(pose.tilt))*stretch(wide,1,1))
  let long = if corin: -0.11'f32 else: -0.402'f32
  let width = if corin: 0.212'f32 else: 0.253'f32
  let shell = cloth(@[[long,width,0.164'f32,0.021'f32],
    [long+0.02'f32,width+0.004'f32,0.166,0.021],[-0.036,0.221,0.169,0.007],
    [0.115,0.18,0.139,0.009],[0.29,0.197,0.146,0.01],
    [0.42,0.219,0.14,0.0],[0.481,0.196,0.116,-0.013],
    [0.523,0.105,0.099,-0.023],[0.535,0.032,0.043,-0.03]],-p[0],pose.phase,lean)
  let collar = cloth(@[[0.462'f32,0.156'f32,0.137'f32,-0.023'f32],
    [0.488,0.146,0.141,-0.029],[0.565,0.116,0.114,-0.024],
    [0.581,0.117,0.114,-0.023],[0.575,0.101,0.106,-0.024]],0,0,lean)
  assembly art,body:
    part "back",shell,wool
    part "collar",collar,edge
    part "scarf",ball(1,26,14),pants,fit(0,0.521,-0.55*lean-0.03,0.112,0.081,0.102)
  # Follow a row of the animated coat so stitching cannot float off the back.
  proc backPanel(row:int,drop,depth:float32):Mesh =
    patch(24,3,proc(u,v:float32):Point[Local] =
      let i = (round(24*u).int+56-12) mod 56
      let q = shell.vertices[row*56+i]
      localPoint(q.x*(1+0.02*v),q.y-drop*v,q.z+depth*(0.48+0.52*v)))
  if corin:
    let yoke = backPanel(20,0.048,0.015)
    let seam = backPanel(20,0.054,0.011)
    assembly art,body:
      part "welt",seam,edge
      part "yoke",yoke,wool
  else:
    let belt = backPanel(12,0.042,0.013)
    assembly art,body:
      part "belt",belt,edge
    for i in [-1,1]:
      let q = shell.vertices[12*56+(56+6*i) mod 56]
      assembly art,body:
        part "horn" & $i,ball(1,10,6),leather,fit(q.x,q.y-0.021,q.z+0.014,0.011,0.011,0.006)
    let seam = sweep(proc(u:float32):Point[Local] =
      let q = shell.vertices[round(u*20).int*56]
      localPoint(q.x,q.y,q.z+0.0015),0.0024,20,5)
    assembly art,body:
      part "pleat",seam,edge
  for k in 0..1:
    let side = k.float32*2-1
    let sleeve = cloth(@[[0.004'f32,0.049'f32,0.061'f32,-0.16'f32],
      [0.064,0.061,0.076,-0.131],[0.152,0.068,0.089,-0.051],
      [0.202,0.075,0.085,0.009],[0.268,0.071,0.089,0.011],
      [0.4,0.070,0.097,-0.009],[0.453,0.058,0.087,-0.014],
      [0.478,0.026,0.045,-0.019],[0.484,0.008,0.017,-0.02]],0,0,lean)
    let arm = deform(sleeve,proc(q:Point[Local],u,v:float32):Point[Local]=
      localPoint(q.x+side*(0.157+0.047*sin(v*Turn*0.49)),q.y,q.z))
    assembly art,body:
      part "sleeve" & $k,arm,wool
  let head = body.child("head",moveBy(0,0.656,-0.55*lean-0.043)*stretch(1.18/wide,1.074,1.14)*
    yaw(radians(Turn*0.5+look-pose.twist*0.73))*pitch(radians(lean*0.76+0.018*sin(pose.phase*2)))*
    moveBy(0,0.115,0))
  assembly art,head:
    part "skin",heads[id],skin
    part "hair",hair[id],locks
  result=head

proc castHead*(art:var Sculpture,site:Mount,corin:bool,complexion:Finish) =
  ## Rest origin at the crown. Metres, +Z forward. Same cast as the ridge walk.
  let id = ord(corin)
  let grey = if corin: vec3(0.066,0.073,0.079) else: vec3(0.131,0.137,0.15)
  # Fold the cropped base of the scan into the garment neck when leaning.
  let fitted = deform(heads[id],proc(p:Point[Local],u,v:float32):Point[Local] =
    let join = ease(-0.174,-0.263,p.y)*ease(0.067,0.008,p.z)
    localPoint(p.x*(1-0.45*join),p.y,p.z*(1-0.59*join)+0.022*join))
  art.put(site,"skin",fitted,complexion)
  art.put(site,"hair",hair[id],enamel(grey,0,0.64).coated(shader=fibre))

