## One shared fitting room. The last two women bring their own baked rigs.
import ./adult, ./womenswear, ./nell, ./principals, ./face_range

type Candidate* {.pure.}=enum
  mira, lena, ines, jo, eden, selma, hana, orla, farah, june,
  aya, ruth, tess, zara, nia, nell, liv, rosa, corin, aven

# The final two lines of each card specify sockets (mm, degrees, lid lift,
# height and depth in mm, lid bias) and brows (weight, arch and height in mm).
func card(maturity:float32,planes:FacialStructure,features:FaceShape,
          spacing,tilt,lift,height,depth,bias:float32,
          thickness,arch,browHeight:float32):FaceDesign =
  result=faceDesign(structure=planes,shape=features,maturity=maturity,
    spacingMm=spacing,tiltDeg=tilt,lidLift=[lift,lift],
    orbit=OrbitFit(heightMm:height,depthMm:depth,lidBias:bias),
    brow=BrowStyle(thickness:thickness,archMm:arch,heightMm:browHeight),
    neck=neckShape(0.85,0.86,4))
  result.validateDesign()

const
  labels*:array[Candidate,string]=[
    "Mira Sen","Lena Hart","Ines Vale","Jo Park","Eden Reed",
    "Selma Grey","Hana Mori","Orla Byrne","Farah Dar","June Lake",
    "Aya Bell","Ruth Ward","Tess Nolan","Zara Mills","Nia Stone",
    "Nell Arvo","Liv Holm","Rosa Vega","Corin Dace","Aven Solt"]
  designs:array[Candidate.mira..Candidate.rosa,FaceDesign]=[
    faceCards[Woman.miraSen],faceCards[Woman.lenaHart],faceCards[Woman.inesVale],
    # Jo. Wide temples, small pointed chin, flat low brows.
    card(0.16,FacialStructure(breadth:0.46,temples:0.81,fullness:0.16,chinLength: -0.36,
        noseLength: -0.61,bridge: -0.66,mouthWidth: -0.27,corners:0.42,cupid: -0.49),
      FaceShape(jaw: -0.92,chin: -0.14,cheekbones:0.68,noseDepth:0.42,noseTip:0.53,lip:0.29),
      6.5,5.7,-0.14,-1.4,-0.6,0.16, 1.23,-1.7,-2.8),
    # Eden. Slender oval, open eyes and a short lifted nose.
    card(0.20,FacialStructure(breadth: -0.56,temples:0.27,fullness:0.26,chinLength: -0.48,
        noseLength: -0.45,mouthWidth:0.69,corners:0.51,cupid:0.71),
      FaceShape(jaw: -0.21,angular: -0.66,chin:0.17,noseWidth: -0.51,noseTip:0.74,
        lowerLip:0.58,lip:0.42,asymmetry: -0.16),
      -2.2,-3.8,0.22,-2.6,-1.1,0.11, 0.82,3.7,-1.9),
    # Selma. Short lower face and a broad, strongly defined chin.
    card(0.37,FacialStructure(breadth:0.03,fullness: -0.51,chinLength: -0.72,
        noseLength:0.14,bridge:0.59,mouthWidth:0.17,corners: -0.34),
      FaceShape(jaw:0.75,angular:0.51,hollow:0.37,chin:0.42,cleft:0.67,brow:0.27,
        noseTip: -0.14,noseWidth: -0.23,lip: -0.19,lowerLip: -0.26),
      0.2,0.6,0.04,-1.1,1.9,-0.15, 1.45,0.7,-4.4),
    # Hana. Long tapered lower face, soft bridge, narrow lids.
    card(0.29,FacialStructure(breadth: -0.27,temples:0.15,chinLength:0.68,fullness:0.03,
        noseLength:0.21,bridge: -0.78,mouthWidth: -0.71,corners:0.16,bowWidth:0.52),
      FaceShape(jaw: -0.96,angular: -0.36,cheekbones:0.37,noseDepth:0.34,
        noseWidth:0.29,lip:0.51,lowerLip:0.64),
      4.8,1.6,-0.15,1.4,-0.6,-0.14, 0.69,-1.3,1.4),
    # Orla. Low cheekbones, high arch, a wide upturned mouth.
    card(0.42,FacialStructure(breadth:0.72,temples: -0.54,fullness:0.68,chinLength: -0.2,
        noseLength: -0.26,bridge:0.26,mouthWidth:0.83,corners:0.69,cupid: -0.65),
      FaceShape(jaw:0.41,angular: -0.54,cheekbones: -0.49,noseWidth: -0.6,noseTip:0.32,
        smileLines:0.56,lip: -0.32,lowerLip:0.12),
      0.4,-2.7,0.12,-1,0.6,0.13, 0.66,4.3,0.6),
    # Farah. Hollow cheeks, convex bridge and full lower lip.
    card(0.46,FacialStructure(breadth: -0.13,temples: -0.31,fullness: -0.58,chinLength:0.19,
        bridge:0.92,noseLength:0.36,mouthWidth:0.35,cupid:0.43,corners:0.17),
      FaceShape(jaw:0.03,cheekbones:0.81,hollow:0.48,noseDepth: -0.62,noseWidth:0.14,
        crook:0.37,lip:0.41,lowerLip:0.81,underEye:0.23),
      3.7,4.3,0.15,2.3,1.6,0.18, 1.53,2.5,-2.8),
    # June. Round cheeks, compact nose and a long philtrum.
    card(0.56,FacialStructure(breadth:0.28,temples:0.49,fullness:0.82,aging:0.32,
        chinLength:0.16,noseLength: -0.72,mouthWidth: -0.67,corners: -0.39,philtrum:0.79),
      FaceShape(jaw: -0.19,angular: -0.43,noseTip:0.39,noseWidth:0.33,noseDepth:0.25,
        lip: -0.18,underEye:0.62,smileLines:0.42),
      -2.6,-4.8,-0.09,-1.5,0.9,0.11, 0.64,0.4,-1.6),
    # Aya. Narrow temples, broad nose, long square jaw.
    card(0.26,FacialStructure(breadth: -0.39,temples: -0.67,chinLength:0.44,
        noseLength: -0.32,bridge: -0.37,mouthWidth:0.52,cupid: -0.5,bowWidth:0.73),
      FaceShape(jaw:0.83,angular:0.47,chin:0.21,noseWidth:0.79,nostrils:0.33,
        noseDepth:0.24,lip:0.73,lowerLip:0.44),
      2.8,-1.5,0.2,1.7,-0.9,-0.1, 0.98,1.7,2.2),
    # Ruth. Tall bridge, broad cheek planes and a retruding chin.
    card(0.86,FacialStructure(breadth:0.51,fullness: -0.19,aging:0.87,chinLength: -0.12,
        noseLength:0.54,bridge:0.63,mouthWidth: -0.39,corners: -0.42,lobes:0.59),
      FaceShape(jaw: -0.51,chin: -0.44,cheekbones:0.54,hollow:0.21,noseTip: -0.29,
        lip: -0.44,lowerLip: -0.28,smileLines:0.83,underEye:0.74),
      5.1,-1.9,-0.16,0.4,1.7,0.04, 0.51,2.4,0.9),
    # Tess. Fine bridge, flared ears and a long cleft chin.
    card(0.47,FacialStructure(breadth: -0.59,temples: -0.38,chinLength:0.51,aging:0.25,
        noseLength: -0.41,earFlare:0.69,mouthWidth:0.59,corners:0.35,upperHeight: -0.34),
      FaceShape(jaw:0.12,chin:0.48,cleft:0.69,angular:0.63,noseTip:0.53,
        noseWidth: -0.67,lip: -0.19,lowerLip:0.41,asymmetry:0.24),
      1.5,5.4,-0.03,1.2,0.66,-0.16, 1.24,-1.8,-3.5),
    # Zara. Rounded jaw, close sockets, wide nasal base.
    card(0.32,FacialStructure(breadth:0.34,fullness:0.48,chinLength: -0.65,
        bridge: -0.51,mouthWidth:0.23,cupid:0.78,corners:0.43),
      FaceShape(jaw:0.04,angular: -0.77,noseWidth:0.89,noseTip:0.12,nostrils:0.42,
        lip:0.32,lowerLip:0.38,hollow: -0.25),
      -2.5,1.1,0.18,-2.5,-1.23,-0.11, 1.2,3.9,-2.2),
    # Nia. Slim, low-set eyes and full cheeks above a tiny chin.
    card(0.61,FacialStructure(breadth: -0.2,temples:0.48,fullness:0.36,aging:0.49,
        chinLength: -0.59,noseLength:0.43,bridge:0.28,mouthWidth: -0.54,corners:0.27),
      FaceShape(jaw: -0.76,chin:0.12,cheekbones:0.31,noseTip: -0.27,crook: -0.24,
        smileLines:0.61,underEye:0.36,lip:0.44),
      1.4,4.8,-0.17,-2.1,0.34,0.19, 0.86,0.9,1.1),
    nellDesign,
    # Liv. Wide forehead and eyes, tapered jaw, long lower face.
    card(0.66,FacialStructure(breadth:0.57,temples:0.71,fullness: -0.44,aging:0.64,
        chinLength:0.69,noseLength:0.18,mouthWidth:0.27,corners: -0.31,earFlare:0.41),
      FaceShape(jaw: -0.72,chin:0.32,angular:0.29,noseWidth: -0.48,underEye:0.46,
        lip: -0.49,smileLines:0.68,cheekbones:0.43),
      7.3,0.2,0.09,2.3,-0.12,0.19, 0.93,-1.1,-2.1),
    # Rosa. Strong lower face with high brows and deep sockets.
    card(0.91,FacialStructure(breadth:0.31,temples: -0.47,fullness:0.35,aging:0.94,
        chinLength:0.28,noseLength:0.36,bridge:0.21,mouthWidth:0.54,corners:0.25,lobes:0.67),
      FaceShape(jaw:0.63,angular:0.27,chin:0.33,noseWidth:0.51,noseDepth: -0.19,
        smileLines:0.89,underEye:0.77,lowerLip:0.3,asymmetry: -0.21),
      2.3,-3.3,-0.12,-0.37,2.1,-0.13, 0.58,3.61,-1.9)]

