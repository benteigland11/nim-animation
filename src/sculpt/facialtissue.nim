## Mesoscopic relief on an adult cast mesh. All coordinates are local metres.
## Fit once on welded rest geometry, before UV islands split. A region's
## normal offsets have zero first-order signed volume on the bind mesh.
import std/math
from ./api import ease
import ./facialfit
import ../../cg/modeling_balanced_relief_nim/src/balanced_relief_lib
export facialfit

type
  TissueRegion* = enum lowerLid, cheekPad, nasalWing, lipCorner
  TissueProfile* = object
    gain:array[TissueRegion,float32]
  TissueLoad* = array[2,array[TissueRegion,float32]]
  Patch = object
    index:int
    offset:Vec3
  TissueMap* = ref object
    owner:ref FaceAnatomy
    count:int
    patches:array[2,array[TissueRegion,seq[Patch]]]

func tissueProfile*(lids=1'f32,cheeks=1'f32,wings=1'f32,corners=1'f32):TissueProfile =
  ## Gain per bilateral pair. A zero-initialized profile bypasses all relief.
  result.gain=[lids,cheeks,wings,corners]
  for value in result.gain:
    if not (value>=0 and value<=1.5):
      raise newException(ValueError,"Expected tissue gain in 0..1.5")

const naturalTissue* = tissueProfile()


