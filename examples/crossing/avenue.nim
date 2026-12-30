## A financial district on a rectangular grid. Batch the street furniture by finish.
import std/math
import sculpt/[compose,surface,finishbatch]
from sculpt/motion import variation,draw
import ./sedan


type Stock=enum black,iron,stone,ivory,brass,cement,glass,marine,bronze,lit,bulb,asphalt,amber,snow,stop,green,sign,leafDark,leaf,tip,soil,window,navy,pearl,cab,rubber,rim,art
proc pavement*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=r.dye*(1+0.32*valueNoise3(p.position.rawVec3*85,71))
proc pane*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=r.dye*(1+0.18*valueNoise3(p.position.rawVec3,91))
proc crownDye*(p:ShadingPoint,r:var SurfaceResponse) {.gcsafe,raises:[].} =
  r.dye=r.dye*(1+0.63*valueNoise3(p.position.rawVec3*28,108))
const urbanGlsl* = """
void evalProceduralMaterial(uint id,vec3 p,vec3 lp,inout vec3 dye,
    inout float rough,inout float metal,inout float coat,inout float cr,inout vec3 N) {
  if(id==1u){
    float grit=valueNoise3(p*124.,67u);
    float scar=fbm3(p*vec3(2.1,1.,0.48),4,145u);
    float patches=fbm3(p*.19,4,62u)+.28*scar;
    float oil=smoothstep(-.23,.42,patches);
    float r=abs(mod(p.x,3.65)-1.825);
    float track=1.-smoothstep(.03,.54,abs(r-.88+scar*.095));
    float joint=1.-smoothstep(.006,.024,abs(mod(p.z+scar*.05,7.)-3.5));
    dye*=max(.2,1.+.54*grit+.27*scar+.23*patches-.16*track-.45*joint);
    rough=clamp(.56+.135*grit-.06*track-.32*oil,.17,.74);
    coat=.39*oil+.06; cr=.11+.1*scar;
    N=normalize(N+vec3(.065*grit,0.,.065*valueNoise3(p*96.,46u)));
  }
  if(id==3u){
    float spray=valueNoise3(p*22.3,108u);
    float leaf=valueNoise3(p*9.1,342u);
    dye*=clamp(.84+spray*.86+.51*leaf,.27,1.66);
    N=normalize(N+vec3(.41*spray,.33*leaf,.35*valueNoise3(p*31.,635u)));
  }
  if(id==2u){
    float x=abs(N.x)>.5?p.z:p.x;
    vec3 bay=vec3(floor(x/1.64),floor((p.y-.28)/3.7),floor(abs(p.z)+abs(p.x)-abs(x)));
    float a=valueNoise3(bay*3.8,127u);
    float b=valueNoise3(bay*2.2,425u);
    vec2 uv=fract(vec2(x/1.64,(p.y-.28)/3.7));
    float edge=step(.963,uv.x)+step(.92,uv.y);
    dye*=max(.2,1.+a*.56+.28*b);
    dye+=vec3(.21,.161,.107)*step(.65,b)*step(uv.y,.67);
    if (uv.y<.24) dye*=.49;
    if(edge>.5){dye*=.21;rough=.4;}
    N=normalize(N+vec3(a,b,a)*.012);
  }
}
"""
let finish:array[Stock,Finish]=[
  enamel(hexColor("#191e24"),0.31,0.48),enamel(hexColor("#475462"),0.76,0.28),
  enamel(hexColor("#80766a"),0.13,0.61),enamel(hexColor("#c6bca6"),0.18,0.51),
  enamel(hexColor("#aa7641"),0.69,0.28),enamel(hexColor("#908879"),0,0.71),
  enamel(hexColor("#7697ac"),0.71,0.096,coat=0.67).coated(shader=pane),
  enamel(hexColor("#39647b"),0.66,0.145,coat=0.66).coated(shader=pane),
  enamel(hexColor("#706b64"),0.65,0.163,coat=0.66).coated(shader=pane),
  enamel(vec3(0.38,0.26,0.11),glow=vec3(1.32,1.02,0.71)),
  enamel(vec3(0.83,0.8,0.76),glow=vec3(4,3.63,2.92)),
  enamel(vec3(0.045,0.052,0.060),0.11,0.49).coated(shader=pavement),
  enamel(hexColor("#eba92e"),0.15,0.44),enamel(hexColor("#d7d5c7"),0.04,0.47),
  enamel(vec3(0.78,0.04,0.01),glow=vec3(6.35,0.16,0.04)),
  enamel(hexColor("#066d62"),0.14,0.38),enamel(hexColor("#914523"),0.18,0.56),
  enamel(hexColor("#233622"),0,0.86).coated(shader=crownDye),enamel(hexColor("#4c6929"),0,0.74).coated(shader=crownDye),
  enamel(hexColor("#839341"),0,0.72).coated(shader=crownDye),enamel(hexColor("#4d3930"),0,0.79),
  enamel(hexColor("#243947"),0.69,0.085,coat=0.83),
  enamel(hexColor("#203044"),0.39,0.22,coat=0.76),
  enamel(hexColor("#bac0c0"),0.21,0.23,coat=0.68),
  enamel(hexColor("#ed9c18"),0.19,0.24,coat=0.58),
  enamel(hexColor("#141414"),0.01,0.76),enamel(hexColor("#a6abb1"),0.69,0.29),
  enamel(hexColor("#db5029"),0.11,0.38)]