func individual(who:range[Candidate.mira..Candidate.rosa]):FaceDesign =
  ## Keep the high bun and all dimensions locked. Artist-selected pigments
  ## and weathering are independent of the geometry.
  result=designs[who]
  result.haircut=styling.haircut
  if who in {Candidate.mira,Candidate.lena,Candidate.ines,Candidate.nell}:return
  const
    dark=vec3(0.025,0.014,0.010)
    ash=vec3(0.134,0.092,0.062)
    copper=vec3(0.174,0.049,0.017)
    silver=vec3(0.31,0.29,0.26)
    hazel=vec3(0.13,0.086,0.036)
    green=vec3(0.075,0.105,0.069)
    blue=vec3(0.07,0.11,0.16)
    brown=vec3(0.055,0.024,0.011)
  let (hair,iris,tint)=case who
    of Candidate.jo:(dark,brown,vec3(0.79,0.74,0.65))
    of Candidate.eden:(copper,green,vec3(0.94,0.88,0.84))
    of Candidate.selma:(ash,blue,vec3(0.69,0.58,0.49))
    of Candidate.hana:(dark,hazel,vec3(0.6,0.51,0.47))
    of Candidate.orla:(copper,hazel,vec3(0.89,0.81,0.78))
    of Candidate.farah:(dark,green,vec3(0.39,0.31,0.21))
    of Candidate.june:(ash,blue,vec3(0.68,0.61,0.62))
    of Candidate.aya:(dark,brown,vec3(0.34,0.24,0.22))
    of Candidate.ruth:(silver,blue,vec3(0.69,0.69,0.78))
    of Candidate.tess:(vec3(0.25,0.16,0.073),green,vec3(0.78,0.70,0.62))
    of Candidate.zara:(dark,brown,vec3(0.27,0.185,0.137))
    of Candidate.nia:(vec3(0.09,0.055,0.039),brown,vec3(0.73,1.0,1.0))
    of Candidate.liv:(vec3(0.26,0.23,0.18),hazel,vec3(0.75,0.73,0.69))
    of Candidate.rosa:(silver,hazel,vec3(0.57,0.45,0.39))
    else:return
  result.hair=hair
  result.iris=iris
  result.tint=tint
  if who==Candidate.nia:result.undertone=vec3(0,0.15,0.126)
  result.brow.tint=hair*0.39+vec3(0.022,0.009,0.006)
  result.pattern=SkinPattern(seed:uint32(504+ord(who)*307),
    weathering:result.maturity*result.maturity,
    freckles:if who in {Candidate.orla,Candidate.eden,Candidate.tess}:0.91'f32 else:0.13'f32)

