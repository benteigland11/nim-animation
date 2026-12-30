## Underdog's light. A low sun straight behind them, so every edge burns and every face we
## see is in shade. The shade is cool and really dark. Air glows only toward the sun. The
## street has been hosed down, which is how a film crew gets the sun to hit it twice.
import std/[math,strutils]
import sculpt/[compose,sandwake,optical_print,brawl,ragdoll,class_a_surface,industrial]
import ./[takes,sequence]
from sculpt/surface import fbm3,smoothstep
from ../crossing/avenue import urbanGlsl

const
  sunward* = unit(vec3(0.05,0.44,-1))
  hot = vec3(5.2,2.7,1.15)       # Sky round the sun.
  steel = vec3(0.62,0.80,1.02)   # Sky behind the lens. All the fill there is.
  high = vec3(0.26,0.42,0.66)

proc lowSky(eye:Point[World],ray:Direction[World],tick:Tick):Vec3 {.nimcall,gcsafe,raises:[].} =
  let d=ray.rawVec3
  let h=d[1]
  if h<0:return lerp(vec3(0.16,0.15,0.15),vec3(0.03,0.034,0.04),smoothstep(0,0.09,-h))
  let a=max(0'f32,dot(d,sunward))
  let clear=lerp(high,steel,exp(-h*3.2'f32))
  let p=(d+eye.rawVec3*(1'f32/5200))*(1.5'f32/(h+0.17'f32))
  let veil=smoothstep(-0.05,0.46,fbm3(vec3(p[0]*0.7,p[1]*1.3,p[2]*2.4),5,57))
  # Broken cloud: grey with its back to us, on fire near the sun.
  let cloud=lerp(vec3(0.42,0.49,0.58),vec3(4.4,2.4,1.15),pow(a,4))
  lerp(clear,cloud,veil*0.75*smoothstep(0.02,0.25,h))+hot*(0.55*pow(a,6)+0.9*pow(a,40))

proc lighting*():SceneLook =
  var day=defaultEnvClimate()
  day.sunDir=sunward
  day.sunColor=vec3(30,17.4,8.6)
  day.sunDiameterDeg=0.9
  day.sunKelvin=3900
  day.skyHorizon=steel
  day.skyZenith=high
  day.bounces=3
  day.film=fmAgX
  day.exposure=1.25
  day.bloom=0.06
  day.halation=0.016
  day.grain=0.006
  day.vignette=0.26
  day.contactRange=0.72
  day.extinction=vec3(0.0021,0.0026,0.0034)
  day.hazeStart=14
  SceneLook(name:"Underdog, low sun",climate:checkedClimate(day),sky:lowSky)

proc graded*(light:var Studio) =
  ## A print: blacks that are black and lean teal, highlights that lean amber, and colour
  ## held back so that only the paint and the sparks shout.
  light.gradeActive=true
  light.gradeLift=vec3(-0.0015,0,0.0015)
  light.gradeGamma=vec3(1,1,1)
  light.gradeGain=vec3(1.05,1.0,0.93)
  light.gradeContrast=1.08
  light.gradeSaturation=0.86
  light.gradeBloomThreshold=1.6

proc keyed*(a:var Sculpture,m:Bout,view:FightView,t:float32) =
  ## The big silk a crew walks along beside the action, on the lens side and up high. It
  ## draws a cool line down curved paint and opens the shade on whoever the shot is about,
  ## a third as bright as the sun's edge. Nobody sees it, and the windows hardly do.
  let (small,big)=(m.centre(true,t),m.centre(false,t))
  proc silk(a:var Sculpture,name:string,on:Vec3,off:Vec3,w,h,gain:float32) =
    let at=on+off
    let to=unit(on-at)
    a.put(root(),name,blockMesh(vec3(w,h,0.05)),enamel(vec3(0,0,0),0,1,glow=vec3(4.6,5.5,6.7)*gain).unseenLight,
      moveBy(at[0],at[1],at[2])*yaw(radians(arctan2(to[0],to[2])))*pitch(radians(-arcsin(to[1]))))
  # Up the avenue the lens is far beyond them, so the silk leads the way. At the end it is
  # on the other side of them, and so is the silk.
  let ahead=case view
    of FightView.thrown:11'f32
    of FightView.leaves: -6'f32
    else:6'f32
  a.silk("silk.small",small,vec3(8.5,7.5,ahead),6,5,1.25)
  # From low down the wet road would show it whole.
  if view!=FightView.beneath:a.silk("silk.big",big,vec3(12,8,9),12,11,0.5)

proc aired*(w:DustWake):string =
  w.dustGlsl(0.0026,ceiling=60,air=AirLight(
    shade:vec3(0.11,0.145,0.185),sunlit:vec3(3.0,1.70,0.84),
    smokeShade:vec3(0.24,0.26,0.29),smokeSunlit:vec3(3.0,1.75,0.88),focus:11))

const streetShader* = block:
  ## The avenue's shader, with standing water in the low places of the asphalt and leaves
  ## that are dusty, not lime.
  const
    road="    N=normalize(N+vec3(.065*grit,0.,.065*valueNoise3(p*96.,46u)));\n"
    leaves="    dye*=clamp(.84+spray*.86+.51*leaf,.27,1.66);\n"
  static:doAssert urbanGlsl.count(road)==1 and urbanGlsl.count(leaves)==1
  urbanGlsl.replace(road,road & """
    float level=smoothstep(.90,.985,N.y);
    float damp=level*smoothstep(-.42,.10,fbm3(vec3(p.x*.24,1.7,p.z*.09),2,88u)+.10*scar);
    float pool=level*smoothstep(.12,.46,fbm3(vec3(p.x*.24,1.7,p.z*.09),2,88u)+.04*scar);
    dye*=1.-.46*damp-.16*pool;
    rough=mix(mix(max(rough,.62),.58,damp),.09,pool); metal*=.3;
    coat=mix(mix(coat*.4,.55,damp),1.,pool); cr=mix(mix(cr,.075,damp),.03,pool);
    N=normalize(mix(N,vec3(0.,1.,0.),.55*damp+.43*pool));
""").replace(leaves,leaves & """
    dye=mix(vec3(dot(dye,vec3(.3,.6,.1))),dye,.8)*.50;
""")

proc dressed*(a:var Sculpture) =
  ## Fifty years of traffic on every wall, awning and road line.
  for p in a.pieces.mitems:
    let c=p.finish.base
    let g=p.finish.glow
    if max(g[0],max(g[1],g[2]))>0:continue
    let grey=0.3'f32*c[0]+0.59'f32*c[1]+0.11'f32*c[2]
    p.finish.base=lerp(vec3(grey*1.03,grey,grey*0.95),c,0.55)*(if grey>0.3:0.52'f32 else:0.80'f32)

proc soiled*(a:var Sculpture,first:int) =
  ## The machines have been fighting. Enamel is a shade darker and greyer than the brochure,
  ## and their lamps do not outshine the sun.
  for i in first..<a.pieces.len:
    template f:untyped=a.pieces[i].finish
    let bright=max(f.glow[0],max(f.glow[1],f.glow[2]))
    if f.glow[0]>4*f.glow[1]:f.glow=vec3(min(f.glow[0],1.5'f32),0.012,0.004) # A red lamp stays red.
    elif bright>2.4:f.glow=f.glow*(2.4'f32/bright)
    if bright>0 or f.metal>0.6:continue
    let grey=0.3'f32*f.base[0]+0.59'f32*f.base[1]+0.11'f32*f.base[2]
    f.base=lerp(f.base,vec3(grey,grey,grey),0.22)*0.92'f32

func worn(m:Bout,gt:bool,t:float32):float32 =
  ## How much the fight has cost it so far. It goes up at each blow, not between them.
  let blows=if gt: @[(hips,0.22'f32),(m.caught,0.34'f32),(m.fold,0.62'f32),(m.fold+0.45'f32,0.74'f32),(m.strike2,0.88'f32)]
            else: @[(slam,0.10'f32),(contact,0.25'f32),(contact+1.6'f32,0.40'f32),(m.strike2,0.55'f32),(m.strike2+1.1'f32,0.75'f32)]
  for (at,amount) in blows:result=max(result,amount*smoothstep(at-0.02'f32,at+0.10'f32,t))

proc battered*(a:var Sculpture,first,car:int,m:Bout,t:float32) =
  ## Paint scraped to the metal and road dust on everything, more after every blow. The big
  ## one's pieces run from `first`, the small one's from `car`.
  for i in first..<a.pieces.len:
    template f:untyped=a.pieces[i].finish
    let share=m.worn(i>=car,t)
    if share<=0 or max(f.glow[0],max(f.glow[1],f.glow[2]))>0 or f.transmission>0:continue
    if i>=car:
      f=f.scarred(share,smoothstep(m.strike2-0.01,m.strike2+0.06,t))
      if f.params[1]>0:continue # The paint has its own dust.
    elif f.program.glsl==coachPaintProgram.glsl:f.params[0]=share
    # Plain parts only lose their shine.
    f.base=lerp(f.base,vec3(0.135,0.122,0.104),0.26'f32*share)
    f.coat=f.coat*(1-0.6'f32*share)
    f.roughness=min(0.95'f32,f.roughness+0.20'f32*share)

proc lensed*(image:var Image) =
  ## An anamorphic lens: sparks, lamps and hot steel drag a line across the frame.
  var light=newSeq[Vec3](image.rgba.len)
  for i,p in image.rgba:light[i]=vec3(p[0],p[1],p[2])
  light.applyAnamorphicStreakLinear(image.width,image.height,0.09,threshold=14,coreSpan=0.02,wingSpan=0.10)
  for i,p in image.rgba.mpairs:
    for k in 0..2:p[k]=light[i][k]
