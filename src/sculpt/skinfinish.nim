## Close-up skin finish for the fitted adult cast. All fields follow the rest
## surface, even as the actor turns. Nothing is painted in display space.
import std/math
import ./acting, ./effects, ./surface
export acting, surface

type SkinPattern* = object
  ## Seed belongs to the identity, independent of changes to the mesh.
  seed*:uint32
  freckles*,flush*,weathering*:float32

func validatePattern*(pattern:SkinPattern) =
  if pattern.freckles notin 0'f32..1'f32 or pattern.weathering notin 0'f32..1'f32 or
     pattern.flush notin -1'f32..1'f32:
    raise newException(ValueError,"Expected freckles and weathering in 0..1 and flush in -1..1")

func skinOffset(seed:uint32):Vec3 =
  if seed==0:return
  var bits=seed
  for k in 0..2:
    bits=bits*1664525'u32+1013904223'u32
    result[k]=float32(bits shr 8)*(0.13'f32/16777216)

func patternedPigment(atlas:PigmentMap,p:ShadingPoint,seed:uint32):Vec3 =
  ## Suppress identical flecks in the source photograph. Resample only
  ## the open planes of skin, away from lip, eyelid and nostril boundaries.
  result=atlas.sampleSkin(p.u,p.v)
  let fit=p.anatomy
  if fit==nil:return
  let q=p.varying
  template side:untyped=fit.side[ord(q[0]>fit.mouth[0])]
  let c=side.cheek
  let y=q[1]-side.eye[1]
  let cheek=ease(0.029,0.009,abs(q[0]-c[0]))*ease(-0.010,-0.023,y)*
    ease(-0.059,-0.043,y)*ease(0.013,0.025,abs(q[0]))
  let forehead=ease(0.022,0.037,y)*ease(0.060,0.039,abs(q[0]))
  let weight=max(cheek,forehead)*ease(0.036,0.066,q[2])
  if weight<=0:return
  let shift=skinOffset(seed)
  let u=p.u+weight*(noise3(q*48+shift*82)-0.5)*0.008
  let v=p.v+weight*(noise3(q*57+shift*63)-0.5)*0.008
  const step=2.1'f32/2048
  let soft=(atlas.sampleSkin(u-step,v)+atlas.sampleSkin(u+step,v)+
            atlas.sampleSkin(u,v-step)+atlas.sampleSkin(u,v+step))*0.25
  result=lerp(result,soft,weight*0.84)

func poreResponse*(q:Vec3,footprint:float32):tuple[cavity:float32,slope:Vec3] =
  ## Blend fine and coarse pore scales out as they fall below a pixel.
  ## Both the dark core and the curved wall describe the same depression.
  template pores(frequency,radius,gain:float32,seed:uint32) =
    block:
      let visible=gain*ease(0.95,0.22,footprint*frequency)
      if visible>0:
        let cell=voronoi3(q*frequency,0.97,seed)
        let r=radius*(0.72+0.48*cell.cellId)
        let t=cell.dist/r
        if t<1:
          let a=1-t*t
          result.cavity+=visible*a*a
          result.slope=result.slope+cell.toSite*(visible*4*a/r)
  pores(1010,0.33,1,531'u32)
  pores(1720,0.38,0.68,1759'u32)

type TissueSample = object
  shallow,deep,share,absorption:Vec3

const
  bloodBase=0.036'f32
  oxygen=0.75'f32
  wavelengths=[623'f32,552,460]
  # A single effective surface thickness for the whole ensemble.
  surfaceMetres=0.00025'f32

func bakeTissue():array[17,TissueSample] =
  ## Compile the optics once. Use one transport step for the shallow
  ## profile and the diffusion length as the deeper length scale.
  for i,entry in result.mpairs:
    for k,w in wavelengths:
      let c=skinOpticalCoeffs(0.04,i.float32/160,oxygen,nm(w))
      let refSkin=skinOpticalCoeffs(0.04,bloodBase,oxygen,nm(w))
      entry.shallow[k]=c.mfpM
      entry.deep[k]=sqrt(c.mfpM/(3*c.sigmaA))
      entry.share[k]=1-exp(-surfaceMetres/c.mfpM)
      entry.absorption[k]=c.sigmaA-refSkin.sigmaA

const tissueTable=bakeTissue()

func tissueResponse*(s:var SurfaceResponse,blood,thickness:float32) =
  ## Blood is the local volume fraction. Thickness is relative to neutral.
  ## Preserve atlas colour at the reference concentration.
  s.hemoglobin=clamp(blood,0'f32,0.1'f32)
  s.oxygenSat=oxygen
  let pos=s.hemoglobin*160
  let i=min(int(pos),tissueTable.high-1)
  let a=tissueTable[i]
  let b=tissueTable[i+1]
  template blend(field:untyped):Vec3=lerp(a.field,b.field,pos-i.float32)
  let scale=clamp(thickness,0.5'f32,1.5'f32)
  s.shallowRadius=blend(shallow)
  s.sssRadius=blend(deep)*scale
  s.shallowShare=blend(share)
  let delta=blend(absorption)
  for k in 0..2:
    s.dye[k]=clamp(s.dye[k]*exp(-delta[k]*2*s.sssRadius[k]),0'f32,1'f32)
  s.ior=1.405
  s.specularFromIor=true

func skinFinish*(pigment:Vec3,p:ShadingPoint,s:var SurfaceResponse,
                 lines=1'f32,fatigue=0.5'f32,beard=0'f32,flush=0.06'f32,
                 mottling=0'f32,pattern=SkinPattern()):void {.raises:[].} =
  ## Final material response. Supply linear pigment from the actor's own atlas.
  let q=p.varying
  let fit=p.anatomy
  template side:untyped=fit.side[ord(q[0]>fit.mouth[0])]
  let eye=if fit!=nil:side.eye else:vec3((if q[0]<0: -0.029'f32 else:0.029'f32),-0.104,0.07)
  let pad=if fit!=nil:side.cheek else:eye+vec3(0,-0.033,0.01)
  let nose=if fit!=nil:fit.nose else:vec3(0,-0.14,0.105)
  let x=abs(q[0])
  let y=q[1]-eye[1]
  let front=ease(0.028,0.068,q[2])
  template spot(cx,cy,w,h:float32):float32 =
    exp(-1*((q[0]-cx)/w)^2-((q[1]-cy)/h)^2)*front
  let cheek=spot(pad[0],pad[1]+0.005,0.025,0.021)
  let tip=spot(nose[0],nose[1],0.016,0.012)
  let orbital=spot(eye[0],eye[1]-0.003,0.021,0.012)
  let bag=spot(eye[0],eye[1]-0.012,0.016,0.0078)
  let under=spot(nose[0],nose[1]-0.011,0.015,0.005)
  var seam=y+0.067
  var lip=ease(0.025,0.013,x)*ease(0.010,0.004,abs(seam))*front
  if fit!=nil:
    let band=side.lipSection(q[0])
    seam=q[1]-band.centre
    let span=if seam>0:band.top-band.centre else:band.centre-band.bottom
    lip=ease(1.06,0.8,band.extent)*ease(1.11,0.54,abs(seam)/max(0.0012'f32,span))*front

  dermalResponse(pigment,p,s,eye[1],lines,legacySmile=fit==nil)
  # Keep pigment, vascular colour and pore relief at different scales.
  let skin=q+skinOffset(pattern.seed)
  let stain=noise3(skin*99)-0.5
  let warmth=noise3(skin*273+vec3(1,3,6))-0.5
  let islands=noise3(skin*512)-0.5
  let span=p.pixelSpan/sqrt(max(0.06'f32,abs(p.facing)))
  let detail=poreResponse(skin,span)
  let central=spot(nose[0],nose[1]+0.014,0.025,0.026)
  let distribution=0.33+0.68*ease(0.16,0.78,noise3(q*173))+0.46*central
  let strength=front*(1-0.80*orbital)*(1-0.91*lip)*distribution
  let core=detail.cavity*strength
  var relief=detail.slope*(0.22*strength)
  # Distances come from this actor's lid span and the actual corner.
  # The material compiler differentiates one height description per band.
  var fold=0'f32
  if fit!=nil and front>0 and lines>0:
    let tail=(side.upper[8]+side.lower[8])*0.5
    let halfWidth=abs(tail[0]-side.upper[0][0])*0.5
    let reach=abs(x-abs(eye[0]))
    let lower=orbital*ease(halfWidth,halfWidth*0.6,reach)
    let dx=x-abs(tail[0])
    let fan=front*ease(0,halfWidth/3,dx)*ease(halfWidth*2,halfWidth,dx)*
      ease(halfWidth,0,abs(q[1]-tail[1]))
    let arc=side.smileFold(q[1])
    let cheekFold=front*ease(-0.12,0.16,arc.extent)*ease(1.1,0.71,arc.extent)
    let etched=lines*(0.43+0.17*fit.maturity)
    template smileDistance(pos:Vec3):float32 =
      abs(pos[0])-side.smileFold(pos[1]).x+0.00045*sin(167*(pos[1]-eye[1]))+0.0012*stain
    let folds=restRelief(q,span):
      band "smile",0.0012,etched*cheekFold,p.metric:
        let t=smileDistance(rest)/0.0012
        -0.000055*exp(-t*t)
      band "lid",0.00042,lines*lower,p.metric:
        let rim=side.lidSection(rest[0])
        let d=rest[1]-rim.lower+0.00063*stain+0.00026*islands
        let t=(d+halfWidth/5)/0.00042
        -0.00009*exp(-t*t)
      band "corner",0.00046,lines*fan,p.metric:
        let outward=abs(rest[0])-abs(tail[0])
        let h=rest[1]-tail[1]+0.0013*stain+0.00039*islands
        var height=0'f32
        for branch in -1..1:
          let k=branch.float32
          let t=(h+(0.17+0.34*k)*outward+halfWidth*k/10)/0.00046
          height-=0.000073*exp(-t*t)
        height
    let load=restRelief(q,span):
      crease "smile",0.0012,cheekFold,p.metric:
        smileDistance(rest)
      crease "lower lid",0.00064,lower,p.metric:
        rest[1]-side.lidSection(rest[0]).lower+halfWidth/3+0.00063*stain
      crease "eye corner",0.00052,fan,p.metric:
        rest[1]-tail[1]+0.17*(abs(rest[0])-abs(tail[0]))+0.0013*stain+0.00039*islands
    relief=relief+folds.slope+load.slope
    fold= -folds.height/0.00010+clamp(-load.height/0.00050,0'f32,1'f32)
  let hair=ease(-0.028,-0.063,y+0.021*ease(0.049,0.015,x))*front*(1-lip)
  let shadow=beard*hair*(1+0.47*stain+0.24*islands)
  # Preserve the original float32 product when no blush bias is authored.
  let blush=if pattern.flush==0:float64(flush*cheek) else:(flush+0.10*pattern.flush)*cheek
  let blood=blush+0.062*tip+(0.095*warmth+0.050*islands)*(0.45+cheek+tip)
  # Break up broad patches of even colour. Keep the fine pigment flecks
  # distinct from the relief so their placement is independent of pores.
  var patina=(0.10*stain+0.071*islands)*front
  if mottling>0:
    let field=noise3(skin*69+vec3(3,11,1))
    let mark=voronoi3(skin*303,0.96,819)
    let fleck=ease(0.252,0.05,mark.dist)*ease(0.31,0.86,mark.cellId)
    let region=front*(1-lip)*(1-orbital)*(0.43+cheek+0.39*central)
    let specks=fleck*(0.22+field)*ease(0.0016,0.00032,span)
    patina+=mottling*region*(0.095*stain+0.114*islands-0.29*specks)
    relief=relief*(1+0.37*mottling*region)
  let high=if fit!=nil:side.highCheek else:pad
  let ridge=spot(high[0],high[1],0.026,0.011)
  if pattern.freckles>0 or pattern.weathering>0:
    let bridge=spot(nose[0],nose[1]+0.008,0.021,0.013)
    let sun=max(max(ridge,cheek),bridge)*(1-lip)*(1-orbital)
    let cluster=noise3(skin*79)
    let pigmentLoad=sun*(0.46+cluster)*ease(0.0019,0.00031,span)
    if pigmentLoad>0:
      var marks=0'f32
      template flecks(rate,radius,amount:float32,salt:uint32) =
        if amount>0:
          let site=voronoi3(skin*rate,0.99,pattern.seed xor salt)
          let r=radius*(0.72+0.61*site.cellId)
          let inclusion=ease(0.84-0.59*amount,0.99,site.cellId)
          marks+=amount*inclusion*ease(r,r*0.26,site.dist+0.048*islands)
      flecks(296,0.33,pattern.freckles,341)
      # Broad sun spots favour the outer cheeks. Keep the bridge fine.
      flecks(132,0.27,pattern.weathering*(0.33+0.57*max(cheek,ridge)),119)
      let load=min(0.8'f32,pigmentLoad*marks)
      for k,gain in [0.59'f32,0.73,0.81]:s.dye[k]*=1-gain*load
  let grain=restRelief(q,span):
    band "cheek",0.00042,ridge+cheek,p.metric:
      let v=vec3(rest[0]*0.48,rest[1]-9*(rest[0]-eye[0])^2,rest[2]*0.68)
      let t=4.1*(noise3(v*1150+vec3(stain,warmth,islands))-0.5)
      -0.000028*exp(-t*t)
  relief=relief+grain.slope
  let absorption=vec3(1-shadow+0.16*blood,1-0.86*shadow-0.80*blood,1-0.58*shadow-0.47*blood)
  let tired=vec3(1-0.12*fatigue*bag,1-0.24*fatigue*bag,1-0.11*fatigue*bag)
  let shade=(1-0.166*core+patina-0.23*fold)*(1-0.12*orbital-0.21*under)*(1-0.12*lip)
  for k in 0..2:s.dye[k]=clamp(s.dye[k]*absorption[k]*tired[k]*shade,0'f32,1'f32)

  # Vary blood volume on a broader scale than the relief.
  let pool=0.47*stain+0.36*warmth+0.22*(noise3(skin*58)-0.5)
  let vessels=front*(0.49*cheek+0.40*tip+0.31*orbital+0.18)*(0.22+pool)
  let fullness=if fit!=nil:side.fullness else:0.5'f32
  s.tissueResponse(bloodBase+vessels*0.068,1+0.5*(cheek*fullness-orbital))
  regionalSkin(p,s,eye[1],0.145)
  let brow=spot(0,eye[1]+0.037,0.051,0.020)
  let sheen=0.046*brow+0.057*cheek+0.056*tip
  let linesOnLip=noise3(vec3(q[0]*1270+warmth,q[1]*146,q[2]*227))-0.5
  let ridges=lip*linesOnLip*ease(0.0009,0.00023,span)
  s.dye=s.dye*(1+ridges*0.30)
  s.dye[0]*=1-0.092*lip
  s.dye[2]*=1+0.071*lip
  relief[0]+=0.29*ridges
  s.roughness=clamp(s.roughness-sheen+0.091*lip+0.072*core+0.095*warmth+0.032*hair*beard,0.32'f32,0.94'f32)
  s.coat*=0.41
  s.coatRoughness=max(s.coatRoughness,0.39'f32)
  s.sss=0.269+0.05*cheek+0.045*lip
  s.roughness=clamp(s.roughness+0.08*(orbital-ridge)+0.078*stain-0.045*front,0.31'f32,0.93'f32)
  # Transfer the slope by the inverse transpose and project off the normal.
  var slope:Vec3
  for i in 0..2:
    let col=p.worldToLocal.cols[i]
    for j in 0..2:slope[i]+=col[j]*relief[j]
  let n=p.normal.rawVec3
  let tangent=slope-n*dot(n,slope)
  s.normal=Normal[World](s.normal.rawVec3+tangent)

func tonedSkin*(atlas:PigmentMap,mean:Vec3,p:ShadingPoint,s:var SurfaceResponse,
                pattern:SkinPattern) {.raises:[].} =
  ## Close-up skin in any tone from one painted map. The finish's own colour
  ## sets the tone. The map, measured against its mean cheek colour, adds lips,
  ## brows, redness and uneven pigment. Freckles show on fair skin only.
  let tone=s.dye
  let paint=atlas.patternedPigment(p,pattern.seed)
  var ratio:Vec3
  for k in 0..2:ratio[k]=clamp(paint[k]/max(0.01'f32,mean[k]),0.2'f32,1.7'f32)
  # Keep most of the map's own hue shifts. All of them look like a rash.
  let level=0.30'f32*ratio[0]+0.59'f32*ratio[1]+0.11'f32*ratio[2]
  # The photographed map has its owner's hair above the forehead.
  let bare=if p.anatomy!=nil:ease(0.050,0.063,p.varying[1]-p.anatomy.side[0].eye[1]) else:0'f32
  var dye:Vec3
  for k in 0..2:
    let shift=1+(level-1)*0.72'f32+(ratio[k]-level)*0.45'f32
    dye[k]=clamp(tone[k]*(shift+(1-shift)*bare),0'f32,0.9'f32)
  var worn=pattern
  worn.freckles*=ease(0.16,0.30,tone[1])
  let maturity=if p.anatomy!=nil:p.anatomy.maturity else:0.35'f32
  let visible=ease(0.08,0.26,dye[1])
  # The map and the blood in the dermis already redden the cheeks. Measured
  # cheeks are no redder than foreheads, and a little lighter (Xiao 2017).
  skinFinish(dye*1.06'f32,p,s,maturity,maturity,flush= -0.03,mottling=0.7'f32*visible,pattern=worn)

template skinLayer*(point:ShadingPoint,response:var SurfaceResponse,atlas:PigmentMap,
                    tint:untyped=[1'f32,1,1],undertone:untyped=[0'f32,0,0],
                    beard:untyped=0'f32,signature:untyped=SkinPattern()) =
  ## A final material stage. Colour corrections belong to the source atlas.
  ## Expression lines and vascular variation follow the fitted actor.
  block:
    static:
      validatePattern(signature)
      doAssert beard in 0'f32..1'f32
      for k in 0..2:
        doAssert tint[k] in 0'f32..2'f32 and undertone[k] in -1'f32..1'f32
    var pigment:Vec3
    {.cast(gcsafe).}:
      when signature==SkinPattern():pigment=atlas.sampleSkin(point.u,point.v)
      else:pigment=patternedPigment(atlas,point,signature.seed)
    var dye:Vec3
    for k in 0..2:dye[k]=pigment[k]*tint[k]+pigment[0]*undertone[k]
    let maturity=if point.anatomy!=nil:point.anatomy.maturity else:0.5'f32
    let visible=ease(0.08,0.26,dye[1])
    skinFinish(dye,point,response,maturity,maturity,
      beard,flush=0.06+0.04*visible,mottling=visible,pattern=signature)
