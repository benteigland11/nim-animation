## A second, anatomy-bound pass over the actor's own linear complexion.
## All distances are metres. No screen coordinates, frame seeds or baked lights.
import std/math
import ./surface, ./effects, ./facialfit
from ./facialtissue import cheekCompartments
from ./hit_program import hitBody

type
  DermisProfile* = object
    pigment*, vessels*, relief*, oil*:float32  ## Relative field strengths, 0..2.
    depth*:float32                            ## Relative diffusion length, 0.5..1.5.
  SkinOptics* = object
    absorption*, transport*:Vec3              ## 1/metres and metres.

const
  naturalDermis* = DermisProfile(pigment:1,vessels:1,relief:1,oil:1,depth:1)
  grainCutoff* = 0.00083'f32  ## Beyond this pixel span the GPU can skip the bind fetch.
  bands = [623'f32,552,460]
  oxygen = 0.75'f32
  baseBlood = 0.036'f32

func valid(profile:DermisProfile):bool =
  for gain in [profile.pigment,profile.vessels,profile.relief,profile.oil]:
    if gain notin 0'f32..2'f32:return false
  profile.depth in 0.5'f32..1.5'f32

const
  maxMelanin=0.24'f32
  maxBlood=0.10'f32

func bakeOptics():tuple[absorption:array[2,array[2,Vec3]],scatter:Vec3] =
  # With fixed oxygenation the coefficients are affine in concentration
  # over this range. Store only the four corners, before taking reciprocals.
  for i,m in [0'f32,maxMelanin]:
    for j,h in [0'f32,maxBlood]:
      for k,w in bands:
        let coeff=skinOpticalCoeffs(m,h,oxygen,nm(w))
        result.absorption[i][j][k]=coeff.sigmaA
        result.scatter[k]=coeff.sigmaSPrime

const optics=bakeOptics()

func skinOpticsAt*(melanin,blood:float32):SkinOptics =
  let m=saturate(melanin/maxMelanin)
  let h=saturate(blood/maxBlood)
  template row(i:int):Vec3=lerp(optics.absorption[i][0],optics.absorption[i][1],h)
  result.absorption=lerp(row(0),row(1),m)
  for k in 0..2:
    result.transport[k]=1/(result.absorption[k]+optics.scatter[k])

func finishTissue(s:var SurfaceResponse,baseMel,baseHb,depth,veil:float32) =
  # The painted base already has colour. Only apply the change in optical
  # density, including when an upstream material supplied local blood levels.
  let reference=skinOpticsAt(baseMel,baseHb)
  let here=skinOpticsAt(s.melanin,s.hemoglobin)
  s.ior=1.405
  s.specularFromIor=true
  s.oxygenSat=oxygen
  s.shallowRadius=here.transport
  for k in 0..2:
    let d=here.transport[k]
    s.sssRadius[k]=depth*sqrt(d/(3*here.absorption[k]))
    s.shallowShare[k]=1-exp(-veil/d)
    let density=(here.absorption[k]-reference.absorption[k])*2*s.sssRadius[k]
    s.dye[k]=saturate(s.dye[k]*exp(-density))

func grainOrigin*(fit:FaceAnatomy):Vec3 =
  ## A single bind-space phase over both sides of the face and all UV islands.
  (fit.nose-fit.mouth+fit.side[0].highCheek)*2.3

func epidermalRelief*(rest:Vec3,span,mask:float32,dye:var Vec3,
                      rough:var float32,slope:var Vec3) {.raises:[].} =
  ## Fine relief in rest metres, resolved at the actual camera footprint.
  ## The negative half of the mask selects the finer vertical lip grooves.
  let lip=if mask<0:1'f32 else:0'f32
  let visible=abs(mask)*ease(grainCutoff,0.00024,span)
  if visible>0:
    let u=rest[0]+0.31*rest[2]
    let v=rest[1]-0.23*rest[0]
    # Frequency is cycles per metre. Elongate the vermilion grooves vertically.
    let frequency=1320'f32
    let along=1.06'f32-0.904'f32*lip
    let p=vec3(u,v*along,rest[2]*0.77)*frequency
    let warp=noise3(rest*329)-0.5
    let centre=p+vec3(warp,-warp,warp*0.38)
    # Differentiate the same field that controls the cavity and lobe width.
    # At a grazing angle the stencil widens along with the filter footprint.
    let step=clamp(span*frequency*0.5,0.12'f32,0.36'f32)
    let sample=noise3(centre)
    let dx=(noise3(centre+vec3(step,0,0))-noise3(centre-vec3(step,0,0)))/(2*step)
    let dy=(noise3(centre+vec3(0,step,0))-noise3(centre-vec3(0,step,0)))/(2*step)
    let dz=(noise3(centre+vec3(0,0,step))-noise3(centre-vec3(0,0,step)))/(2*step)
    let pit=ease(0.606,0.898,sample+0.17*warp)
    let grain=noise3(rest*1860)*0.5+sample*0.5-0.5
    let amount=visible*(0.051+0.125*pit+0.045*lip)
    let vertical=dy*along
    slope=slope+vec3(dx-0.23*vertical,vertical,0.31*dx+0.77*dz)*amount
    let contrast=visible*(0.074*grain-(0.174+0.073*lip)*(pit-0.071))
    dye=dye*(1+contrast)
    rough=clamp(rough+visible*(0.063*grain+0.073*pit),0.30'f32,0.95'f32)

const epidermalBody* = hitBody(epidermalRelief)

func meetAtNeck(p:ShadingPoint,s:var SurfaceResponse,w:float32) =
  # Fade both materials to the same optical state across the neck.
  # The atlas can carry baked shadow. Matching diffuse dye alone would
  # leave a highlight boundary when the actor turns.
  if w<=0 or p.neckDye==default(Vec3):return
  let mel=0.026+0.103*ease(0.52,0.085,p.neckDye[0])
  var tissue=SurfaceResponse(dye:p.neckDye,melanin:mel,hemoglobin:baseBlood,
    roughness:0.50,sss:0.391-0.39*mel,skinGrain:0.78)
  tissue.finishTissue(mel,baseBlood,1.07,0.00024)
  template join(field:untyped)=s.field=s.field*(1-w)+tissue.field*w
  join(dye)
  join(roughness)
  join(melanin)
  join(hemoglobin)
  join(sss)
  join(sssRadius)
  join(shallowRadius)
  join(shallowShare)
  join(coat)
  join(skinGrain)

func resolveSkin(p:ShadingPoint,s:var SurfaceResponse,profile:DermisProfile) {.raises:[].} =
  let fit=p.anatomy
  if fit==nil or s.sss<=0:return
  let q=p.varying
  let index=ord(q[0]>fit.mouth[0])
  template side:untyped=fit.side[index]
  let eye=side.eye
  let nose=fit.nose
  let front=ease(0.025,0.066,q[2])
  let span=p.pixelSpan/sqrt(max(0.06'f32,abs(p.facing)))
  template patch(c:Vec3,w,h:float32):float32 =
    front*exp(-1*((q[0]-c[0])/w)^2-((q[1]-c[1])/h)^2)
  let pad=patch(side.cheek,0.025,0.022)
  let ridge=patch(side.highCheek,0.024,0.013)
  let orbit=patch(eye-vec3(0,0.005,0),0.021,0.012)
  let tip=patch(nose,0.013,0.012)
  let wing=patch(side.wing,0.009,0.007)
  let forehead=patch(vec3(nose[0],eye[1]+0.042,0),0.049,0.022)
  let bridge=patch(vec3(nose[0],eye[1]-0.009,0),0.011,0.028)
  let ear=ease(0.002,0.013,abs(q[0])-abs(side.temple[0]))*
    ease(0.032,0.008,q[2])*ease(0.057,0.028,abs(q[1]-eye[1]+0.018))
  let line=side.lipSection(q[0])
  let y=q[1]-line.centre
  let extent=if y>0:line.top-line.centre else:line.centre-line.bottom
  let lip=front*ease(1.07,0.82,line.extent)*ease(1.16,0.60,abs(y)/max(0.001'f32,extent))
  let exposed=front*(1-lip)*(1-0.85*orbit)
  let thin=saturate(ear+0.77*wing+0.68*lip+0.58*orbit)

  # One phase for the whole head, including the midline. A different rest
  # shape gets a different distribution without a per-character seed table.
  let r=q+fit[].grainOrigin
  let broad=noise3(r*68)-0.5
  let islands=noise3(r*196)-0.5
  let fine=ease(0.0016,0.00024,span)
  let grain=(noise3(r*588)-0.5)*fine
  let flush=noise3(r*106+vec3(15,3,11))-0.5
  let perfusion=saturate(0.47*pad+0.42*ridge+0.67*tip+0.76*wing+0.46*orbit+0.34*ear)
  let sun=exposed*(0.28+0.56*ridge+0.57*pad+0.36*forehead+0.59*bridge)
  var freckle,healed,capillary:float32
  if fine>0 and sun>0.01:
    let spot=voronoi3(r*317,0.97,3929)
    let size=0.28+0.13*islands+0.12*grain
    freckle=ease(size,0.04,spot.dist)*ease(0.67,0.91,spot.cellId)*sun*fine
    let mark=voronoi3(r*118,0.95,229)
    healed=ease(0.25,0.055,mark.dist)*ease(0.81,0.95,mark.cellId)*sun*fine
  if perfusion>0.02 and span<0.00084:
    # Warp and interrupt vessel walls so they fade before forming closed cells.
    let web=voronoi3(r*184+vec3(islands,flush,grain)*0.49,0.98,307)
    capillary=ease(0.067,0.008,web.edgeDist)*ease(-0.02,0.28,broad+islands)*
      ease(0.00084,0.00018,span)*perfusion

  # Estimate the neutral pigment from linear red reflectance if there is
  # no authored fraction. Occlusion in the atlas makes this an approximation.
  let baseMel=if s.melanin>0:clamp(s.melanin,0'f32,maxMelanin)
              else:0.026+0.103*ease(0.52,0.085,s.dye[0])
  let baseHb=if s.hemoglobin>0:s.hemoglobin else:baseBlood
  let melChange=(0.024*broad+0.018*islands+0.016*grain)*sun+0.044*freckle-0.016*healed
  let hbChange=0.012*ear+0.016*lip+0.012*perfusion+
    (0.032*flush+0.019*grain)*(0.37+perfusion)+0.060*capillary
  s.melanin=clamp(baseMel+profile.pigment*melChange*(0.78+5.8*baseMel),0'f32,maxMelanin)
  s.hemoglobin=clamp(baseHb+profile.vessels*hbChange,0'f32,maxBlood)
  when defined(sculptProduction):
    let padding=0.28*side.fullness*pad
    let thinness=thin
    let variation=0'f32
  else:
    let fat=side.cheekCompartments(q,fit.maturity)
    let padding=0.28*saturate((0.34+0.66*side.fullness)*
      (0.82*fat.malar+0.96*fat.medial+0.86*fat.buccal)-0.26*fat.hollow)
    # Thin mucosa and the orbital skin have a smaller superficial layer.
    # Vary the path length, not the incoming lighting or its colour.
    let thinness=saturate(thin+0.21*lip+0.12*orbit+0.13*wing)
    let variation=front*(0.12*islands+0.14*broad-0.12*forehead-0.08*bridge)
  let depth=profile.depth*(1.09+padding+0.16*ear-0.23*orbit+variation)
  s.finishTissue(baseMel,baseHb,depth,0.00024*(1-0.58*thinness+0.18*forehead-variation))
  s.sss=clamp(s.sss+0.082+0.14*thinness-0.44*s.melanin+0.28*variation,0'f32,0.75'f32)

  # Vary the lobe width without painting highlights onto the albedo.
  let zone=saturate(0.92*tip+0.78*bridge+0.52*forehead+0.4*ridge+0.52*wing)
  let oil=zone*(0.75+0.38*islands+0.37*grain)
  s.roughness=clamp(s.roughness+(1-lip)*(0.064*grain+0.048*flush+
    0.019*pad-0.107*profile.oil*oil+0.034*healed),0.34'f32,0.93'f32)

  # Stretch and shear along each cheekbone. Both halves have the same
  # coordinates on the midline. Pull the slope back by the transpose.
  let tilt=clamp((side.highCheek[1]-side.wing[1])/
    max(0.01'f32,abs(side.highCheek[0]-side.wing[0])),-0.8'f32,0.8'f32)
  let shear=tilt*(if index==0: -0.62'f32 else:0.62'f32)
  let visible=ease(0.00082,0.00020,span)*exposed*profile.relief
  var slope:Vec3
  if visible>0:
    let uvw=r-vec3(0.34,shear,0)*(q[0]-fit.mouth[0])
    let cell=voronoi3(uvw*1300,0.96,211)
    let radius=0.32+0.12*cell.cellId
    let t=cell.dist/radius
    if t<1:
      let pit=(1-t*t)*visible*(0.34+0.57*zone+0.29*pad)
      let g=cell.toSite
      slope=vec3(0.66*g[0]-shear*g[1],g[1],g[2])*(pit*0.68/radius)
      s.dye=s.dye*(1-0.16*pit*(1-t*t))
  let lines=restRelief(r,span):
    band "forehead",0.00045,forehead*fit.maturity*profile.relief,p.metric:
      let v=vec3(rest[0]*0.16,rest[1]+2.6*(rest[0]-r[0]+q[0]-nose[0])^2,rest[2]*0.42)
      let t=(noise3(v*710)-0.5)*5.4
      -0.000048*exp(-t*t)
    band "lower orbit",0.00037,orbit*profile.relief,p.metric:
      let v=vec3(rest[0]*0.24,rest[1]-14*(rest[0]-r[0]+q[0]-eye[0])^2,rest[2]*0.51)
      let t=(noise3(v*946)-0.5)*4.8
      -0.000036*exp(-t*t)
  slope=slope+lines.slope
  if lip>0:
    # Break the continuous specular stripe with short radial furrows.
    let folds=restRelief(r,span):
      band "vermilion",0.00039,lip*profile.relief,p.metric:
        let v=rest[1]-r[1]+y
        let u=rest[0]+18*(q[0]-fit.mouth[0])*v
        let t=(noise3(vec3(u*790,v*192,rest[2]*277))-0.5)*6.1
        -0.000076*exp(-t*t)
    slope=slope+folds.slope
    let furrow=saturate(-folds.height/0.000076)
    s.dye=s.dye*(1-0.15*furrow)
    s.coat*=1-0.48*furrow
    s.roughness=min(0.95'f32,s.roughness+0.10*furrow)
  when not defined(sculptProduction):
    s.skinGrain=profile.relief*(exposed*(0.61+0.40*zone+0.26*pad+0.17*ridge)-lip)
    if not p.deferGrain:
      epidermalRelief(r,span,s.skinGrain,s.dye,s.roughness,slope)
  var world:Vec3
  for i in 0..2:
    for j in 0..2:world[i]+=p.worldToLocal.cols[i][j]*slope[j]
  let n=p.normal.rawVec3
  s.normal=Normal[World](s.normal.rawVec3+world-n*dot(n,world))

  if p.neckDye!=default(Vec3):
    # The seam rises towards the nape. Measure the fall below each
    # eye in rest space and leave the chin and lips in the facial atlas.
    let drop=eye[1]-q[1]
    let forward=ease(-0.035,0.034,q[2])
    let neck=ease(0.022+0.056*forward,0.064+0.052*forward,drop)*
      ease(0.074,0.042,q[2])*ease(0.080,0.054,abs(q[0]))
    p.meetAtNeck(s,neck)

func applyDermis*(p:ShadingPoint,s:var SurfaceResponse,profile=naturalDermis) =
  if not profile.valid:raise newException(ValueError,"Skin strengths must be in 0..2 and depth in 0.5..1.5")
  resolveSkin(p,s,profile)

template skinProgram*(name:untyped,profile:static[DermisProfile]) =
  ## Specialize a checked material into a capture-free Shader for cast binding.
  static:doAssert valid(profile),"Skin strengths must be in 0..2 and depth in 0.5..1.5"
  proc name(p:ShadingPoint,s:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
    resolveSkin(p,s,profile)

skinProgram photographicSkin,naturalDermis
export photographicSkin

func resolveBody(p:ShadingPoint,s:var SurfaceResponse,profile:DermisProfile) {.raises:[].} =
  # The fitted mesh supplies rest metres and two soft masks, one for
  # perfused joints and one for exposed shoulders and upper chest.
  if s.sss<=0:return
  let r=if p.anatomy==nil:p.varying else:p.varying+p.anatomy[].grainOrigin
  let span=p.pixelSpan/sqrt(max(0.06'f32,abs(p.facing)))
  let joint=saturate(p.u)
  let shoulder=saturate(p.v)
  let broad=noise3(r*19)-0.5
  let islands=noise3(r*63)-0.5
  let flush=noise3(r*39+vec3(7,11,3))-0.5
  let grain=(noise3(r*181)-0.5)*ease(0.006,0.001,span)
  let sun=0.36+0.47*shoulder+0.12*joint
  let mel=0.026+0.103*ease(0.52,0.085,s.dye[0])
  var fleck:float32
  if span<0.002:
    let spot=voronoi3(r*260,0.97,3929)
    fleck=ease(0.29+0.13*islands,0.04,spot.dist)*ease(0.64,0.90,spot.cellId)*
      ease(0.002,0.00036,span)
  let pigment=0.020*broad+0.020*islands+0.012*grain+0.044*fleck
  let perfusion=0.014*joint+0.004*shoulder+0.019*flush+0.009*grain
  s.melanin=clamp(mel+profile.pigment*sun*pigment,0'f32,maxMelanin)
  s.hemoglobin=clamp(baseBlood+profile.vessels*perfusion,0'f32,maxBlood)
  s.finishTissue(mel,baseBlood,profile.depth*(1.07-0.13*joint+0.10*broad),
    0.00024*(1-0.22*joint+0.13*islands))
  s.sss=clamp(s.sss+0.071-0.39*s.melanin+0.07*joint,0'f32,0.75'f32)
  s.roughness=clamp(s.roughness+0.061*islands+0.046*grain+0.041*joint-
    profile.oil*(0.031+0.072*shoulder),0.34'f32,0.90'f32)
  s.skinGrain=profile.relief*(0.74+0.24*shoulder)
  p.meetAtNeck(s,saturate(-p.u))
  if not p.deferGrain:
    var slope:Vec3
    epidermalRelief(r,span,s.skinGrain,s.dye,s.roughness,slope)
    var world:Vec3
    for i in 0..2:
      for j in 0..2:world[i]+=p.worldToLocal.cols[i][j]*slope[j]
    let n=p.normal.rawVec3
    s.normal=Normal[World](s.normal.rawVec3+world-n*dot(n,world))

template bodySkinProgram*(name:untyped,profile:static[DermisProfile]) =
  ## Share the facial optical model without interpreting an elbow as a lip.
  static:doAssert valid(profile),"Invalid body dermis profile"
  proc name(p:ShadingPoint,s:var SurfaceResponse) {.nimcall,gcsafe,raises:[].} =
    resolveBody(p,s,profile)

bodySkinProgram photographicBody,naturalDermis
export photographicBody
