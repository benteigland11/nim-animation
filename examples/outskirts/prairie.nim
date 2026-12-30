import sculpt/[compose,clearance,contacts]
import sculpt/[rounddance,finalrender,casting,facelight]
import ./[eden,womenswear,invitation,meadowtake]
from world/basin_world import addOliveBronzeTree
import std/[os,strutils,json]


let summer=getEnv("DUET")=="waltz" and getEnv("MEADOW_SUMMER")=="1"
let steps=roundDance(1.44,0.86,10'f32/24,18,13,6,sustained=summer)
let daylight=summer or (getEnv("DUET")=="waltz" and getEnv("MEADOW_DAYLIGHT")=="1")
# Same contact material and actor mass for the field and the floor study.
const footing=driveSettings(mass=60).withGroundReaction(friction=0.70)
# Eden's face has a dense freckle field. Carry more pigment variation
# onto the sunlit shoulders than on the default cast.
bodySkinProgram edenBody,DermisProfile(pigment:1.65,vessels:1.24,relief:1.36,oil:0.94,depth:1)
proc castEden(last:Tick,partner:bool):Fitting =
  const sample=Woman.miraSen
  var form=forms[sample]
  form.style.grade=form.style.grade.withBustResponse(responses[sample])
  var actor=walkingModel(edenReed(EdenCut.sleek,parseInt(getEnv("HAIRS","16500"))).withFaceDetail(2),form,vec3(0.51,0.279,0.192),
    bodyProgram=(if getEnv("CONTROL_SKIN")=="1":nil else:edenBody))
  if daylight and getEnv("CONTROL_SKIN")!="1":
    const sunSkin=DermisProfile(pigment:1.35,vessels:1.12,relief:1.09,oil:0.84,depth:1.11)
    actor=actor.withSkinProfile(sunSkin)
  let style=form.style
  let phrase=steps
  let flowing=summer
  func motion(t:Tick):WalkBeat=
    result=phrase.danceBeat(style,t)
    if partner:
      # Gather the inside arm just before passing the open hand. Her step
      # and support stay on the solo path. The wrist trails the elbow.
      let s=t.int64.float32/48000
      if flowing:
        result.stance.arms[1].outward-=0.31*beat(3.92,4.43,4.54,5.03,s)
        result.stance.arms[1].carry-=0.35*beat(3.99,4.50,4.59,5.13,s)
      else:
        result.stance.arms[1].outward-=0.32*beat(4.04,4.48,4.57,4.75,s)
        result.stance.arms[1].carry-=0.36*beat(4.10,4.52,4.60,4.75,s)
  func look(t:Tick,w:WalkBeat):ActingPose =
    let s=t.int64.float32/48000
    let rise=ease(3,4.2,s)-ease(4.25,5.15,s)+ease(5,6.6,s)-ease(6.8,8.2,s)
    let mark=worldPoint(0.57*sin(1.38*s+0.4),0.55*rise-0.14,1)
    let face=expression(smile=0.40+0.24*sin(2*s),blink=blinkAt(s,2.2,0.15)+blinkAt(s,5.55,0.16))
    shiftFocus(mark,mark,0).directLook(actor.face.role,t,face,Reaction(breath:0.42+0.26*sin(2*s)),
      bank=w.stance.bank*0.82,pitchOffset=0.035-0.19*rise,yawOffset=w.stance.turn)
  stderr.writeLine "Preparing the dance"
  let control=getEnv("CONTROL_STEPS")=="1"
  let dance=actor.performModel(motion,last,look,if control:DriveSettings() else:footing)
  if getEnv("DANCE_TRACE")!="":
    # Rehearse in world space after the motors and ground response. Keep
    # the two wrists separate so a fast release can't hide in an average.
    let trace=open(getEnv("DANCE_TRACE"),fmWrite)
    trace.writeLine "frame,hip_x,hip_y,hip_z,right_x,right_y,right_z,left_x,left_y,left_z"
    for n in 0..<240:
      let t=Tick(n*2000)
      let beat=dance.human.motion(t)
      let bones=dance.human.body.bonesAt(t)
      trace.write n
      for joint in [beat.gait.pelvis,bones.arm[0][2],bones.arm[1][2]]:
        let p=apply(beat.placement,Point[Local](joint)).rawVec3
        trace.write ",",p[0],",",p[1],",",p[2]
      trace.writeLine ""
    trace.close()
    if paramCount()==0:quit(0)
  if not control and getEnv("FORCE_TRACE")!="":
    let trace=open(getEnv("FORCE_TRACE"),fmWrite)
    defer:trace.close()
    trace.writeLine "tick,right_x_N,right_y_N,right_z_N,left_x_N,left_y_N,left_z_N,hip_x_mm,hip_y_mm,hip_z_mm,reach_stop"
    for n in 0..int(last.int64 div 100):
      let t=Tick(n*100)
      let frame=dance.human.skeleton.motorFrame(t)
      let force=frame.groundForces
      let beat=dance.human.motion(t)
      let delta=apply(beat.placement,Direction[Local](beat.gait.pelvis-motion(t).gait.pelvis)).rawVec3*1000
      trace.writeLine t.int64,",",force[0][0],",",force[0][1],",",force[0][2],",",
        force[1][0],",",force[1][1],",",force[1][2],",",delta[0],",",delta[1],",",delta[2],",",frame.reachStop.int
  stderr.writeLine "Fitting the dress"
  const dancingSkirt=skirt:
    drop 615
    flare 207
    pleats 14
    depth 15
    cloth suiting(vec3(0.89,0.317,0.022),weight=0.65,flex=1.56)
  let dress=SummerStyle.marigold.summerLook
  dance.fitOutfit(dress.topOutfit.dayDress(dancingSkirt).cutTop(dress.upperPattern),sceneInertia=true)

from sculpt/surface import fbm3, valueNoise3, smoothstep, ridged3
from sculpt/motion import scatter, draw, variation

const sunDir=unit(vec3(-0.60,0.247,-1))
func hill(x,z:float32):float32 =
  let d=sqrt(x*x+z*z)
  if d<2.3:return 0
  let p=vec3(x,0,z)
  let shoulder=fbm3(p*0.084,5,82)
  let folds=0.55*sin(x*0.24+z*0.17+shoulder)+0.61*cos(z*0.28-x*0.11)+0.89*shoulder
  let ridge=ridged3(p*0.035,6,122)+0.52*fbm3(p*0.031,6,197)
  let basin=smoothstep(3,16,d)*(1-0.96*smoothstep(0,3,z)*(1-smoothstep(13,23,d)))
  let distant=smoothstep(18,100,d)*(3.2+8.1*ridge)
  basin*(folds+0.69)+distant+smoothstep(2.3,5,d)*fbm3(p*1.58,4,91)*0.056

func pasture(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.position.rawVec3
  let d=length(q)
  let tint=clamp(0.48+0.68*fbm3(q*0.35,5,137)+0.33*valueNoise3(q*5.9,7),0'f32,1'f32)
  let haze=1-exp(-0.021*max(d-6,0'f32))
  let field=vec3(0.026,0.081,0.022)+vec3(0.18,0.21,0.042)*tint
  s.dye=field*(1-haze)+vec3(0.21,0.29,0.305)*haze
  s.emission=s.emission+vec3(0.37,0.32,0.27)*haze

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let ray=d.rawVec3
  let h=max(0'f32,ray[1])
  let haze=exp(-5.4*h)
  let light=max(0'f32,dot(ray,sunDir))
  let drift=t.int64.float32/9000000
  let clouds=fbm3(vec3(ray[0]+drift,0,ray[2])*(1.24/(0.1+h)),6,377)
  let cloud=smoothstep(-0.08,0.58,clouds)
  let clear=vec3(0.093,0.31,0.59)+vec3(1.18,0.73,0.36)*haze
  clear*(1-cloud)+vec3(1.46,1.26,1.08)*cloud+
    vec3(1.0,0.54,0.21)*(2.0*pow(light,12)+7*pow(light,150))

let waltz=getEnv("DUET")=="waltz"
let quiet=waltz or getEnv("DUET")=="quiet"
let duet=quiet or getEnv("DUET")=="1"
proc meadow():Sculpture =
  # The seat is occupied for the whole take. Cache a crushed patch in
  # its own frame, using the same fitted legs and sole marks as the cast.
  let sitting=if duet:invitationBeat(Tick(0)) else:WalkBeat()
  let local=if duet:inverse(sitting.placement).value else:moveBy(0,0,0)
  func cover(p:Vec3):tuple[growth,pressure:float32] =
    if not sitting.seated:return
    let q=apply(local,Point[Local](p)).rawVec3
    let radial=length(vec3(q[0],0,q[2]-0.28))
    if radial>0.87:return
    result.growth=ease(0.87,0.41,radial)
    func distance(a,b:Vec3):float32 =
      let dir=vec3(b[0]-a[0],0,b[2]-a[2])
      let delta=vec3(q[0]-a[0],0,q[2]-a[2])
      length(delta-dir*clamp(dot(delta,dir)/max(dot(dir,dir),1e-6'f32),0'f32,1'f32))
    var gap=distance(sitting.gait.legs[0].hip,sitting.gait.legs[1].hip)-0.111
    for i,leg in sitting.gait.legs:
      let shoe=leg.footMount(i==1)
      let heel=apply(shoe,localPoint(0,0,-heelReach)).rawVec3
      let toe=apply(shoe,localPoint(0,0,toeReach)).rawVec3
      gap=min(gap,distance(heel,toe)-0.052)
      gap=min(gap,distance(leg.hip,leg.hip*0.53+leg.knee*0.47)-0.067)
    result.pressure=ease(0.058,-0.012,gap)
  let ground=patch(348,348,proc(u,v:float32):Point[Local]=
    let x=2*u-1
    let z=1-2*v
    let a=x*(7+136*x*x)
    let b=z*(7+136*z*z)
    localPoint(a,hill(a,b)-0.003,b))
  result.put(root(),"hills",ground,enamel(vec3(0.2,0.32,0.05),0,0.88).coated(shader=pasture))
  # A ragged glade grades into tussocks. No planting rule follows the dance path.
  var growth:array[9,Mesh]
  for m in growth.mitems:m=Mesh()
  proc petal(m:Mesh,a,b,c:Vec3) =
    let base=m.vertices.len.int32
    let n=Normal[Local](unit(vec3((b[2]-a[2])*27,1,(a[0]-b[0])*27)))
    for v in [a,b,c]:
      m.vertices.add Point[Local](v)
      m.normals.add n
      m.uv.add [0'f32,0'f32]
    m.triangles.add [base,base+1,base+2]
  var tuftIndex= -1
  for tuft in scatter((if duet:32500 else:30500),381):
    inc tuftIndex
    let a=tuft.draw(1)*Turn
    let r0=0.21+tuft.draw(0)*16.5
    let extra=tuftIndex>=30500
    let centre=if extra:treeMark(0,0,0.28).rawVec3 else:vec3(0,0,0)
    let spread=if extra:0.88*sqrt(tuft.draw(0)) else:r0
    let x=centre[0]+spread*sin(a)
    let z=centre[2]+spread*cos(a)
    let r=if extra:sqrt(x*x+z*z) else:r0
    if extra and (r<0.28 or tuft.draw(51)>ease(0.88,0.61,spread)):continue
    let patch=fbm3(vec3(x,0,z)*0.89,4,32)
    let drift=fbm3(vec3(x*0.56,0.7,z*0.44),4,224)
    let wild=smoothstep(0.95,4.55,r+1.18*drift+0.55*patch)
    let feather=1-smoothstep(8.2,16.65,r+1.7*drift)
    if tuft.draw(48)>feather:continue
    let bed=cover(vec3(x,0,z))
    let height=(0.092+0.137*bed.growth+0.056*patch+(0.242+0.16*patch)*wild)*
      tuft.draw(2,0.48,1.49)*(0.45+0.55*feather)
    let stem=vec3(x,hill(x,z)-0.008,z)
    let hue=clamp(int(1.8+1.86*valueNoise3(stem*1.12,1)+tuft.draw(3,-1.13,1.13)),0,3)
    for i in 0..4:
      let j=uint32(5*i+5)
      let axis=tuft.draw(j)*Turn
      let blade=vec3(cos(axis),0,sin(axis))
      let p=stem+blade*tuft.draw(j+1,0,0.092)
      let side=vec3(-blade[2],0,blade[0])*(0.005+0.005*wild)
      let contact=if bed.growth>0:cover(p).pressure else:0'f32
      let tip=p+(vec3(0.25,1-0.96*contact,0.1)+blade*(0.48+0.32*contact))*(height*tuft.draw(j+2,0.46,1))
      let mid=p*0.46+tip*0.54+vec3(0,0.10*height,0)-blade*(0.056*height)
      let edge=side*0.64
      petal(growth[hue],p-side,p+side,mid-edge)
      petal(growth[hue],p+side,mid+edge,mid-edge)
      petal(growth[hue],mid-edge,mid+edge,tip)
    if bed.pressure>0.02:continue
    if tuft.draw(40)<(0.015+0.18*wild+0.13*patch)*feather:
      let head=stem+vec3(0.11,height*1.38,0.08)
      let tip=head+vec3(0.045,0.093,0.025)
      let dx=vec3(0.0018,0,0)
      petal(growth[2],stem-dx,stem+dx,head)
      for i in 0..7:
        let off=vec3(0.015*cos(2.4*i.float32),0.025,0.015*sin(2.4*i.float32))
        let q=head+(tip-head)*(i.float32*0.125)
        petal(growth[7+i mod 2],q-dx,q+dx,q+off)
    if tuft.draw(43)<(0.014+0.052*wild+0.036*patch)*feather:
      let flower=stem+vec3(0.04,height+0.05,0)
      let dx=vec3(0.004,0,0)
      petal(growth[1],stem-dx,stem+dx,flower)
      let col=if tuft.draw(46)<0.7:4 elif tuft.draw(47)<0.5:5 else:6
      for i in 0..5:
        let b=i.float32*Turn/6
        let v=vec3(sin(b),0.35,cos(b))*tuft.draw(44,0.014,0.032)
        let w=vec3(v[2],0,-v[0])*0.43
        petal(growth[col],flower,flower+v+w,flower+v-w)
  for i,c in [vec3(0.035,0.136,0.025),vec3(0.112,0.27,0.030),
      vec3(0.204,0.39,0.053),vec3(0.39,0.48,0.074),vec3(0.97,0.92,0.72),
      vec3(0.95,0.52,0.05),vec3(0.53,0.21,0.63),vec3(0.56,0.44,0.14),vec3(0.74,0.62,0.35)]:
    result.put(root(),"wild" & $i,growth[i],enamel(c,0,0.87).backlit(0.42))

# Rehearse the same take without grass occluding toe and heel contact.
let footStudy=getEnv("STUDY")=="feet"
let field=if footStudy:Sculpture() else:meadow()
# Bend entire stalks with a single continuous wind field. Cache rest
# heights so adjacent triangles stay welded as their shared tips move.
let roots=block:
  var heights:seq[seq[float32]]
  for p in field.pieces:
    var rest:seq[float32]
    if p.id.string.startsWith("/wild"):
      for pt in p.mesh.vertices:
        let a=pt.rawVec3
        rest.add max(0'f32,a[1]-hill(a[0],a[2]))
    heights.add rest
  heights
func gustAt(v:Vec3,seconds:float32):float32 =
  0.12*sin(2.8*v[0]+v[2]-2.75*seconds)+0.09*sin(v[0]-2.6*v[2]-4*seconds)

proc prairieAir(t:Tick,at:Point[World]):Vec3 =
  # Grass bends about its resting lean. At head height the same ripples
  # modulate the prevailing wind in metres per second.
  let speed=1.72'f32+7.6'f32*gustAt(at.rawVec3,t.int64.float32/48000)
  vec3(speed,0,0.305*speed)

proc ripple(art:var Sculpture,t:Tick) =
  let seconds=t.int64.float32/48000
  for n,p in field.pieces:
    art.pieces.add p
    if not p.id.string.startsWith("/wild"):continue
    let m=Mesh()
    m[]=p.mesh[]
    for i,pt in p.mesh.vertices:
      let v=pt.rawVec3
      let gust=gustAt(v,seconds)
      let h=roots[n][i]
      m.vertices[i]=Point[Local](v+vec3(h*h*gust*2,0,h*h*gust*0.61))
    art.pieces[^1].mesh=m
let landscape=getEnv("EMPTY")=="1"
let edenFit=if landscape:nil else:castEden(sec(10.1),duet)
func wide(t:Tick):Point[World]=
  let s=t.int64.float32/48000
  pt(3.1-1.42*s,0.68+0.42*s,12.6-0.88*s)
let detail=getEnv("STUDY")=="1"
proc follow(t:Tick):Point[World]=
  if footStudy:
    let c=steps.centreAt(t)
    return pt(2.39*c[0],0.34,2.39*c[2])
  if detail:
    let c=steps.centreAt(t)
    return pt(c[0]-0.94,1.45,c[2]+1.18)
  let s=t.int64.float32/48000
  let a= -1.36+0.79*(s-2.75)
  pt(5.6*sin(a),1.04+0.20*cos(s*1.9),5.6*cos(a))
proc mark(t:Tick):Point[World]=
  let c=steps.centreAt(t)
  if footStudy:return pt(c[0],0.33,c[2])
  if detail:return pt(c[0],1.36,c[2])
  pt(c[0]*0.88,1.0,c[2]*0.88)
func finalEye(t:Tick):Point[World]=
  let s=t.int64.float32/48000-5.25
  pt(0.37-0.46*s+3.36*ease(2.0,4.92,s),0.79+0.18*sin(1.52*s)+1.36*ease(2.4,5,s),5.37-0.51*s+0.38*s*s)
proc finalMark(t:Tick):Point[World]=
  let s=t.int64.float32/48000
  let c=steps.centreAt(t)
  let back=ease(7.2,10,s)
  pt(c[0]*(0.91-0.64*back),1.04+1.41*back,c[2]*(0.92-0.8*back))

let guest=if duet:watchDance(steps,sec(10.1),quiet,daylight,summer) else:nil
func watchEye(t:Tick):Point[World]=
  let u=t.int64.float32/48000-1.75
  treeMark(-1.07+0.19*u,1.02,1.43-0.08*u)
func offerEye(t:Tick):Point[World]=
  let u=t.int64.float32/48000-3.25
  treeMark(3.96-0.44*u,0.93+0.075*u,1.35+0.57*u)
func passEye(t:Tick):Point[World]=
  let u=t.int64.float32/48000-4.75
  treeMark(-2.57-0.3*u,0.73,1.56+0.33*u)
func laughEye(t:Tick):Point[World]=
  let u=t.int64.float32/48000-5.75
  treeMark(0.79+0.12*u,1.13,1.52-0.06*u)
func awayEye(t:Tick):Point[World]=
  let u=t.int64.float32/48000-7.25
  pt(-4.08-0.79*u,1.25+0.86*u,4.75+0.93*u)

proc placeCast(art:var Sculpture,t:Tick) =
  let wind:HairWindField=if daylight:prairieAir else:nil
  for (name,model) in [("eden",edenFit),("guest",guest)]:
    if model==nil:continue
    art.addModel(root().child(name,model.walk.human.motion(t).placement),model,t,wind)

if getEnv("CHECK_PASS")=="1":
  if guest==nil or edenFit==nil:quit "Expected DUET=1 with both actors"
  proc assembly(id:string):string =
    if id.startsWith("/eden/"):return "eden"
    if id.startsWith("/guest/"):return "guest"
  var closest=Inf.float32
  var frame=0
  var failures=0
  # Rehearse the crossing first, then the lead-in and withdrawal.
  for index in 0..66:
    let f=72+(index+36) mod 67
    var art:Sculpture
    art.placeCast(Tick(f*2000))
    for hit in art.assemblyCrossings(assembly):
      echo "Overlap ",f," ",hit
      inc failures
    for i in 0..1:
      let gap=float32(art.surfaceGap("/guest/hand0/flesh","/eden/hand" & $i & "/flesh"))
      if i==1 and f in 108..115:echo "Frame ",f," hands ",gap*1000," mm"
      if gap<closest:
        closest=gap
        frame=f
  echo "Closest offered hand to either of Eden's hands ",1000*closest," mm at ",frame
  doAssert failures==0
  quit(0)

proc landscapeAt(ex:var Exposure,t:Tick) =
  ex.light.illuminate(sunlight(Direction[World](sunDir),vec3(8.8,5.72,2.93),degrees(1.45)),sky,1)
  ex.light.film=fmAgXPunchy
  ex.light.exposure=1.15
  ex.light.bloom=0.015
  ex.light.halation=0.024
  ex.light.vignette=0.25
  if footStudy:
    ex.art.put(root(),"floor",blockMesh(vec3(80,0.1,80)),
      enamel(vec3(0.21,0.24,0.255),0,0.89),moveBy(0,-0.05,0))
  else:
    ex.art.ripple(t)
    if summer:
      ex.art.addOliveBronzeTree(root().child("oak",stretch(1.42,1,1.34)),481,0.70,t,limbs=16,spreading=true)
      return
    let first=ex.art.pieces.len
    ex.art.addOliveBronzeTree(root().child("oak",stretch(1.42,1,1.34)),481,0.70,t,limbs=59,closeBark=true)
    for i in first..<ex.art.pieces.len:
      if "/spray" in ex.art.pieces[i].id.string:
        let v=variation(208,i).draw(0)
        let size=0.49+0.24*v
        ex.art.pieces[i].toWorld=compose(ex.art.pieces[i].toWorld,stretch(size,size,size))
        ex.art.pieces[i].finish=enamel(vec3(0.039,0.127,0.021)+vec3(0.15,0.21,0.014)*v,0,0.79).backlit(0.36)
const waltzLens=27.8'f32
proc facesAt(t:Tick):array[2,FaceMark] =
  [edenFit.walk.faceMark(t),guest.walk.faceMark(t)]

proc daylightPlan():FaceLighting =
  # Meter the offer once. Neither the passing dancer nor a shutter seek
  # should cause the fill to follow a head or flicker.
  proc view(t:Tick):Exposure =
    let eye=waltzEye(t)
    let aim=waltzMark(t)
    result=composeShot(t,eye,aim)
    result.photograph(lens(waltzLens,18,2.65),metres(length((aim-eye).rawVec3)))
  const at=Tick(104*2000)
  var probe=view(at)
  probe.landscapeAt(at)
  var views:seq[Camera]
  for i in 0..240:views.add view(Tick(i*2000)).art.camera
  result=probe.planFaceLight(facesAt(at),key=0.50,ratio=3.6,lenses=views)
  stderr.writeLine "Daylight readings ",result.before," lamps ",result.lamps.len

let fill=if daylight and not landscape:daylightPlan() else:FaceLighting()
template dressPrairie(ex,ctx:untyped) =
  ex.landscapeAt(ctx.tick)
  if not landscape:
    ex.art.placeCast(ctx.tick)
    if daylight:ex.addFaceLight(fill,facesAt(ctx.tick))
if quiet and getEnv("MEADOW_SOUND")!="":
  writeFile(getEnv("MEADOW_SOUND"),$edenFit.meadowSound(waltz))
  if paramCount()==0:quit(0)

# A fixed audition lens for the seated role. It never enters the moving edit.
let scene=if waltz and getEnv("STUDY")=="guest":
  composeScene("Meadow Waltz portrait"):
    cameras:
      cut "Under the oak",at=sec(0),eye=treeMark(0.51,1.105,1.44),aim=treeMark(0.035,0.861,0.035),mm=66,fstop=5.6
    layer:
      dressPrairie(ex,ctx)
elif waltz:
  composeScene("Meadow Waltz"):
    cameras:
      cut "Around the oak",at=sec(0),eye=waltzEye,aim=waltzMark,mm=waltzLens,fstop=2.65
    layer:
      dressPrairie(ex,ctx)
elif quiet:
  composeScene("May I? In passing"):
    cameras:
      cut "Across the grass",at=sec(0),eye=driftEye,aim=driftMark,mm=27.8,fstop=2.65
      cut "A private smile",at=reverseAt,eye=returnEye,aim=returnMark,mm=42,fstop=3.25
    layer:
      dressPrairie(ex,ctx)
elif duet:
  composeScene("May I?"):
    cameras:
      cut "Around the oak",at=sec(0),eye=( -3.7,1.26,8.65),aim=(0.0,1.60,0.0),mm=31,fstop=4.0
      cut "Watching",at=sec(1.75),eye=watchEye,aim=treeMark(-0.085,0.815,0),mm=43,fstop=3.5
      cut "Invitation",at=sec(3.25),eye=offerEye,aim=treeMark(-0.11,0.835,0.39),mm=32,fstop=4.5
      cut "Out of reach",at=sec(4.75),eye=passEye,aim=treeMark(0.06,0.854,0.47),mm=31,fstop=4.2
      cut "Laughter",at=sec(5.75),eye=laughEye,aim=treeMark(0.052,0.877,0.035),mm=54,fstop=3.4
      cut "Still dancing",at=sec(7.25),eye=awayEye,aim=(-0.32,1.09,0.44),mm=34,fstop=3.0
    layer:
      dressPrairie(ex,ctx)
else:
  composeScene("Marigold"):
    cameras:
      cut "The hill", at=sec(0),eye=wide,aim=(0.0,2.46,0.0),mm=30,fstop=2.4
      cut "Reach",at=sec(2.75),eye=follow,aim=mark,mm=(if footStudy:39 elif detail:61 else:35),fstop=(if footStudy:8.0 elif detail:5.6 else:1.55)
      cut "Unwind",at=sec(5.25),eye=finalEye,aim=finalMark,mm=32,fstop=1.8
    layer:
      dressPrairie(ex,ctx)
let report=scene.verify()
doAssert report.ok,report.summary
stderr.writeLine report.summary
stderr.writeLine scene.compileAudio(sec(10)).audioSummary()
let width=getEnv("WIDTH","1600").parseInt
let height=width*9 div 20
let samples=getEnv("SPP","4").parseInt
let dir=paramStr(1)
var movie=scene.stage.compileEdit()
if waltz and getEnv("MEADOW_PREROLL")!="":
  # Start a recovery pass in a separate directory, before the first
  # missing frame. Only the filter history changes, never the clock or lens.
  let first=getEnv("MEADOW_PREROLL").parseInt
  if first<=0 or first>=240 or paramStr(2).parseInt!=first:
    quit "Start the recovery pass at the requested preroll frame"
  let at=Tick(first*2000)
  let view=movie.compositionAt(at)
  movie=edit(view,cut(Beat(name:"preroll",tick:at),view))
let preset=take(width div 2,samples,8,height=height div 2).finalRender
when defined(animWithGl):
  let device=getEnv("SCULPT_GPU","7900 XTX")
  if getEnv("FILM")=="preview":
    movie.renderGpuFinal(dir,paramStr(2).parseInt,paramStr(3).parseInt,device,preset.nativeDelivery(samples),resume=true)
  elif getEnv("FILM")=="1":
    movie.renderGpuFinal(dir,paramStr(2).parseInt,paramStr(3).parseInt,device,preset,uncertainty=true,resume=true)
  else:
    var frames:seq[int]
    for i in 2..paramCount():frames.add paramStr(i).parseInt
    scene.renderGpuStills(dir,frames,device,width div 2,height div 2,samples)
else:
  createDir(dir)
  for i in 2..paramCount():
    let f=paramStr(i).parseInt
    discard scene.renderFrame(f,preset.nativeDelivery(samples).settings,dir/align($f,4,'0'))
