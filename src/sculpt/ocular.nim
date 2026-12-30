## Projected eyes. All lengths are in local metres. The wet surface
## reflects scene lights independently of the recessed iris pigment.
import std/math
import ./api
from ./effects import noise3
export api

type EyeFinish* = enum clearFilm, softFilm

func pupilResponse*(reading:LightReading):float32 {.raises:[].} =
  ## Equilibrium response to linear scene light, in units of a 5 mm pupil.
  ## Calibration for the studio's relative radiance scale, not clinical lux.
  if not reading.valid:return 1
  0.61'f32+0.59'f32/(1+max(reading.level,0'f32)*0.61'f32)

func irisSample*(surface,normal,view:Vec3):Vec3 {.raises:[].} =
  ## Trace the refracted camera ray inside the front cap to the iris plane.
  ## All directions point outwards in eye space, units are metres.
  const eta = 1'f32/1.376'f32
  let cosI = clamp(dot(normal,view),0'f32,1'f32)
  let cosT = sqrt(1-eta*eta*(1-cosI*cosI))
  let ray = normal*(eta*cosI-cosT)-view*eta
  let t = max(0'f32,surface[2]-0.01115'f32)/max(0.16'f32,-ray[2])
  surface+ray*t

func irisDye(base,spot,key:Vec3,r,pupilScale,phase,span:float32):Vec3 {.raises:[].} =
  # Material coordinates stretch between the pupil and fixed outer ring.
  # Sampling in cos/sin space keeps fibres continuous across the angle seam.
  let pupil=0.00249'f32*clamp(pupilScale,0.25'f32,1.6'f32)
  let dx=spot[0]+0.00011'f32*(phase-0.5)
  let dy=spot[1]-0.000075'f32
  let radius=sqrt(dx*dx+dy*dy)
  let a=arctan2(dy,dx)
  let x=cos(a)
  let y=sin(a)
  let t=clamp((radius-pupil)/(0.00552'f32-pupil),0'f32,1'f32)
  let seed=phase*37
  let warp=noise3(vec3(x*6,y*6,seed+t*2))-0.5
  let ray=vec3(x-y*warp*0.16,y+x*warp*0.16,0)
  template fibre(freq:static[int],turns:float32):float32 =
    noise3(vec3(ray[0]*freq,ray[1]*freq,seed+t*turns))-0.5'f32
  let broad=fibre(9,1.3)
  let strands=fibre(27,2.4)
  let fine=fibre(68,3.8)*ease(0.00038,0.00008,span)
  let border=0.29+0.19*broad+0.085*strands
  let inner=ease(border+0.11,border-0.08,t)
  let holes=ease(0.12,0.39,warp+0.24*strands)*ease(0.34,0,abs(t-border))
  let band=1-0.56*ease(0.00441,0.00592,r+0.00031*broad)
  when defined(sculptProduction):
    let open=ease(-0.000058,0.000089,radius-pupil+0.000055*strands)
  else:
    # The pigmented ruff follows the pupil in metres. The scalloped
    # collarette follows the stretching stroma. Both soften at distance.
    let edge=radius-pupil+0.000106*broad+0.000072*strands
    let footprint=clamp(span*0.47,0.000075'f32,0.00041'f32)
    let opening=ease(-footprint,footprint,edge)
    let ruff=ease(0.00029+footprint,0.000032,edge+0.00017*warp)
    let detail=ease(0.0007,0.00019,span)
    let ridge=ease(0.125,0.012,abs(t-border+0.059*warp))
    let open=opening*(1-detail*0.63*ruff)*(1+detail*ridge*(0.32+0.52*strands))
  # A cupped iris returns more incident light on the side opposite the
  # source. Modulate pigment only, preserving highlight and shadow transport.
  let across=clamp(key[0]*x+key[1]*y,-1'f32,1'f32)
  let depth=1-0.68*across*ease(0.16,0.63,t)
  let threads=1.03+0.74*broad+0.81*strands+0.59*fine
  let stroma=base*(1-0.17*inner)+vec3(0.045,0.025,0.008)*inner
  stroma*(open*band*depth*threads*(1-0.73*holes))

func shadeEye*(p:ShadingPoint,s:var SurfaceResponse,pupilScale:float32,finish=clearFilm) {.raises:[].} =
  ## Explicit pupilScale always wins. The cast passes pupilResponse by default.
  let q=p.local.rawVec3
  let r=sqrt(q[0]*q[0]+q[1]*q[1])
  let v=apply(p.worldToLocal,p.view).rawVec3
  let n=apply(p.worldToLocal,Direction[World](p.normal.rawVec3)).rawVec3
  let spot=irisSample(q,n,v)
  let key=apply(p.worldToLocal,Direction[World](p.light.moment)).rawVec3
  # A custom shader may keep the sphere's ordinary varying UVs. Only a
  # metered globe encodes its constant identity seed in U.
  let phase=if p.light.valid:p.u else:0.5'f32
  let mottling=noise3(spot*871+vec3(0,0,phase*11))-0.5
  let white=ease(0.00543,0.00676,r+0.00023*mottling)
  var iris:Vec3
  if white<1:iris=irisDye(s.dye,spot,key,r,pupilScale,phase,p.pixelSpan)
  let rim=ease(0.0061,0.0118,r)
  let vessels=noise3(vec3(q[0]*293,q[1]*1340,q[2]*317+phase*14))
  let red=rim*(0.74+0.32*mottling+0.58*ease(0.68,0.88,vessels))
  when defined(sculptPristine):
    let white0=vec3(0.322,0.295,0.264)
  else:
    # In photographs eye whites average L* 47 (38 to 57 with age), a* 3.8 and
    # b* 8.7, beside skin near 60 (Journal of Cosmetic Science 73(6)). Lids and
    # lashes already shade the globe, so the tissue itself is far paler. Nearer
    # grey it looks blue in a face, and darker it looks like mud.
    let white0=vec3(0.665,0.572,0.482)
  let sclera=white0*(0.97+0.057*mottling)-
    vec3(0.078,0.155,0.146)*red
  let above=p.varying[0]
  let below=p.varying[1]
  when defined(sculptPristine):
    let upper=0.21+0.79*ease(-0.00065,0.0059,above)
    let lower=0.48+0.52*ease(-0.0001,0.00175,below)
  else:
    # The renderer casts the lid's shadow. This is only the wet contact line.
    let upper=0.50+0.50*ease(-0.0004,0.0024,above)
    let lower=0.62+0.38*ease(-0.0001,0.0012,below)
  let contact=if p.varying[2]>0.5: upper*lower else:1'f32
  s.dye=(iris*(1-white)+sclera*white)*contact
  case finish
  of clearFilm:
    s.roughness=0.14+0.151*white
    s.coat=0.84-0.56*white
    s.coatRoughness=0.079+0.09*white
  of softFilm:
    s.specularFromIor=true
    s.ior=1.336
    let f=(s.ior-1)/(s.ior+1)
    s.cornealF0=f*f
    when defined(sculptProduction):
      s.roughness=0.218+0.21*white
    else:
      s.roughness=0.152+0.276*white
    s.coat=0.047-0.036*white
    s.coatRoughness=0.119+0.17*white

when defined(animWithGl):
  import ./hit_program
  const irisHelpers* = """
vec3 irisSample(vec3 h_surface,vec3 h_normal,vec3 h_view) {
""" & hitBody(irisSample) & """
}
vec3 irisDye(vec3 h_base,vec3 h_spot,vec3 h_key,float h_r,float h_pupilScale,float h_phase,float h_span) {
""" & hitBody(irisDye) & """
}
"""
  const projectedEyeBody* = hitBody(shadeEye)
