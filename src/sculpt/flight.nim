## Soaring raptor in body coordinates. +Y dorsal, -Z forward, one model metre
## per half-span. Parent mount supplies translation, heading, bank and size.
import std/math
import ./surface
import ../../cg/modeling_soaring_wing_nim/src/soaring_wing_lib
export surface

type
  Stroke* = object
    phase*, effort*, trim*:float32  ## radians, fraction of a full stroke, dihedral
  Pinion = object
    root, tip, width:Vec3
    arch, curl:float32

func arm(s:Stroke,side:int):WingPose =
  let a = s.phase
  let f = s.effort
  let recovery = f*smoothstep(-0.5'f32,0.7'f32,cos(a))
  let bend = s.trim+f*0.77'f32*sin(a)
  wingPose(side,[0.054'f32,0.038'f32,-0.078'f32],[0.186'f32,0.228'f32,0.166'f32],
    [bend+0.075'f32,s.trim-0.035'f32+f*0.83'f32*sin(a-0.23'f32),s.trim+f*0.93'f32*sin(a-0.62'f32)-0.09'f32],
    [0.54'f32+0.32'f32*recovery,-0.61'f32-0.25'f32*recovery,0.18'f32+0.48'f32*recovery],
    [0.06'f32*f*cos(a),0.18'f32*f*cos(a+0.21'f32),0.32'f32*f*cos(a+0.38'f32)])

func primary(w:WingPose,i:int,f:float32):Pinion =
  # Outermost primaries fan from the wrist. Their tips lag the hand.
  let q = i.float32/10
  let span = 0.084'f32+q*0.437'f32
  let aft = 0.286'f32-0.315'f32*q*q-0.043'f32*q
  let frac = 0.13'f32+0.87'f32*q
  let root = w.attach(2,frac,[0'f32,0,0])
  let taper = 1-0.28'f32*smoothstep(0.66'f32,1,q)
  let tip = w.attach(2,frac,[span*taper,0.05'f32*q*q+0.034'f32*f,aft])
  let width = w.attach(2,frac,[aft*0.142'f32,0.002'f32,-span*0.142'f32])-root
  Pinion(root:root,tip:tip,width:width,arch:0.016'f32,curl:0.012'f32*q)

func wingtip*(s:Stroke,side:int):Vec3 =
  primary(s.arm(side),8,-s.effort*cos(s.phase)).tip

func vane(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let x = abs(p.v-0.5'f32)
  let barbs = sin(320*p.u-25*x)
  let shaft = 1-smoothstep(0.008'f32,0.024'f32,x)
  let bars = smoothstep(0.25'f32,0.95'f32,sin(32*p.u+2*x))
  r.dye = r.dye*(0.56'f32+0.35'f32*bars+0.92'f32*smoothstep(0.86'f32,1,p.u)+0.075'f32*barbs+0.38'f32*x+0.48'f32*shaft)

proc plume(art:var Sculpture,parent:Mount,name:string,pl:Pinion,color:Vec3,split=false) =
  let shape = patch(14,6,proc(u,v:float32):Point[Local] =
    let profile = (0.21'f32+0.79'f32*pow(max(0'f32,sin(PI.float32*pow(u,1.5'f32))),0.29'f32))*
      (if split:1-0.44'f32*smoothstep(0.54'f32,0.87'f32,u) else:1'f32)
    let c = 2*v-1
    let curve = sin(u*PI.float32)
    Point[Local](lerp(pl.root,pl.tip,u)+pl.width*(c*profile+pl.curl*curve)+
      vec3(0,pl.arch*curve-0.005'f32*c*c*profile,0)))
  art.put(parent,name,shape,enamel(color,0,0.8'f32,sheen=0.035'f32).backlit(0.22'f32).coated(shader=vane))

proc wing(art:var Sculpture,parent:Mount,s:Stroke,side:int) =
  let w = s.arm(side)
  let m = parent.child((if side==1:"right" else:"left"),moveBy(0,0,0))
  let ink = vec3(0.031'f32,0.024'f32,0.021'f32)
  let chestnut = vec3(0.121'f32,0.059'f32,0.027'f32)
  for j in 0..2:
    let joint = w.joint(j)
    let radius = 0.051'f32-0.011'f32*j.float32
    art.put(m,"joint" & $j,ball(radius,14,9),enamel(chestnut,0,0.84,sheen=0.09),
      moveBy(joint[0],joint[1],joint[2]))
    let tube = sweep(proc(u:float32):Point[Local] =
      Point[Local](w.attach(j,u,[0'f32,0,0])),
      proc(u:float32):float32 = 0.051'f32-0.011'f32*(j.float32+u),5,10)
    art.put(m,"leading" & $j,tube,enamel(chestnut,0,0.84'f32,sheen=0.13'f32))
  for i in 0..10:
    let q = i.float32/10
    let feather = primary(w,i,-s.effort*cos(s.phase))
    art.plume(m,"primary" & $i,feather,ink*(1.44'f32-0.53'f32*q),i>=5)
    var covert = feather
    covert.root[1]+=0.018'f32
    covert.tip = lerp(covert.root,covert.tip,0.48'f32)
    covert.tip[1]+=0.028'f32
    covert.width = covert.width*1.1'f32
    art.plume(m,"cover" & $i,covert,chestnut*(1.18'f32-0.5'f32*q))
  # Lesser coverts cross the elbow and taper down the hand.
  for i in 0..40:
    let q = i.float32/40
    let j = min(2,int(3*q))
    let u = q*3-j.float32
    let base = w.attach(j,u,[0'f32,0,0])
    let d = 0.051'f32 - 0.033'f32*q
    let front = base+vec3(0,d*0.49,-d)
    let reach = 0.10+0.051*sin(PI.float32*q)+0.017*cos(i.float32*28.0)
    let aft = base+vec3(side.float32*(0.024+q*0.093),d+0.021,reach)
    let c = lerp(chestnut,ink,q*0.8)*(0.71+0.41*sin(i.float32*16.7))
    art.plume(m,"lesser" & $i,Pinion(root:front,tip:aft,
      width:vec3(0.026*side.float32,0.004,0.003),arch:0.029),c)
    # The underwing coverts wrap around the leading edge in bone space.
    let a = w.attach(j,u,[0'f32,-0.36'f32*d,-d])
    let b = w.attach(j,u,[0.026'f32,-d*0.93'f32,reach*0.88'f32])
    let half = w.attach(j,u,[0.023'f32,0,0])-base
    art.plume(m,"lining" & $i,Pinion(root:a,tip:b,width:half,arch: -0.023),
      c*(1.1+0.29*cos(i.float32*21.7)))
  for i in 0..19:
    let q = i.float32/19
    let j = min(1,int(2*q))
    let u = q*2-j.float32
    let base = w.attach(j,u,[0'f32,0,0])
    let edge = lerp(w.joint(0),primary(w,0,0).tip,q)
    let outer = primary(w,0,0).tip-w.joint(0)
    let span = unit(vec3(outer[0],outer[1],0))
    let rear = edge+vec3(side.float32*0.013'f32,-0.065'f32*(1-q),0.328'f32*(1-q)+0.102'f32*sin(q*PI.float32)+0.008'f32*cos(33*q))
    for layer in 0..2:
      let k = layer.float32
      let a = base+vec3(0,k*0.016'f32,0)
      let b = lerp(base,rear,1-k*0.266'f32+0.036'f32*sin(8.5'f32*i.float32+k*17.88'f32))+vec3(0,k*0.012'f32,0)
      let width = span*(0.039'f32-0.0018'f32*k)
      let color = lerp(ink,chestnut,0.39'f32*k)*(0.97'f32+0.31'f32*sin(15.1'f32*i.float32))
      art.plume(m,"row" & $layer & "-" & $i,Pinion(root:a,tip:b,width:width,arch:0.035'f32),color)

proc contour(art:var Sculpture,parent:Mount) =
  # Stagger each tract around a tapered keel. The root sits inside the body,
  # and the free end lifts away from the following row.
  for row in 0..9:
    for i in -16..16:
      let id = row*33+i+16
      let seed = id.float32
      let a = 0.119'f32*(i.float32+0.42*float32(row mod 2)+0.16*sin(seed*3.78))
      let z = -0.225'f32+0.04*row.float32+0.016*sin(seed*14.3)
      let reach = 0.085'f32+0.018*cos(seed*1.47)
      let normal = vec3(sin(a),-cos(a),0)
      let width = vec3(cos(a),sin(a),0)*0.013
      let down = smoothstep(-0.27,0.1,z)
      let color = lerp(vec3(0.154,0.072,0.031),vec3(0.056,0.031,0.019),down)*
        (0.98+0.22*sin(seed*8.1)+0.12*cos(a*14))
      let shape = patch(7,4,proc(u,v:float32):Point[Local] =
        let depth = z+u*reach
        let section = sqrt(max(0.02'f32,1-(depth/0.284)*(depth/0.284)))
        let c = 2*v-1
        let r = section*(0.098+0.011*smoothstep(0,0.74,u))+0.002*u-0.0015*c*c
        let edge = 1-0.78*smoothstep(0.68,1,u)
        Point[Local](vec3(0,0.03*smoothstep(-0.13,-0.24,depth),depth)+normal*r+width*(c*edge)))
      art.put(parent,"contour" & $id,shape,enamel(color,0,0.88,sheen=0.048).coated(shader=vane))

proc addRaptor*(art:var Sculpture,parent:Mount,s:Stroke,fan=0.55'f32) =
  if not (fan in 0'f32..1'f32 and s.effort in 0'f32..1'f32):
    raise newException(ValueError,"Expected fractional effort and tail spread")
  let dark = enamel(vec3(0.055'f32,0.031'f32,0.017'f32),0,0.88'f32,sheen=0.17'f32)
  let gold = enamel(vec3(0.22'f32,0.09'f32,0.031'f32),0,0.82'f32,sheen=0.14'f32)
  let egg = ball(1,32,18)
  art.put(parent,"thorax",egg,dark,stretch(0.096'f32,0.103'f32,0.248'f32))
  art.contour(parent)
  art.put(parent,"mantle",egg,gold,moveBy(0,0.068'f32,-0.18'f32)*stretch(0.067'f32,0.071'f32,0.129'f32))
  art.put(parent,"head",egg,gold,moveBy(0,0.099'f32,-0.272'f32)*stretch(0.059'f32,0.057'f32,0.077'f32))
  let beak = sweep(proc(u:float32):Point[Local] = localPoint(0,0.095'f32-0.038'f32*u*u*u,-0.32'f32-0.079'f32*u),
     proc(u:float32):float32 = 0.027'f32-0.026'f32*u,12,10)
  art.put(parent,"bill",beak,enamel(vec3(0.39'f32,0.25'f32,0.092'f32),0.14'f32,0.44'f32))
  # Overlapping hackles and scapulars break up the contour of the neck.
  for i in -8..8:
    let a = i.float32*0.165'f32
    let tuft = Pinion(root:vec3(0.049*sin(a),0.101+0.043*cos(a),-0.271),
      tip:vec3(0.092*sin(a),0.049+0.09*cos(a),-0.062+0.041*cos(17*a)),
      width:vec3(0.016*cos(a),-0.016*sin(a),0),arch:0.011)
    art.plume(parent,"hackle" & $i,tuft,vec3(0.268,0.12,0.037)*(1+0.27*sin(27*a)))
  for i in 0..78:
    let x = i.float32/78
    let angle = (float32(i mod 13)/12-0.5)*2.62
    let z = -0.218+0.361*x
    let dx = sin(angle)
    let dy = cos(angle)
    let a = vec3(0.069*dx,0.072*dy+0.038,z)
    let b = vec3(0.121*dx,(0.106-0.046*x*x)*dy+0.008, z+0.12+0.028*sin(7*i.float32))
    let c = lerp(vec3(0.162,0.077,0.029),vec3(0.041,0.023,0.014),x)*
      (0.96+0.36*cos(i.float32*23.7))
    art.plume(parent,"back" & $i,Pinion(root:a,tip:b,width:vec3(0.026*dy,-0.026*dx,0),arch:0.017),c)
  for side in [-1,1]:
    art.put(parent,"eye" & $side,egg,enamel(vec3(0.018'f32,0.014'f32,0.01'f32),0.2'f32,0.17'f32),
      moveBy(0.047'f32*side.float32,0.110'f32,-0.312'f32)*stretch(0.007'f32,0.007'f32,0.007'f32))
    art.wing(parent,s,side)
  for i in 0..11:
    let q = i.float32/5.5'f32-1
    let pl = Pinion(root:vec3(q*0.037'f32,0.014'f32,0.104'f32),
      tip:vec3((0.084'f32+fan*0.132'f32)*q,-0.025'f32-0.014'f32*q*q,0.464'f32-0.077'f32*q*q+0.009*sin(i.float32*19.8)),
      width:vec3(0.042'f32,0,-0.009'f32*q),arch:0.021'f32)
    art.plume(parent,"tail" & $i,pl,vec3(0.093'f32,0.056'f32,0.032'f32)*(1-0.31'f32*abs(q)))

func bankedFlight*(position,velocity,acceleration:Vec3,incidence=0.07'f32):Pose =
  ## Raptor mount in metres, seconds and radians. Align -Z with the path,
  ## then lean into the turn using lateral acceleration and apparent weight.
  let speed=length(velocity)
  let side=cross(velocity,vec3(0,1,0))
  if not (isFinite(position) and isFinite(velocity) and isFinite(acceleration) and
          isFinite(incidence) and speed>0 and length(side)>0.0001):
    raise newException(ValueError,"Expected finite flight data and a horizontal heading")
  let right=unit(side)
  let up=cross(right,velocity*(1/speed))
  let lift=acceleration+vec3(0,9.81,0)
  if dot(lift,up)<=0:raise newException(ValueError,"Expected positive lift")
  let heading= -arctan2(velocity[0],-velocity[2])
  let climb=arctan2(velocity[1],length(side))
  let bank= -arctan2(dot(lift,right),dot(lift,up))
  moveBy(position[0],position[1],position[2])*yaw(radians(heading))*
    pitch(radians(climb))*roll(radians(bank))*pitch(radians(incidence))
