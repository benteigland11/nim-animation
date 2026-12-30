## Included by coiffure.nim. Each curve owns a stable root, calibre and
## pigment. Physical distances are metres in the wearer's crown frame.
fibreType lockFibre, fibreGauge(42,218,0.27,0.26)

func lockShade*(p:ShadingPoint,s:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
  let id=p.varying[0]
  let f=p.varying[1]
  let tone=p.varying[2]
  var colour=s.dye*(0.68+0.64*id)
  if tone>0:
    let tint=if tone>=3:vec3(0.44,0.43,0.40)
             elif tone>=2:vec3(0.39,0.203,0.076)
             else:vec3(0.22,0.084,0.035)
    colour=lerp(colour,tint,(0.45+0.39*id)*ease(0.02,0.52,f))
  elif tone<0:
    colour=lerp(colour,vec3(0.50,0.50,0.49),0.43+0.54*id)
  s.dye=colour*(0.68+0.38*ease(0,0.64,f))
  s.roughness=0.28+0.13*id+0.05*f
  s.coat=0.31+0.19*(1-id)
  s.sheen=0.23

func rootEdge(plan:HairPlan,a:float32):float32 =
  if plan.cut==taperCut:
    let h=abs(a)
    let temple=ease(0.51,1.19,h)
    let front=0.84-0.104*ease(0.13,0.76,h)+0.023*cos(a*9)+0.009*sin(a*23)
    let side=1.21+0.46*ease(1.02,1.24,h)-0.33*ease(1.26,1.56,h)+0.86*ease(1.65,2.51,h)
    let indent=(0.21+0.19*ease(0.09,0.72,h))*ease(1.30,0.59,h)
    return lerp(front,side,temple)-plan.recession*indent+0.009*sin(35*a+1.1)
  let full=0.5*hairline(a,pulledBack)+0.25*(hairline(a-0.08,pulledBack)+hairline(a+0.08,pulledBack))
  lerp(full,hairline(a,receding),plan.recession)

func splitPoint(plan:HairPlan):float32 =
  case plan.part
  of HairPart.center:0'f32
  of HairPart.left: -0.027'f32
  of HairPart.right:0.027'f32

proc fineHairline*(head:Mesh,plan:HairPlan,count=1050):Mesh =
  ## Bind the wisps to the actual part and continuously receding hairline.
  plan.validateHair()
  let scalp=fitScalp(head,pulledBack,plan.cut==taperCut)
  let collider:ColliderSdf=proc(p:Vec3):float32 =
    let n=unit(p-scalp.center)
    dot(p-scalp.surface(n,0),n)
  groomBabyHairs(collider,scalp.center,partX=plan.splitPoint,strandCount=count,
    seed=plan.seed xor 523,lengthScale=if plan.cut in {buzzCut,taperCut}:0.19'f32 else:0.54'f32,
    hairline=proc(angle,jitter:float32):Vec3 =
      scalp.surface(radial(angle,plan.rootEdge(angle)+jitter*11),0))

func strandFor(plan:HairPlan,i:Variation,weight:float32,group:Variation):Strand =
  let shade=if i.draw(14)<plan.grey: -1'f32
            elif group.draw(15)+i.draw(15)*0.28>0.99:float32(ord(plan.highlights))
            else:0'f32
  lockFibre(weight,i.draw(10),i.draw(11),shade)

proc cropLocks(s:Scalp,plan:HairPlan,count:int,locks:var seq[Strand]) =
  let texture=ord(plan.texture)
  let length=case plan.cut
    of buzzCut:0.008'f32
    of pixie:0.036'f32
    else:0.039'f32
  for j in 0..<count:
    let g=variation(plan.seed,if plan.cut==buzzCut:j else:j div 6)
    let i=variation(plan.seed xor 679,j)
    let a=g.draw(0,-Turn/2,Turn/2)+i.draw(0,-0.047,0.047)
    let edge=plan.rootEdge(a)
    let t=max(0.001'f32,edge*sqrt(g.draw(1))+i.draw(1,-0.052,0.052))
    let root=radial(a,t)
    let tangent=vec3(cos(a),0,-sin(a))
    let down=cross(root,tangent)
    let fade=ease(edge+0.044,edge-0.05,t)
    let crown=ease(1.56,0.51,t)
    let fly=i.draw(3)<plan.flyaways
    let size=length*(0.31+0.69*crown)*(0.48+0.52*fade)*
      (1+plan.layers*g.draw(2,-0.54,0.39))*i.draw(2,0.83,if fly:1.43 else:1.15)
    let origin=s.surface(root,if plan.cut==buzzCut: -0.0026'f32 else: -0.0010'f32)
    let cycle=g.draw(4,0,Turn)+i.draw(4,-1.0,1.0)
    let magnitude=[0.0004'f32,0.0024,0.0046,0.0027][texture]*min(1'f32,size/0.018)
    let steps=if plan.cut==buzzCut:5 elif texture>=2:21 else:12
    var strand=plan.strandFor(i,fade,g)
    for k in 0..steps:
      let f=k.float32/steps.float32
      let phase=cycle+Turn*f*[0.35'f32,0.86,1.85,3.28][texture]
      let wave=(tangent*cos(phase)+down*sin(phase))*(magnitude*ease(0,0.27,f))
      if plan.cut==pixie:
        let sign=if root[0]*0.081<plan.splitPoint+i.draw(20,-0.009,0.009): -1'f32 else:1'f32
        let aim=vec3(sign*0.86,-0.54+0.65*root[2],-0.42+0.99*root[2])
        let dir=unit(root+aim*(size*f*17))
        let lift=size*(0.34*sin(2.54*f)+0.08*f)-0.0017
        strand.points.add s.surface(dir,lift)+wave
      else:
        strand.points.add origin+root*(size*f)+wave+down*(size*f*f*0.22)
    locks.add strand

# Each entry maps a persistent hank to its lateral lane. After six passes
# every hank is back where it began. The outside hank always passes over.
const lanes = block:
  var path:array[7,array[3,int]]
  path[0]=[-1,0,1]
  for step in 0..<6:
    let side=if step mod 2==0: -1 else:1
    for j,x in path[step]:
      path[step+1][j]=if x==side:0 elif x==0:side else:x
  doAssert path[6]==path[0]
  path

func plaitSection*(hank:range[0..2],pass:float32):Vec3 =
  ## Normalized offset in a braid section. One unit of travel exchanges
  ## two hanks. Negative Z is the outward face of the braid.
  if pass notin 0'f32..24'f32:raise newException(ValueError,"Invalid braid travel")
  let step=int(pass) mod 6
  let u=pass-floor(pass)
  let x=lanes[step][hank]
  let y=lanes[step+1][hank]
  # Hermite slopes match the incoming and outgoing lanes, including
  # the half-turn where the resting hank travels from back to front.
  let v=u*(1-u)
  if x==y:return vec3(x.float32*(1+0.5*v),0,-sin((u-0.5)*Turn/3))
  let f=if x==0:u+0.5*v*u else:u-0.5*v*(1-u)
  let z=sin((if x==0:u else:1-u)*Turn/3)
  vec3(lerp(x.float32,y.float32,f),0,if x==0:z else: -z)

func fuzz(i:Variation,t:float32):float32 =
  # Smooth, strand-specific deviations. Sample the same curve at any LOD.
  let a=i.draw(21,0,Turn)
  sin(a+t*i.draw(22,12,22))+0.39*sin(3*a+t*37)

proc escapedLocks(s:Scalp,plan:HairPlan,count:int,locks:var seq[Strand]) =
  # Short growth lifts away from the comb at the temple and below the ears.
  # Gather into sparse tufts, then let individual ends curl independently.
  for j in 0..<int(count.float32*plan.flyaways*0.55):
    let g=variation(plan.seed xor 91234,j div 8)
    let i=variation(plan.seed xor 36272,j)
    let sign=if g.draw(0)<0.5: -1'f32 else:1'f32
    let nape=g.draw(1)<0.46
    let zone=if nape:g.draw(2,1.98,3.14) else:g.draw(2,0.85,1.30)
    let a=sign*(zone+i.draw(0,-0.035,0.035))
    let t=plan.rootEdge(a)-g.draw(3,0.055,0.23)+i.draw(1,-0.035,0.035)
    let dir=radial(a,t)
    let across=vec3(cos(a),0,-sin(a))*sign
    let root=s.surface(dir,-0.001)
    let size=g.draw(4,0.021,if nape:0.055'f32 else:0.076'f32)*i.draw(3,0.64,1.16)
    let slope=if nape:g.draw(5,-0.48,0.52) else:g.draw(5,-0.27,0.42)
    let phase=g.draw(7,0,Turn)+i.draw(6,-0.36,0.36)
    var strand=plan.strandFor(i,i.draw(7,0.21,0.57),g)
    for k in 0..14:
      let u=k.float32/14
      let curl=sin(phase+6.2*u)-sin(phase)
      let lift=(0.010+0.006*curl)*ease(0,0.48,u)+plan.frizz*0.006*u*i.fuzz(u)
      let sweep=size*(slope*u+0.12*curl+u*u*i.draw(8,-0.14,0.14))
      let skin=s.surface(unit(dir+across*(sweep*10)+vec3(0,-size*u*11,0)),lift-0.001)
      let tip=root+vec3(0,-size*u,0)+dir*lift+across*sweep
      strand.points.add lerp(skin,tip,ease(0.18,0.92,u))
    strand.freeSegments=strand.points.high
    locks.add strand

proc weave(strand:var Strand,plan:HairPlan,hub,offset:Vec3,phase,radius,stray:float32,
           i,g:Variation) =
  let lane=if cos(phase) < -0.5:0 elif cos(phase)>0.5:2 else:1
  let az=i.draw(17,0,Turn)
  let width=radius*(0.013-0.002*plan.clumping)
  let twist=g.draw(19,-0.45,0.45)
  let steps=plan.crossings*9
  let tip=0.051+g.draw(18,-0.019,0.010)+i.draw(18,-0.012,0.008)
  for k in 1..steps+12:
    let u=min(1'f32,k.float32/steps.float32)
    let v=max(0'f32,(k-steps).float32/12)
    let y=0.221*u+tip*v
    let fall=vec3(0.006*sin(15*y),-y,-0.052*sin(9*y)-0.018*y/0.27)
    # The weave tightens toward the tip. Break up perfectly even spacing
    # with a shared warp so all three bundles still cross together.
    let travel=u-0.14*u*(1-u)+0.003*sin(5*Turn*u)
    let n=plan.crossings.float32*clamp(travel,0'f32,1'f32)
    let centre=plaitSection(lane,n)
    let roll=az+0.43*n+twist*sin(1.4*n)
    let loop=ease(0.09,0,abs(u-i.draw(23,0.06,0.93)))
    let r=width+plan.frizz*0.0026*i.fuzz(2*u+v*0.4)+stray*(0.32*sin(21*u+az)+1.1*loop)
    let taper=(1-0.35*u)*(1-0.55*ease(0.92,1,u))
    let x=(0.013*centre[0]+r*cos(roll))*taper
    let z=(0.008*centre[2]+0.70*r*sin(roll))*taper
    let fan=(offset+vec3(sin(az),0,cos(az))*0.008)*(v*v)
    let p=vec3(x,0,z)+vec3(fan[0],0,fan[2]+fan[1])
    strand.points.add hub+fall+lerp(offset,p,ease(0,0.075,u))

from ../../cg/modeling_coiled_filament_nim/src/coiled_filament_lib import coilSteps

func topWeight(p:BarberProfile,root:Vec3):float32 =
  # Blend up from the occipital bone and behind the ears. The fade
  # travels higher on the temples than it does across the back.
  let height=root[1]-0.22*min(0'f32,root[2])+0.12*max(0'f32,root[2])
  let line=0.11+0.52*p.fade
  ease(line,line+0.52,height)

proc barberLocks(s:Scalp,plan:HairPlan,count:int,locks:var seq[Strand]) =
  let p=plan.profile
  let tex=ord(plan.texture)
  let split=plan.splitPoint/0.081
  let curly=tex>=2
  let whorl=unit(vec3(0.14,1,-0.44))
  let start=variation(plan.seed,0)
  for j in 0..<count:
    let i=variation(plan.seed xor 29741,j)
    # Clusters share density, comb, pitch and curl phase while each
    # follicle still has independent calibre, colour and exit direction.
    # Scatter every fourth follicle separately for the short underlayer.
    let under=j mod 4==0
    let g=if under:variation(plan.seed xor 119,j) else:variation(plan.seed,j div 20)
    # A low-discrepancy pair keeps the crown covered even at proof density.
    # Offset the sequence by the groom seed, never by the frame or budget.
    let index=if under:j div 4 else:j div 20
    let x=index.float64*0.7548776662466927+start.draw(24).float64
    let y=index.float64*0.5698402909980532+start.draw(25).float64
    let az=if under:g.draw(0,-Turn/2,Turn/2) else:((x-floor(x)).float32-0.5)*Turn
    let band=if under:sqrt(g.draw(1)) else:sqrt((y-floor(y)).float32)
    let a=az+i.draw(0,-0.075,0.075)
    let edge=plan.rootEdge(a)
    let t=max(0.002'f32,edge*band+i.draw(1,-0.073,0.092))
    let root=radial(a,t)
    let guide=radial(az,plan.rootEdge(az)*band)
    let top=p.topWeight(root)
    let drawn=if under:0'f32 else:plan.clumping*top
    let direction=unit(lerp(root,guide,drawn))
    let front=ease(0.08,0.69,root[2])
    let rim=ease(edge+0.079,edge-0.14,t)
    let temple=ease(0.57,0.90,abs(root[0]))*ease(-0.53,0.12,root[2])
    let grey=plan.grey+(1-plan.grey)*temple*p.templeGrey
    let silver=i.draw(14)<grey
    let tone=if silver: -1'f32 elif g.draw(15)+i.draw(15)*0.28>0.99:
      ord(plan.highlights).float32 else:0'f32
    let fly=i.draw(8)<plan.flyaways
    let quality=lerp(0.71'f32,1'f32,top)*rim*(if fly:0.53'f32 else:1'f32)
    var strand=lockFibre(quality,i.draw(10),lerp(i.draw(11),g.draw(11),0.38'f32),tone)
    let occiput=ease(-0.30,-0.83,root[2])
    let main=lerp(p.crownMm,p.frontMm,front)*(1-0.34*occiput)
    let lengthMm=lerp(p.guardMm,main,lerp(top,p.topWeight(guide),drawn*0.67))
    let cut=(if under:min(11'f32,lengthMm) else:lengthMm)*0.001*
      (0.39+0.61*rim)*(1+plan.layers*g.draw(2,-0.48,0.34))*
      i.draw(2,0.87,if fly:1.38 else:1.11)
    let partX=split+0.045*sin(8*root[2])+i.draw(7,-0.034,0.034)
    let side=if root[0]<partX: -1'f32 else:1'f32
    let sweep=case p.flow
      of parted:vec3(side*0.87,0,-1.07-0.27*front)
      of sweptBack:vec3(side*0.21,0,-1)
      of brushedForward:vec3(-split+0.14*root[0],0,1)
      of curtains:
        # Part at the crown and let the long front fall diagonally
        # across the temples. Comb the occipital hair down the nape.
        vec3(side*(0.46+0.46*front),-0.19,1.48*ease(-0.32,0.47,root[2])-0.62)
    let swirl=cross(whorl,direction)
    let crown=ease(0.86,0.13,length(root-whorl))
    let across=vec3(cos(a),0,-sin(a))
    let lay=lerp(vec3(0,-1,-0.53),sweep,top*(1-0.91*occiput))+swirl*(p.whorl*6*crown)+
      across*(g.draw(4,-0.42,0.42)*plan.layers+i.draw(4,-0.32,0.32)*(1-plan.clumping))
    let tangent=lay-direction*dot(lay,direction)
    let flow=if length(tangent)>1e-6:unit(tangent) else:across
    let lateral=cross(direction,flow)
    let curtain=p.flow==curtains and not curly
    let tilt=if curly:0.86+0.23*top-0.38*occiput
             elif curtain:0.28+0.14*top+0.20*front
             else:0.44+0.16*top+0.17*front+0.21*occiput
    let gather=(guide-root)*(drawn*0.08/max(0.012'f32,cut))
    let wave=g.draw(3,0,Turn)+i.draw(3,-2.6,2.6)*(1-plan.clumping)
    let turns=cut*[2'f32,15,37,89][tex]*g.draw(9,0.84,1.18)
    let axial=[0.996'f32,0.96,0.58,0.51][tex]
    let steps=max(5,int(ceil(max(cut*230,turns*8))))
    var point=s.surface(root,-min(0.0012'f32,cut*0.21))
    strand.points.add point
    var k=0
    for step in coilSteps(cut,axial,turns,wave,steps):
      let u=(k.float32+0.5)/steps.float32
      let fall=if curtain:0.58*ease(0.10,0.84,u) elif curly:0.35*u else:1.03*u
      let slope=tilt-fall+plan.frizz*0.18*i.fuzz(u)
      let dir=unit(point-s.center)
      let forward=cross(lateral,dir)
      let lead=forward*cos(slope)+dir*sin(slope)
      let rise=dir*cos(slope)-forward*sin(slope)
      let travel=lead*step[2]+lateral*step[0]+rise*step[1]+
        gather*(2*(1-u)*cut/steps.float32)
      point=point+unit(travel)*(cut/steps.float32)
      strand.points.add point
      inc k
    if cut>0.018:strand.freeSegments=steps-1
    locks.add strand

  # The posterior scalp covers a longer arc per degree of azimuth than
  # the forehead. Fill under the occipital ridge with short, downward
  # strokes so a solid scalp proxy never shows through a clipper fade.
  for i in scatter(max(1,count div 2),plan.seed xor 9231):
    let a=i.draw(0,1.74,Turn/2)*(if i.draw(2)<0.5: -1'f32 else:1'f32)
    let edge=plan.rootEdge(a)
    let t=i.draw(1,0.33,edge+0.028)
    let dir=radial(a,t)
    let coverage=ease(1.74,2.26,abs(a))*ease(edge+0.03,edge-0.26,t)
    if i.draw(8)>coverage:continue
    let lateral=vec3(cos(a),0,-sin(a))
    let down=cross(dir,lateral)
    let top=p.topWeight(dir)
    let reach=lerp(min(0.012'f32,p.guardMm*0.001),min(0.021'f32,p.crownMm*0.001),top)
    let size=reach*i.draw(5,0.74,1.13)*(0.46+0.54*coverage)
    let slope=i.draw(6,-0.34,0.34)+p.whorl*top*0.65
    let heading=unit(down+lateral*slope)
    var strand=plan.strandFor(i,0.87*coverage,i)
    for k in 0..6:
      let u=k.float32/6
      let r=unit(dir+heading*(u*size*10))
      let lift=size*(0.19*sin(2.48*u)+0.03*u)-min(0.00068'f32,size*0.1)
      strand.points.add s.surface(r,lift)
    locks.add strand

proc looseLocks(s:Scalp,plan:HairPlan,count:int,locks:var seq[Strand]) =
  let defaultDepth=case plan.cut
    of chinBob:0.213'f32
    of shoulderLength:0.324'f32
    else:0.666'f32
  let cutDepth=if plan.lengthMm>0:plan.lengthMm*0.001 else:defaultDepth
  let tex=ord(plan.texture)
  let amp=[0.0016'f32,0.014,0.012,0.0053][tex]
  let period=[0.22'f32,0.122,0.066,0.031][tex]
  let steps=int(max(21'f32,cutDepth/period*11))
  let split=plan.splitPoint/0.084
  let front=plan.rootEdge(0)
  for j in 0..<count:
    let g=variation(plan.seed,j div 12)
    let i=variation(plan.seed xor 90337,j)
    let sign=if g.draw(0)<(1+split)*0.5: -1'f32 else:1'f32
    let fly=i.draw(8)<plan.flyaways
    let fine=if fly:0.43'f32 else:1'f32
    var strand=plan.strandFor(i,fine,g)
    # Neighbouring strands fan out from the part. A section combed forward
    # terminates above the eyes instead of continuing around the temple.
    let fringe=g.draw(2)<0.18*plan.fringe
    let bank=g.draw(3,-1.50,front+0.024)
    let section=bank+i.draw(3,-0.044,0.044)
    let layer=clamp(g.draw(1)+i.draw(18,-0.078,0.078),0'f32,1'f32)
    # Spatial grouping, independent of fibre count. Share a broad lock
    # across adjacent roots, then a smaller guide per tuft of twelve.
    let band=int((bank+1.5)/0.22)
    let depth=int(g.draw(1)*3)
    let guide=variation(plan.seed xor 6103,band*8+depth+(if sign<0:4 else:0))
    let middle= -1.5+(band.float32+guide.draw(0,0.33,0.67))*0.22
    let gather=plan.clumping*(if fly:0.16'f32 else:1'f32)
    let phase=6*middle*sign+depth.float32*0.91+guide.draw(1,-1.15,1.15)
    let wave=lerp(6*section*sign+layer*2+g.draw(4,-0.54,0.54)+i.draw(4,-0.22,0.22),phase,gather)
    let stray=if fly:i.draw(5,0.003,0.015) else:0'f32
    if fringe:
      let x=g.draw(6,-0.70,0.70)+i.draw(6,-0.038,0.038)
      let begin=g.draw(7,0.16,0.74)
      let endY= -0.059-0.019*plan.fringe-0.012*x*x+g.draw(8,-0.004,0.004)+i.draw(9,-0.002,0.002)
      for k in 0..16:
        let u=k.float32/16
        let v=lerp(begin,1.41'f32,u)
        let a=x*(0.73+0.31*u)+split*(1-u)*0.44+0.069*sin(4*u+wave)*u
        let dir=radial(a,v)
        let p=s.surface(dir,-0.002+(0.007+0.008*layer+stray)*ease(0,0.34,u))
        let tip=vec3(sin(a)*0.091,endY,cos(a)*0.092+0.004*layer)
        strand.points.add lerp(p,tip,ease(0.51,1,u))
      locks.add strand
      continue
    let start=lerp(split*(0.75+0.16*sin(section*2)),sign*1.02,layer*layer)+i.draw(7,-0.054,0.054)-0.077*sign
    let startDir=vec3(sin(start),cos(start)*cos(section),cos(start)*sin(section))
    # Fan both banks across the rear meridian before the free length
    # begins. Otherwise the part continues down to the nape on a bob.
    let rear=ease(-0.47,-1.49,bank)
    let comb=lerp(section*0.90-0.062+g.draw(5,-0.061,0.061)+i.draw(5,-0.032,0.032),
      middle*0.90-0.062,gather*0.75)-rear*0.34
    # Sweep the temple hair behind the ear before releasing the loose
    # ends. Keep the roots, part and rear meridian in their original places.
    let swept=plan.sweepBack*ease(-0.65,0.4,bank)
    let sweep=comb-swept*(0.23+0.85*max(0'f32,comb))
    let sideDir=vec3(sign*cos(sweep),0,sin(sweep))
    let loft=(1-layer)*0.014+0.004+0.012*swept+g.draw(6,-0.002,0.004)+i.draw(6,-0.0014,0.0014)
    let trim=lerp(g.draw(7),guide.draw(7),gather)
    let endDepth=cutDepth*(1-plan.layers*0.42*(1-layer)*trim)+g.draw(8,-0.007,0.008)+i.draw(9,-0.007,0.007)
    let radius=0.081+0.019*abs(sin(sweep))+loft
    let offsetY=lerp(g.draw(16,-0.013,0.011),guide.draw(16,-0.013,0.011),gather)
    let edge=s.center+sideDir*radius+vec3(0,offsetY+i.draw(16,-0.002,0.002),0)
    let crossDir=vec3(-sign*sin(sweep),0,cos(sweep))
    let clump=amp*lerp(g.draw(9,0.74,1.29),guide.draw(9,0.70,1.32),gather)
    let rate=Turn/period*lerp(1'f32,guide.draw(4,0.81,1.19),gather)
    for k in 0..12:
      let u=k.float32/12
      let dir=unit(startDir*cos(u*Turn/4)+sideDir*sin(u*Turn/4))
      let ripple=0.003*gather*sin(23*bank+u*5)+0.002*plan.frizz*i.fuzz(u)
      let raised= -0.0012+ease(0,0.18,u)*(loft+stray*sin(3*u)+ripple)
      let point=s.surface(dir,raised)+vec3(0,0,0.006*sin(Turn/2*u)*ease(0.39,0.82,section))
      let guide=s.center+dir*(radius+0.008*dir[1]) + vec3(0,edge[1]-s.center[1],0)
      strand.points.add lerp(point,guide,ease(0.45,1,u))
    let drop=max(0.025'f32,endDepth+edge[1])
    for k in 1..steps:
      let u=k.float32/steps.float32
      let y=drop*u
      let spread=plan.frizz*(0.12+0.56*ease(0.64,1,u))
      # Below the shoulders the hanging weight stretches loose waves.
      # Release the turn into a flatter S with an uneven, fanned hem.
      let hanging=if plan.cut==waistLength and plan.texture==looseWaves:
        ease(0.115,0.49,y) else:0'f32
      let drift=guide.draw(26,0.08,0.19)*max(0'f32,y-0.115)
      let angle=wave+(y-hanging*drift)*rate+spread*i.fuzz(y*5)
      let curl=clump*ease(0,0.044,y)*(1-0.18*hanging)
      let fold=if plan.cut==chinBob:0.020*ease(0.47,1,u) else:0.008*ease(0,0.25,u)
      let swing=0.005*sin(4*u+wave)+stray*sin(2.4*u)+0.006*spread*i.fuzz(y*6)
      let outward=curl*cos(angle)-fold+u*swing+0.005*sin(3*u)
      let inward=0.019*max(0'f32,sweep)*ease(0.02,0.15,y)
      var point=edge+vec3(-sign*inward,-y,0)+sideDir*outward+
        crossDir*(curl*sin(angle)*(1-0.59*hanging)+u*g.draw(12,-0.008,0.008))
      # Separate the sections falling over the chest from the sections
      # behind the shoulder. Keep each clump on one side of the collar.
      if plan.cut in {shoulderLength,waistLength}:
        let frontLock=bank>0.24+plan.sweepBack
        let fall=ease(0.018,0.184,y)
        let carry=ease(0.17,0.29,y)
        # Keep the back curved around the head. Routing the temple to the
        # same plane as the nape gives it surplus length once it hangs free.
        let target=if frontLock:0.091+0.024*carry
                   elif plan.motion==HairMotion.fixed: -0.156'f32
                   else: -0.110+0.34*edge[2]
        let separation=lerp(g.draw(18,-0.009,0.008),guide.draw(18,-0.012,0.013),gather)
        point[2]+=(target-edge[2]+separation)*fall
        let drape=if frontLock:guide.draw(17,-0.016,0.029) else:guide.draw(17,0.001,0.025)
        point[0]+=sign*fall*lerp(g.draw(17,0.003,0.023),drape,gather)
        if not frontLock:
          # Compensate lateral drift below the shoulders. The banks
          # already overlap at the crown, so retain that distribution.
          point[0]-=sign*fall*rear*0.017
        point[0]+=hanging*(guide.draw(27,-0.017,0.017)+g.draw(27,-0.006,0.006))*u
      strand.points.add point
    strand.freeSegments=steps
    locks.add strand

proc tiedLocks(s:Scalp,plan:HairPlan,count:int,locks:var seq[Strand]) =
  let bun=plan.cut==highBun
  let plait=plan.cut==braid
  let hub=if bun:vec3(0,-0.013,-0.066)
          elif plait:vec3(0,-0.125,-0.108)
          else:vec3(0,-0.054,-0.105)
  let axis=unit(hub-s.center)
  let dx=vec3(1,0,0)
  let dy=cross(dx,axis)
  for j in 0..<count:
    let g=variation(plan.seed,j div 18)
    let i=variation(plan.seed xor 8913,j)
    let a=i.draw(0,-Turn/2,Turn/2)
    let t=plan.rootEdge(a)*sqrt(i.draw(1))+i.draw(2,-0.050,0.080)
    let root=radial(a,t)
    let stray=if i.draw(8)<plan.flyaways:i.draw(7,0.002,0.012) else:0'f32
    var strand=plan.strandFor(i,ease(0.078,-0.043,t-plan.rootEdge(a)),g)
    let radius=sqrt(i.draw(9))
    let phase=arctan2(dot(root,dy),root[0])
    let offset=(dx*cos(phase)+dy*sin(phase))*(radius*0.013)
    let trailing=if bun:offset else:vec3(offset[0],0.38*offset[1],-0.93*offset[1])
    for k in 0..14:
      let f=k.float32/14
      let dir=unit(lerp(root,axis,f)+offset*(f*7))
      let ripple=0.0011*sin(phase*27+1.9*f)+plan.frizz*0.002*i.fuzz(f)
      let lift= -0.001+ease(0,0.20,f)*(0.004+0.004*radius+stray*sin(3*f)+ripple)
      strand.points.add lerp(s.surface(dir,lift),hub+trailing,ease(0.68,1,f))
    let pivot=strand.points.high
    if plait:
      strand.weave(plan,hub,trailing,phase,radius,stray,i,g)
    elif bun:
      let ring=phase+g.draw(5,-0.2,0.2)
      let thick=0.012+0.012*radius
      for k in 1..32:
        let f=k.float32/32
        let angle=ring+f*Turn*0.57
        let bend=Turn*f
        let r=0.021-thick*cos(bend)+stray*sin(3*f)
        strand.points.add hub+(dx*cos(angle)+dy*sin(angle))*r+axis*(0.013+thick*sin(bend))
    else:
      let endY=0.263'f32*(1-0.42*g.draw(6)*plan.layers)+i.draw(6,-0.018,0.018)
      let amp=[0.001'f32,0.008,0.012,0.005][ord(plan.texture)]
      let steps=42
      for k in 1..steps:
        let f=k.float32/steps.float32
        let tail=vec3(0,-endY*f,-0.046*sin(2.56*f)-0.022*f)
        let wave=g.draw(3,0,Turn)+f*[7'f32,14,28,54][ord(plan.texture)]
        let spiral=wave+0.25*plan.frizz*i.fuzz(f)
        let drift=lerp(vec3(offset[0],0,-offset[1]),vec3(cos(phase),0,-sin(phase))*0.009,
          plan.clumping*ease(0,0.39,f))
        let p=drift*(1+1.24*f)+vec3(cos(spiral),0,sin(spiral))*((amp+stray)*ease(0,0.28,f))
        strand.points.add hub+tail+lerp(trailing,p,ease(0,0.16,f))
    if not bun:strand.freeSegments=strand.points.high-pivot
    locks.add strand

proc dressHair*(head:Mesh,plan:HairPlan,hairs=16000):tuple[base,strands:Mesh] =
  plan.validateHair()
  if plan.cut==classicCut or hairs notin 100..100000:
    raise newException(ValueError,"Expected a named cut and 100..100000 hairs")
  let s=fitScalp(head,pulledBack,plan.cut==taperCut)
  let count=round(plan.density*hairs.float32).int
  var locks=newSeqOfCap[Strand](count)
  result.base=patch(128,32,proc(u,v:float32):Point[Local] =
    let a=(u-0.5)*Turn
    let fade=ease(0.66,1.01,abs(a))*ease(1.84,1.31,abs(a))
    let t=0.003+v*(plan.rootEdge(a)-0.054-0.092*fade)
    let h=if plan.cut==taperCut:
            lerp(-0.006'f32,0.001'f32,plan.profile.topWeight(radial(a,t)))-
              0.004*ease(0.53,0.99,v)-0.004*ease(-0.34,-0.66,radial(a,t)[2])
          elif plan.cut==buzzCut: -0.0022'f32 elif plan.cut==pixie:0.0004'f32 else:0.0016'f32
    Point[Local](s.surface(radial(a,t),h-(0.007+0.008*fade)*ease(0.82-0.16*fade,1,v))),true)
  # Short, independently scattered growth hides the join between locks.
  # Some of these fine hairs sweep away from the part into the longer hair.
  if plan.cut notin {buzzCut,taperCut}:
    for i in scatter(count div 4,plan.seed xor 328):
      let a=i.draw(0,-Turn/2,Turn/2)
      let t=plan.rootEdge(a)*sqrt(i.draw(1))+i.draw(2,-0.051,0.062)
      let dir=radial(a,t)
      let side=if dir[0]*0.081<plan.splitPoint: -1'f32 else:1'f32
      let lift=i.draw(4,0.003,0.008)
      let flow=vec3(side*i.draw(5,0.23,0.87),0.78*dir[2]-0.31,-0.53)
      var lock=plan.strandFor(i,ease(0.07,-0.048,t-plan.rootEdge(a)),i)
      for k in 0..7:
        let f=k.float32/7
        lock.points.add s.surface(unit(dir+flow*(0.33*f)),lift*sin(2.72*f)-0.001)
      locks.add lock
  case plan.cut
  of taperCut:s.barberLocks(plan,count,locks)
  of buzzCut,pixie,roundedCrop:s.cropLocks(plan,count,locks)
  of chinBob,shoulderLength,waistLength:s.looseLocks(plan,count,locks)
  of highBun,ponytail,braid:s.tiedLocks(plan,count,locks)
  else:discard
  if plan.cut in {chinBob,shoulderLength,waistLength,highBun,ponytail,braid}:
    s.escapedLocks(plan,count,locks)
  result.strands=buildCurveMesh(locks,radiusFloor=0.000006)