proc auditionFace*(who:Candidate,matched=true):CastFace =
  # Instantiate each shader with a checked constant design. Only construct
  # the chosen performer. The two independent rigs retain their own actions.
  template select(i:static[int]) =
    when i<=ord(Candidate.rosa):
      if ord(who)==i:
        const id=Candidate(i)
        if matched:return newFace(designs[id].matchedStyling(styling),femaleAdult)
        when id in {Candidate.ruth,Candidate.liv,Candidate.rosa,Candidate.june}:
          return castFromAtlas(femaleBasis,corinPigment,baseSkin,individual(id))
        elif id==Candidate.nia:
          return castFromAtlas(femaleBasis,soltPigment,baseSkin,individual(id))
        else:return newFace(individual(id),femaleAdult)
      select(i+1)
  select(0)
  let source=if who==Candidate.corin:castList[corinDace] else:castList[avenSolt]
  if matched:source.matchedStyling(newFace(styling,femaleAdult))
  else:source.withHair(styling.haircut,25000)

when isMainModule:
  import std/[os,strutils]
  import sculpt/[cinema,denoise]
  if paramCount()<5:quit "auditions DIR WIDTH SPP FIRST LAST [matched|profile|smile|blink ...]"
  let dir=paramStr(1)
  createDir(dir)
  let w=parseInt(paramStr(2))
  let cfg=take(w,parseInt(paramStr(3)),5,height=w*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for n in parseInt(paramStr(4))..parseInt(paramStr(5)):
    if n notin 1..labels.len:quit "Candidate outside roster"
    let who=Candidate(n-1)
    let actor=who.auditionFace(matched=getEnv("INDIVIDUAL")!="1")
    let id=align($n,2,'0')
    let a=actor.role.anatomy
    echo id,",",labels[who],",",a.maturity,",",1000*(a.side[1].jaw[0]-a.side[0].jaw[0]),",",
      1000*(a.side[1].seam[5][0]-a.side[0].seam[5][0]),",",1000*(a.side[0].eye[1]-a.chin[1]),",",
      1000*(a.side[1].eye[0]-a.side[0].eye[0]),",",1000*actor.role.lipClearance
    for j in 6..paramCount():
      let mode=paramStr(j)
      proc shot(t:Tick):Exposure=actor.castingPortrait(t,mode)
      expose(shot,0,cfg,finish=clean).writeFrame(dir/(mode & id))