func cheekCompartments*(s:FaceSide,q:Vec3,maturity:float32):
    tuple[malar,medial,buccal,hollow:float32] =
  ## Smooth shape proxies in the fitted face, shared by the geometry and
  ## optical thickness. A fuller cheek fills in the submalar hollow.
  let hand=if s.cheek[0]<s.seam[0][0]: -1'f32 else:1'f32
  let width=clamp(abs(s.temple[0]-s.wing[0]),0.023'f32,0.045'f32)
  let height=clamp(s.highCheek[1]-s.seam[5][1],0.032'f32,0.060'f32)
  let front=ease(-0.022,-0.008,q[2]-s.cheek[2])*
    ease(0.002,0.011,hand*(q[0]-s.seam[0][0]))
  if front<=0:return
  let x=hand*(q[0]-s.highCheek[0])/width
  let y=(s.highCheek[1]-q[1])/height
  let descent=maturity*(1-s.fullness)
  template dome(u,v,w,h:float32):float32 =
    front*exp(-1'f32*((u)/w)^2-((v)/h)^2)
  result.malar=dome(x,y+0.26*x-0.10-0.13*descent,0.49,0.24)
  let border=(abs(q[0])-s.smileFold(q[1]).x)/width
  result.medial=dome(border-0.205,y-0.43-0.18*descent,0.23,0.39)
  let low=hand*(q[0]-s.lowCheek[0])/width
  result.buccal=dome(low-0.025,y-0.76-0.16*descent,0.41,0.34)
  result.hollow=dome(x-0.27,y+0.17*x-0.54,0.40,0.28)

func masks(side:FaceSide,q:Vec3,hand,age:float32):array[TissueRegion,tuple[up,down:float32]] =
  # Follow each lid and mouth independently. Fade behind the outer skin,
  # through the midline, and along both sealing surfaces.
  let x=q[0]
  let y=q[1]
  let edge=side.seam[5]
  let span=abs(side.lower[8][0]-side.lower[0][0])
  let scale=clamp(span/0.022,0.78'f32,1.25'f32)
  let lip=side.lipSection(x)
  let lid=side.lidSection(x)
  let depth=ease(-0.015,-0.004,q[2]-side.cheek[2])
  let below=(lid.lower-y)/scale
  let free=depth*ease(0.002,0.0055,below)*ease(0.004,0.015,hand*(x-side.seam[0][0]))*
    max(ease(0.002,0.006,abs(y-lip.centre)),ease(1.04,1.28,lip.extent))
  if free<=0:return
  template bell(dx,dy,w,h:float32):float32 =
    exp(-1'f32*((dx)/(scale*w))^2-((dy)/(scale*h))^2)
  # Static indexing checks each declaration and avoids dynamic dispatch.
  template pair(zone:static[TissueRegion],rise,sink:float32) =
    result[zone]=(free*(rise),free*(sink))
  let u=hand*(x-side.eye[0])
  let arc=below-0.001*age-0.17*u
  # Spread the return across the upper cheek. The narrow lid roll already
  # occupies the first few millimetres immediately below the lashes.
  pair lowerLid, bell(u+0.001,arc*scale-0.0061,0.014,0.0052),
    bell(u+0.003,arc*scale-0.0132,0.017,0.0071)
  when defined(sculptProduction):
    let pad=side.highCheek*0.68+side.cheek*0.32
    let dy=y-pad[1]-0.32*hand*(x-pad[0])
    pair cheekPad, bell(x-pad[0],dy,0.018,0.011),
      bell(x-side.lowCheek[0]-hand*0.006,y-side.lowCheek[1]+0.005,0.017,0.017)
  else:
    let fat=side.cheekCompartments(q,age)
    # The malar pad and fold sit on the same continuous cheek. Return
    # volume below the cheekbone and at the outside of the mobile pad.
    let mass:float32=0.87*fat.malar+(0.51+0.22*age)*fat.medial+0.62*side.fullness*fat.buccal
    let returnArea:float32=(1-0.62*side.fullness)*fat.hollow+
      0.60*bell(x-side.lowCheek[0]-hand*0.009,y-side.lowCheek[1]+0.012,0.017,0.019)
    pair cheekPad,mass,returnArea
  let wing=hand*(x-side.wing[0])
  let height=y-side.wing[1]
  pair nasalWing, bell(wing+0.003,height-0.003,0.0049,0.0058),
    bell(wing+0.27*height-0.0028,height-0.004,0.0041,0.008)
  let fold=side.smileFold(y)
  let d=abs(x)-fold.x
  pair lipCorner, bell(d-0.006,y-edge[1]-0.004,0.008,0.014),
    bell(d+0.001,y-edge[1]-0.005,0.0052,0.013)

func reliefFrame(rest:Mesh):tuple[gradient:seq[Vec3],area:seq[float32]] =
  # Signed volume derivative on the rest triangles. Its magnitude is
  # the area weight and its direction is the outward normal.
  result.gradient=newSeq[Vec3](rest.vertices.len)
  for f in rest.triangles:
    let a=rest.vertices[f[0]].rawVec3
    let g=cross(rest.vertices[f[1]].rawVec3-a,rest.vertices[f[2]].rawVec3-a)*(1'f32/6)
    for k in f:result.gradient[k]=result.gradient[k]+g
  result.area=newSeq[float32](rest.vertices.len)
  for k,g in result.gradient:result.area[k]=length(g)

func bindTissue*(rest:Mesh,fit:ref FaceAnatomy,profile=naturalTissue):TissueMap =
  if fit==nil or profile==default(TissueProfile):return nil
  rest.validate()
  if rest.triangles.len==0:raise newException(ValueError,"Tissue requires a triangle mesh")
  let n=rest.vertices.len
  result=TissueMap(owner:fit,count:n)
  let (gradient,area)=reliefFrame(rest)
  for i,s in fit.side:
    let hand=2*i.float32-1
    let age=fit.maturity
    # Keep gains indexed by name even when the region enum changes.
    let peaks:array[TissueRegion,float32]=[
      lowerLid:float32(0.00049'f32+0.00067*age),
      cheekPad:float32(0.00095+0.00088*s.fullness),
      nasalWing:0.00073'f32,
      lipCorner:float32(0.00055+0.00070*age)]
    var up,down:array[TissueRegion,seq[float32]]
    for r in TissueRegion:
      up[r]=newSeq[float32](n)
      down[r]=newSeq[float32](n)
    for k,p in rest.vertices:
      let fields=masks(s,p.rawVec3,hand,age)
      for r in TissueRegion:
        up[r][k]=fields[r].up
        down[r][k]=fields[r].down
    for r in TissueRegion:
      if profile.gain[r]==0:continue
      let offset=balancedRelief(area,up[r],down[r],profile.gain[r]*peaks[r])
      for k,h in offset:
        if h!=0:
          result.patches[i][r].add Patch(index:k,offset:gradient[k]*(h/area[k]))

proc applyTissue*[T:Vec3|Point[Local]](layer:TissueMap,fit:ref FaceAnatomy,points:var seq[T],
                  load=default(TissueLoad)) =
  ## The load is additional contraction, zero at rest. Do not integrate
  ## across samples. Each evaluation starts from freshly posed geometry.
  if layer==nil:return
  if layer.owner!=fit or points.len!=layer.count:
    raise newException(ValueError,"Tissue requires the bound face and subdivision")
  for half in load:
    for amount in half:
      if not (amount>=0 and amount<=1):raise newException(ValueError,"Invalid tissue load")
  for i,regions in layer.patches:
    for r,patches in regions:
      let drive=1+load[i][r]
      for p in patches:
        let delta=p.offset*drive
        when T is Vec3:points[p.index]=points[p.index]+delta
        else:points[p.index]=Point[Local](points[p.index].rawVec3+delta)

type
  LidProfile* = object
    upper,lower:float32
  LidDrive* = object
    blink*,squeeze*,wide*:float32
  LidBand = enum plate,hood,roll
  LidMap* = ref object
    owner:ref FaceAnatomy
    count:int
    bands:array[2,array[LidBand,seq[Patch]]]
  Fold = object
    upper:bool
    crest,crease,width,depth,mature:float32  # mm at neutral scale
    blink,squeeze,wide:float32              # fractional change at full drive

func lidProfile*(upper=1'f32,lower=1'f32):LidProfile =
  ## Gain of the upper fold and lower roll. Zero leaves that lid untouched.
  for gain in [upper,lower]:
    if not (gain>=0 and gain<=1.5):
      raise newException(ValueError,"Expected lid gain in 0..1.5")
  LidProfile(upper:upper,lower:lower)

const
  naturalLids* = lidProfile()
  # Both the binding kernel and the expression response specialize from
  # this table. Distances run away from the margin on either lid.
  folds:array[LidBand,Fold]=[
    plate:Fold(upper:true,crest:2.1,crease:4.15,width:1.34,depth:0.425,mature:0.07,
      blink: -0.94,squeeze:0.14,wide:0.21),
    hood:Fold(upper:true,crest:6.65,crease:4.35,width:1.76,depth:0.29,mature:0.30,
      blink: -0.80,squeeze:0.23,wide:0.15),
    roll:Fold(upper:false,crest:1.96,crease:4.34,width:1.51,depth:0.195,mature:0.064,
      blink:0.15,squeeze:0.67,wide: -0.24)]

template eachFold(band,rule,body:untyped) =
  # Statically enumerate the table, including future bands. Generate no
  # runtime branch on lid direction or lookup by name in the vertex loop.
  template expand(index:static int) =
    block:
      const band=LidBand(index)
      const rule=folds[band]
      static:
        doAssert min(rule.crest,rule.crease)>rule.width
        doAssert min(rule.depth,rule.width)>0 and rule.crest!=rule.crease
        doAssert rule.blink >= -1 and rule.wide >= -1 and rule.squeeze >= -1
      body
    when index<ord(high(LidBand)):expand(index+1)
  expand(0)

func bindLids*(rest:Mesh,fit:ref FaceAnatomy,profile=naturalLids):LidMap =
  ## Fit on the neutral mesh, in the same vertex order as applyLids.
  if fit==nil or profile==default(LidProfile):return nil
  rest.validate()
  if rest.triangles.len==0:raise newException(ValueError,"Lids require a triangle mesh")
  let (gradient,area)=reliefFrame(rest)
  result=LidMap(owner:fit,count:rest.vertices.len)
  for i,side in fit.side:
    let span=side.upper[^1][0]-side.upper[0][0]
    if not (abs(span)>=0.004):raise newException(ValueError,"Missing lid contour")
    let scale=clamp(abs(span)/0.023,0.80'f32,1.22'f32)
    var indices:seq[int]
    var weights,window,above,below:seq[float32]
    for k,v in rest.vertices:
      let u=(v.x-side.upper[0][0])/span
      if u<=0 or u>=1 or area[k]<=0 or abs(v.y-side.eye[1])>0.024:continue
      # Exclude the inner lining, canthi, wet rim and lash attachment.
      let mask=ease(0,0.28,u)*ease(1,0.72,u)*ease(0.14,0.68,gradient[k][2]/area[k])*
        ease(0.003,0.009,v.z-side.eye[2])
      if mask<=0:continue
      let rim=side.lidSection(v.x)
      let a=(v.y-rim.upper)*1000/scale
      let b=(rim.lower-v.y)*1000/scale
      if max(a,b)<0.88 or max(a,b)>14:continue
      indices.add k
      weights.add area[k]
      window.add mask
      # The crease opens out toward the temple, with a shallower nasal end.
      let aperture=clamp((rim.upper-rim.lower)/abs(span),0.10'f32,0.48'f32)
      above.add a/(0.72+0.28*u+0.33*aperture+0.088*sin(PI.float32*u))
      below.add b/(0.86+0.16*u+0.10*aperture+0.22*(2*u-1)^2)
    eachFold band,rule:
      let gain=when rule.upper:profile.upper else:profile.lower
      if gain>0:
        var up,down:seq[float32]
        for j in 0..<indices.len:
          let d=when rule.upper:above[j] else:below[j]
          let free=window[j]*ease(0.93,1.68,d)*ease(12,9,d)
          up.add free*exp(-1*((d-rule.crest)/rule.width)^2)
          down.add free*exp(-1*((d-rule.crease)/(rule.width*0.78))^2)
        let peak=0.001'f32*gain*scale*(rule.depth+rule.mature*fit.maturity)
        let shifts=balancedRelief(weights,up,down,peak)
        for j,h in shifts:
          if h!=0:
            let k=indices[j]
            result.bands[i][band].add Patch(index:k,offset:gradient[k]*(h/area[k]))

proc applyLids*[T:Vec3|Point[Local]](layer:LidMap,fit:ref FaceAnatomy,
                 points:var seq[T],drive=default(array[2,LidDrive])) =
  ## The upper fold unfolds over the globe on closure. A squint loads
  ## the lower roll. Apply once to freshly posed vertices before normals.
  if layer==nil:return
  if layer.owner!=fit or points.len!=layer.count:
    raise newException(ValueError,"Expected the bound eyelid mesh")
  for d in drive:
    for v in [d.blink,d.squeeze,d.wide]:
      if not (v>=0 and v<=1):raise newException(ValueError,"Invalid lid drive")
  for i,d in drive:
    eachFold band,rule:
      let gain=(1+rule.blink*d.blink)*(1+rule.squeeze*d.squeeze+rule.wide*d.wide)
      for p in layer.bands[i][band]:
        let offset=p.offset*gain
        when T is Vec3:points[p.index]=points[p.index]+offset
        else:points[p.index]=Point[Local](points[p.index].rawVec3+offset)