let roadTop*:Finish=finish[asphalt]
proc city*(cut:array[2,array[2,float32]]=[[0'f32,0],[0'f32,0]],parked=true):Sculpture =
  ## `parked=false` leaves the kerbs empty, for a film that brings its own cars.
  ## Cut leaves a hole in the asphalt from low x, z to high x, z for a road that breaks.
  batchSet(finish,"district",box,mountShape):
    include curb
    let (lo,hi)=(cut[0],cut[1])
    if hi[0]>lo[0] and hi[1]>lo[1]:
      box(asphalt,0,-0.12,(lo[1]-1390)/2,940,0.24,lo[1]+1390)
      box(asphalt,0,-0.12,(hi[1]+1390)/2,940,0.24,1390-hi[1])
      box(asphalt,(lo[0]-470)/2,-0.12,(lo[1]+hi[1])/2,lo[0]+470,0.24,hi[1]-lo[1])
      box(asphalt,(hi[0]+470)/2,-0.12,(lo[1]+hi[1])/2,470-hi[0],0.24,hi[1]-lo[1])
    else:box(asphalt,0,-0.12,0,940,0.24,2780)
    for side in [-1'f32,1]:corner(side,parked)
    for k in -15..10:
      let c=k.float32*84+42
      for side in [-1'f32,1]:
        let near=abs(c)<50
        let depth=if near:26'f32 else:61'f32
        let mid=c+sgn(c).float32*(if near:17.5'f32 else:0'f32)
        let edge=side*11.2
        box(cement,side*42,0.085,mid,61.5,0.17,depth)
        box(ivory,edge,0.112,mid,0.24,0.216,depth)
        for n in -9..9:
          box(stone,side*13.3,0.172,mid+depth*n.float32/19,4.1,0.008,0.031)
        # Distinct towers with podiums, double-height lobbies and setback crowns.
        for q in [-1,1]:
          let seed=abs(k*37+q*61+int(side)*82+800)
          let stonework=[ivory,iron,brass,stone,black][seed mod 5]
          let skin=[marine,glass,bronze,glass][seed mod 4]
          let z=mid+depth*0.25*q.float32
          let half=depth*0.25-0.31
          let floors=14+(seed*17 mod 33)
          let h=3.7*floors.float32
          let x=16.5+float32(seed mod 3)
          box(skin,side*(x+15),7.6+h/2,z,30,h,2*half)
          box(stonework,side*(x+16),8+h,z,26,1.2,half*1.85)
          box(iron,side*(x+17),10+h,z,17,5,half*1.4)
          for j in 0..floors:
            let y=7.65+j.float32*3.7
            let band=if j mod 8==0:0.73'f32 elif seed mod 2==0:0.22'f32 else:0.099'f32
            box(stonework,side*(x+14.95),y,z,30.33,band,2*half+0.33)
          for j in -6..6:
            let u=j.float32/6
            let w=if j mod 3==0:0.35'f32 else:0.091'f32
            box(stonework,side*(x-0.17),7.6+h/2,z+half*u,0.41,h,w)
            if abs(c)<215:
              for endcap in [-1'f32,1]:
                box(stonework,side*(x+15+14.83*u),7.6+h/2,z+endcap*(half+0.12),w,h,0.34)
          box(stonework,side*31,7.15,z,32,1,2*half+0.56)
          box(marine,side*31,3.35,z,29,6.7,2*half)
          for j in -8..8:
            let t=z+half*j.float32/8
            box(black,side*16.36,3.35,t,0.22,6.7,0.082)
            if j mod 4==0:
              box(stonework,side*15.44,3.35,t,1.27,6.7,0.71)
              box(iron,side*15.44,0.54,t,1.39,0.82,0.84)
            elif (j+seed) mod 4==1:
              box(lit,side*16.27,3.09,t,0.12,3.65,0.51)
            if abs(j)<2:box(brass,side*16.21,1.7,t,0.1,3,0.13)
          box(black,side*14.53,4.34,z,3.95,0.36,half*0.97)
          box(lit,side*12.53,4.29,z,0.066,0.086,half*0.94)
          for j in [-1'f32,1]:
            box(brass,side*16.25,3.49,z+j*half*0.59,0.42,0.12,half*0.66)
            box(stonework,side*31,3.38,z+j*half,32,6.7,0.5)
            for b in 1..6:box(black,side*31,0.77*b.float32,z+j*(half+0.26),32,0.037,0.03)
            if abs(c)<135:
              for bay in 0..7:
                let face=z+j*(half+0.33)
                let sx=side*(18.6+bay.float32*3.13)
                box(marine,sx,2.65,face,2.87,4.86,0.14)
                box(iron,sx,2.65,face,0.12,4.86,0.18)
                box(brass,sx,3.72,face,2.99,0.14,0.21)
                box(lit,sx,4.91,face,2.47,0.072,0.16)
        let route=abs(c)<221 or (c>340 and c<744) or (c< -735 and c> -1160)
        if route:
          if not near:laneArrow(side*5.48,mid+side*17,side)
          let id=2*(k+16)+ord(side>0)
          for j in [-1'f32,1]:
            let u=mid+j*depth*0.276
            if not (side>0 and c> -100 and c<0):
              elm(side*12.04,u,id*10+int(j))
            if parked and (side<0 or c< -185 or c>210) and not (k== -11 and side<0 and j<0):
              let body=[navy,pearl,navy,cab,pearl,bronze][(id+int(j)+6) mod 6]
              sedan(side*9.42,u-j*1.05,(if side>0:PI.float32 else:0'f32),body)
              if not near and (id+int(j)) mod 3!=0:
                sedan(side*9.46,u-j*7.34,(if side>0:PI.float32 else:0'f32),[cab,navy,pearl][id mod 3])
          if not near:
            kiosk(side*12.52,mid+9.83*side,[green,sign,iron][id mod 3])
            for a in [-1'f32,1]:
              canopy(side*16.06,mid+a*depth*0.14,-side*1.570796,[green,sign,navy][id mod 3])
        # Lanterns, hydrants, banners and signals stay on the sidewalk.
        for j in -1..1:
          let z=mid+j.float32*(depth/2-1)
          box(iron,side*11.79,3.95,z,0.135,7.9,0.135)
          box(black,side*11.79,0.61,z,0.29,0.97,0.29)
          box(iron,side*10.55,7.81,z,2.62,0.092,0.106)
          box(black,side*9.34,7.79,z,1.48,0.17,0.39)
          box(bulb,side*9.34,7.69,z,1.26,0.043,0.32)
          box(if k mod 2==0:sign else:green,side*11.79,5.4,z+0.54,0.039,2.75,0.94)
          for step in 0..2:box(snow,side*11.79,4.35+step.float32*0.16,z+0.54,0.054,0.074,0.74)
          if j==int(side) and (not near or z*side>0):
            box(iron,side*8.09,6.62,z,7.43,0.14,0.15)
            box(green,side*9,6.37,z,2.65,0.57,0.16)
            # White enamel 8 AVE stencil on both faces.
            const glyphs=[[14,17,17,14,17,17,14],[14,17,17,31,17,17,17],
              [17,17,17,17,17,10,4],[31,16,16,30,16,16,31]]
            for g,rows in glyphs:
              for row,bits in rows:
                for column in 0..4:
                  if (bits and (16 shr column))!=0:
                    let sx=0.054*(float32(g*6+column+ord(g>0)*2)-12)
                    box(snow,side*9+side*sx,6.37+0.052*(3-row).float32,z+side*0.085,0.055,0.053,0.018)
            for lamp in [4.6'f32,7.1]:
              box(amber,side*lamp,5.98,z,0.51,1.39,0.39)
              box(black,side*lamp,5.98,z,0.42,1.32,0.41)
              for i in -1..1:
                box(if i==1:stop else:iron,side*lamp,5.98+0.42*i.float32,z,0.246,0.246,0.451)
          box(sign,side*12,0.55,z-0.91,0.29,0.79,0.29)
          box(iron,side*12,0.77,z-0.91,0.41,0.19,0.35)
        for j in -5..5:
          box(iron,side*12,0.59,mid+j.float32*1.35,0.11,0.85,0.11)
        for j in [-1'f32,1]:
          box(snow,side*10.6,0.005,mid,0.124,0.01,depth)
          for i in -3..3:
            box(snow,side*(5.47+1.825*j),0.006,mid+i.float32*depth/7,0.144,0.011,2.78)
          let zebra=mid+j*(depth/2-2)
          for i in 0..10:box(snow,side*(0.56+i.float32),0.007,zebra,0.46,0.014,2.85)
          box(snow,side*5.57,0.007,zebra-j*2.37,10.62,0.014,0.37)
        box(amber,side*0.147,0.005,mid,0.092,0.01,depth)
    for side in [-1'f32,1]:
      for k in 0..7:
        let x=side*(68+25*abs(k).float32)
        let z=k.float32*24
        let h=29+((k+20)*37 mod 97).float32
        for j in [-1'f32,1]:
          let t=j*(abs(z)+31.6)
          box(if k mod 2==0:glass else:bronze,x,h/2,t,24,h,25)
          for n in 0..int(h/3.7):box(iron,x,n.float32*3.7,t,24.3,0.17,25.3)
      for k in -4..4:
        let h=115+(k+4).float32*9
        box(marine,k.float32*31,h/2,(if side<0: -1270'f32 else:940'f32),29,h,35)
      for k in -5..5:
        if k==0:continue
        let h=51+float32((k+9)*23 mod 97)
        box(glass,side*214,h/2,k.float32*29,32,h,28)
      for j in -11..11:box(snow,side*13.65,0.008,j.float32*1.21,2.32,0.015,0.53)
      for j in -2..2:
        if j!=0:box(amber,side*48,0.009,j.float32*0.113,67,0.015,0.052)
      for n in 0..6:
        let x=side*(56+31*n.float32)
        let h=(73+((n+4)*41 mod 127)).float32
        for z in [-1'f32,1]:
          let mid=z*(27+n.float32*1.73)
          box([glass,marine,glass][n mod 3],x,h/2,mid,29,h,24)
          for j in 0..int(h/3.76):
            box(iron,x,j.float32*3.76,mid,29.4,0.16,24.6)
          for j in -4..4:
            box(iron,x+3.48*j.float32,h/2,mid,0.21,h,24.6)
        for i in -4..4:
          let t=i.float32*29
          let tall=h*(1+0.31*sin(t))
          box(glass,side*(68+32*n.float32),tall/2,t+210,tall*0.15,tall,27)
      # Stepped limestone clock tower at the end of the cross street.
      for n in 0..4:
        let h=73+13*n.float32
        let w=41-7*n.float32
        box(ivory,side*267,h/2,-17,w,h,w)
        for i in -3..3:
          box(marine,side*267,h/2,-17+i.float32*w/8,w+0.33,h-1.68,w/11)
      box(brass,side*267,132,-17,0.59,24,0.59)
      for n in -5..5:
        let z=n.float32*81
        for j in 0..3:
          let height=float32(64+(j*43+n*5+53) mod 117)
          let x=side*(74+28*j.float32)
          box([bronze,marine,glass,glass][j],x,height/2,z+40,26,height,36)

const
  horizon = vec3(1.44,1.85,2.24)
  zenith = vec3(0.41,0.93,1.84)
  keyDirection = unit(vec3(0.128,1.62,-1))

proc avenueSky(eye:Point[World], ray:Direction[World], tick:Tick):Vec3 {.nimcall,gcsafe,raises:[].} =
  # White sun through a thin high veil. The narrow strip of sky between
  # towers is also the overhead soft source seen by the cars' clearcoat.
  let d=ray.rawVec3
  let h=d[1]
  if h<0:return lerp(horizon,vec3(0.12,0.15,0.18),smoothstep(0,0.09,-h))
  let p=(d+eye.rawVec3*(1'f32/4800))*(1.75'f32/(h+0.19'f32))
  let veil=smoothstep(-0.03,0.37,fbm3(vec3(p[0],p[1]*1.4,p[2]*2.2),4,38))
  let a=max(0'f32,dot(d,keyDirection))
  let blue=lerp(zenith,horizon,exp(-h*5.4'f32))
  let clouds=lerp(blue,vec3(2.92,3.18,3.46),veil*smoothstep(0.03,0.47,h))
  clouds+vec3(1.0,0.93,0.83)*(1.46*pow(a,4)+6.2*pow(a,52))

proc avenueDay*():SceneLook =
  var day=defaultEnvClimate()
  day.sunDir=keyDirection
  day.sunColor=vec3(11.7,9.42,7.28)
  day.sunDiameterDeg=0.89
  day.sunKelvin=5520
  day.skyHorizon=horizon
  day.skyZenith=zenith
  day.bounces=3
  day.film=fmAgX
  day.exposure=1.72
  day.bloom=0.038
  day.halation=0.008
  day.grain=0
  day.vignette=0.09
  day.contactRange=0.72
  day.extinction=vec3(0.00175,0.00205,0.00255)
  day.hazeStart=16
  SceneLook(name:"Avenue daylight",climate:checkedClimate(day),sky:avenueSky)
