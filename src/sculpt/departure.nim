## Included by procession. Map the periodic gait into the same, stationary
## actor space as a standing performance. Both garment and shoe see travel.
from ../../cg/modeling_stride_entry_nim/src/stride_entry_lib import strideEntry, Footprint

func departBeat*(style:WalkStyle,start:WalkBeat,first:int,distance:float32):WalkBeat =
  ## Absolute forward travel clock in stage metres. Start with two grounded
  ## flat soles. The first walking step is shorter than a full stride.
  if first notin 0..1 or not (distance>=0 and isFinite(distance)) or style.scale<=0:
    raise newException(ValueError,"Invalid departure")
  var feet:array[2,Footprint]
  for i,leg in start.gait.legs:
    if not leg.planted or abs(leg.ankle[1]-ankleHeight)>1e-6 or abs(leg.pitch)>1e-6:
      raise newException(ValueError,"Departure needs two flat soles")
    feet[i]=[leg.ankle[0].float64,leg.ankle[2].float64]
  if distance==0:return start
  var phaseStyle=style
  phaseStyle.offset=0.4+first.float32
  result=phaseStyle.walkBeat(distance)
  result.placement=start.placement
  let track=style.shoe.shoeTrack(style.manner.shape)
  let step=max(0.30'f32,style.step*(1-style.manner.shorten))
  let phase=max(0'f32,result.gait.phase/(0.5*Turn)-phaseStyle.offset)
  var sweeps:array[2,float64]
  for i in 0..1:
    let launch=if i==first:0.2'f32 else:1.2'f32
    sweeps[i]=style.balance.footSweep(clamp((phase-launch)/0.8,0'f32,1'f32))
  let entry=strideEntry(feet,first,step,track.width,track.lead,phase,sweeps)
  let origin=vec3(entry.origin[0].float32,0,entry.origin[1].float32+distance/style.scale)
  let root=origin+vec3(0,0,entry.rootOffset.float32)
  let blend=entry.blend.float32
  result.gait.phase=start.gait.phase+(result.gait.phase-start.gait.phase)*blend
  template mix(a,b,w:untyped):untyped=a+(b-a)*w
  template blendFields(a,b:untyped) =
    for name,old,current in fieldPairs(a,b):
      when current is float32:current=mix(old,current,blend)
  blendFields(start.stance,result.stance)
  for i in 0..1:
    blendFields(start.stance.arms[i],result.stance.arms[i])
    blendFields(start.stance.shoulders[i],result.stance.shoulders[i])
  result.hang=mix(start.hang,result.hang,blend)
  result.chin=mix(start.chin,result.chin,blend)
  # Preserve the initial velocity of a standing root. Remove periodic
  # sway and surge at entry without moving either support anchor.
  let pelvis=start.gait.pelvis
  let localPelvis=result.gait.pelvis
  let goal=localPelvis+root
  let z=step*phase+entry.rootOffset.float32-step*track.lead
  let initial=pelvis+vec3(0,0,z)
  result.gait.pelvis=mix(initial,goal,blend)
  let delta=mix(start.lift-pelvis,result.lift-localPelvis,blend)
  result.gait.twist=mix(start.gait.twist,result.gait.twist,blend)
  result.gait.tilt=mix(start.gait.tilt,result.gait.tilt,blend)
  let transfer=ease(0,0.2,phase)
  var adjust=0'f32
  for i,leg in result.gait.legs.mpairs:
    let old=start.gait.legs[i]
    let side=i.float32*2-1
    let hip=mix(old.hip-pelvis,leg.hip-localPelvis,blend)
    leg.hip=result.gait.pelvis+unit(hip)*0.089
    if phase<0.2:
      let share=if i==first:0'f32 else:1'f32
      leg.support=mix(old.support,share,transfer)
    let offset=entry.correction[i]
    leg.ankle=leg.ankle+origin+vec3(offset[0].float32,0,offset[1].float32)
    # The first stance starts flat, with no incoming heel strike.
    if i!=first and phase<0.24:
      leg.ankle=old.ankle
      leg.pitch=0
      leg.heelDown=true
      leg.toeDown=true
      leg.planted=true
    elif i==first and phase<0.63:
      # Reduce the first push-off while keeping the true toe pivot.
      let angle=leg.pitch
      let roll=angle*ease(0,0.63,phase)
      func lever(a:float32):Vec3 =
        let forward=toeReach*(1-cos(a))+ankleHeight*sin(a)
        vec3(side*forward*sin(footSplay),ankleHeight*cos(a)+toeReach*sin(a),forward*cos(footSplay))
      leg.ankle=leg.ankle+lever(roll)-lever(angle)
      leg.pitch=roll
    let d=leg.ankle-leg.hip
    let reach=style.thigh+style.shin
    let reserve=0.008+0.010*ease(1.9,0.75,phase)
    let ceiling=sqrt(max(0'f32,reach*reach-d[0]*d[0]-d[2]*d[2]))+d[1]-reserve
    let overlap=max(0'f32,0.012-abs(adjust-ceiling))
    adjust=min(adjust,ceiling)-overlap*overlap/0.048
  result.gait.pelvis[1]+=adjust
  result.lift=result.gait.pelvis+delta
  for i,leg in result.gait.legs.mpairs:
    leg.hip[1]+=adjust
    let old=start.gait.legs[i]
    let side=2*i.float32-1
    let aim=mix(vec3(0.13*side+0.45*(old.ankle[0]-old.hip[0]),0,1),
                vec3(0.034*side,0,1),blend)
    leg.solveKnee(style.thigh,style.shin,aim)
