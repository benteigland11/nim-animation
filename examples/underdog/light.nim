## Underdog's light. A low sun straight behind them, so every edge burns and every face we
## see is in shade. The shade is cool and really dark. Air glows only toward the sun. The
## street has been hosed down, which is how a film crew gets the sun to hit it twice.
import std/[math,strutils,strformat]
import sculpt/[compose,sandwake,optical_print,brawl,ragdoll,class_a_surface,industrial]
import ./[takes,sequence,hours]
from sculpt/surface import fbm3,smoothstep
from ../crossing/avenue import urbanGlsl,pane

proc lowSky(eye:Point[World],ray:Direction[World],tick:Tick):Vec3 {.nimcall,gcsafe,raises:[].} =
  const table=skies
  template l:untyped=table[chosen]
  let d=ray.rawVec3
  let h=d[1]
  if h<0:return lerp(l.floor,vec3(0.03,0.034,0.04)*min(1'f32,l.floor[1]/0.15'f32),smoothstep(0,0.09,-h))
  let a=max(0'f32,dot(d,l.sun))
  let clear=lerp(l.high,l.low,exp(-h*3.2'f32))
  let p=(d+eye.rawVec3*(1'f32/5200))*(1.5'f32/(h+0.17'f32))
  let veil=smoothstep(-0.05,0.46,fbm3(vec3(p[0]*0.7,p[1]*1.3,p[2]*2.4),5,57))
  # Broken cloud: grey with its back to us, on fire near the sun.
  let cloud=lerp(l.cloud,l.burning,pow(a,4))
  lerp(clear,cloud,veil*l.cover*smoothstep(0.02,0.25,h))+l.round*(l.halo[0]*pow(a,6)+l.halo[1]*pow(a,40))

let sky=skies[chosen]
proc lighting*():SceneLook =
  var day=defaultEnvClimate()
  day.sunDir=sky.sun
  day.sunColor=sky.glare
  day.sunDiameterDeg=sky.width
  day.sunKelvin=sky.kelvin
  day.skyHorizon=sky.low
  day.skyZenith=sky.high
  day.bounces=3
  day.film=fmAgX
  day.exposure=sky.exposure
  day.bloom=sky.bloom
  day.halation=0.016
  day.grain=0.006
  day.vignette=0.26
  day.contactRange=0.72
  day.extinction=vec3(0.0021,0.0026,0.0034)
  day.hazeStart=14
  SceneLook(name:sky.name,climate:checkedClimate(day),sky:lowSky)

proc graded*(light:var Studio) =
  ## A print: blacks that are black and lean teal, highlights that lean amber, and colour
  ## held back so that only the paint and the sparks shout.
  light.gradeActive=true
  light.gradeLift=vec3(-0.0015,0,0.0015)
  light.gradeGamma=vec3(1,1,1)
  light.gradeGain=sky.gain
  light.gradeContrast=sky.contrast
  light.gradeSaturation=sky.colour
  light.gradeBloomThreshold=1.6

proc keyed*(a:var Sculpture,m:Bout,view:FightView,t:float32) =
  ## The big silk a crew walks along beside the action, on the lens side and up high. It
  ## draws a cool line down curved paint and opens the shade on whoever the shot is about,
  ## a third as bright as the sun's edge. Nobody sees it, and the windows hardly do.
  let (small,big)=(m.centre(true,t),m.centre(false,t))
  proc silk(a:var Sculpture,name:string,on:Vec3,off:Vec3,w,h,gain:float32) =
    let at=on+off
    let to=unit(on-at)
    a.put(root(),name,blockMesh(vec3(w,h,0.05)),enamel(vec3(0,0,0),0,1,glow=sky.silk*(gain*sky.fill)).unseenLight,
      moveBy(at[0],at[1],at[2])*yaw(radians(arctan2(to[0],to[2])))*pitch(radians(-arcsin(to[1]))))
  # Up the avenue the lens is far beyond them, so the silk leads the way. In the first cut the
  # lens ends on the other side of them, and so does the silk. In traffic it never crosses.
  let ahead=case view
    of FightView.thrown:11'f32
    of FightView.leaves:(when defined(busy):6'f32 else: -6'f32)
    else:6'f32
  a.silk("silk.small",small,vec3(8.5,7.5,ahead),6,5,1.25)
  when defined(busy):
    # He has the sun behind him when we come round to his face. A card held low in front of
    # him, where the broken road hides it, so that there is more to see than two eyes.
    if view==FightView.last:
      let near=smoothstep(24.2,25.6,t)
      if near>0.01:
        let head=m.pose(false,t).head
        let face=m.brow(t)
        a.silk("silk.face",face,unit(head.aim(vec3(0,0,1))+vec3(0.1,0.1,0))*3.6'f32,2.6,1.5,0.55'f32*near)
  # From low down the wet road would show it whole.
  if view!=FightView.beneath:a.silk("silk.big",big,vec3(12,8,9),12,11,0.5)
  elif defined(busy):
    # But while the lens is square to the two of them the silk is behind it, where no puddle can
    # find it, and it lifts him off the dark front of the buildings. This shot runs on from the
    # one before, so what was lit there goes down as we do and does not go out.
    let before=0.5'f32*(1-smoothstep(5.0,5.8,t))
    let square=0.75'f32*smoothstep(6.0,6.5,t)*(1-smoothstep(7.25,7.6,t))
    if before>0.01:a.silk("silk.big",big,vec3(12,8,9),12,11,before)
    elif square>0.01:a.silk("silk.big",big,vec3(13,8,2),12,11,square)

proc aired*(w:DustWake):string =
  w.dustGlsl(sky.haze,ceiling=60,air=sky.air)

const hosed = block:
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
let streetShader* = block:
  ## More of the road is under water the longer it rained.
  const (damp,pool)=("smoothstep(-.42,.10,","smoothstep(.12,.46,")
  static:doAssert hosed.count(damp)==1 and hosed.count(pool)==1
  if sky.soak==0:hosed else:
    hosed.replace(damp,&"smoothstep({-0.42-0.5*sky.soak:.3f},{0.10-0.4*sky.soak:.3f},").replace(
      pool,&"smoothstep({0.12-0.24*sky.soak:.3f},{0.46-0.24*sky.soak:.3f},")

proc workingLate(a:var Sculpture,share:float32) =
  ## Rooms with the light on, set just in front of the glass, one bay of the facade at a time.
  const (bay,floor)=(1.64'f32,3.7'f32)
  var rooms:array[3,Mesh]
  for i in 0..2:rooms[i]=Mesh()
  for p in a.pieces:
    if p.finish.shader!=pane:continue
    let v=p.mesh.vertices
    for q in countup(0,p.mesh.triangles.len-2,2):
      # Two triangles to a face of a box.
      var (lo,hi)=(vec3(1e9,1e9,1e9),vec3(-1e9,-1e9,-1e9))
      for t in [p.mesh.triangles[q],p.mesh.triangles[q+1]]:
        for k in t:
          let w=p.toWorld.apply(v[k]).rawVec3
          for c in 0..2:
            lo[c]=min(lo[c],w[c])
            hi[c]=max(hi[c],w[c])
      # Walls along the avenue that look at it.
      if hi[0]-lo[0]>0.01 or hi[1]-lo[1]<20 or abs(lo[0])>24 or lo[2]>260 or hi[2]< -420:continue
      let out0= -sgn(lo[0]).float32
      for row in 0..<int((hi[1]-lo[1])/floor):
        for column in 0..<int((hi[2]-lo[2])/bay):
          let seed=vec3(lo[0]*3.1'f32,row.float32*1.7'f32+lo[2],(column div 3).float32*2.3'f32)
          let luck=0.5'f32+0.5'f32*sin(dot(seed,vec3(12.9898,78.233,37.719)))*cos(dot(seed,vec3(4.898,7.23,23.1)))
          if luck<1-share:continue
          let (y,z)=(lo[1]+row.float32*floor+0.75'f32,lo[2]+column.float32*bay+0.12'f32)
          let m=rooms[(row*7+column div 3) mod 3]
          let at=m.vertices.len.int32
          for c in [vec3(0,0,0),vec3(0,0,bay-0.24'f32),vec3(0,floor-1.3'f32,bay-0.24'f32),vec3(0,floor-1.3'f32,0)]:
            m.vertices.add localPoint(lo[0]+out0*0.03'f32,y+c[1],z+c[2])
            m.normals.add Normal[Local](vec3(out0,0,0))
            m.uv.add [0'f32,0]
          if out0>0:m.triangles.add [[at,at+2,at+1],[at,at+3,at+2]]
          else:m.triangles.add [[at,at+1,at+2],[at,at+2,at+3]]
  for i,tint in [vec3(1.30,0.86,0.44),vec3(0.92,0.86,0.70),vec3(0.55,0.70,0.82)]:
    if rooms[i].triangles.len>0:a.put(root(),"rooms" & $i,rooms[i],enamel(vec3(0.1,0.1,0.1),0,0.3,glow=tint*0.75'f32),moveBy(0,0,0))

proc dressed*(a:var Sculpture) =
  ## Fifty years of traffic on every wall, awning and road line.
  for p in a.pieces.mitems:
    let c=p.finish.base
    let g=p.finish.glow
    if max(g[0],max(g[1],g[2]))>0:
      if sky.lamps!=1:p.finish.glow=g*(if g[0]>5*g[1]:min(sky.lamps,3) elif g[0]>3:sky.lamps else:pow(sky.lamps,0.3'f32))
      continue
    let grey=0.3'f32*c[0]+0.59'f32*c[1]+0.11'f32*c[2]
    p.finish.base=lerp(vec3(grey*1.03,grey,grey*0.95),c,0.55)*min(1'f32,(if grey>0.3:0.52'f32 else:0.80'f32)*sky.walls)
  if sky.rooms>0:a.workingLate(sky.rooms)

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
