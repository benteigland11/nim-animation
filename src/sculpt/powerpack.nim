## Fabricate once, place on a moving mount. Each rigid subassembly has both
## a parts list and a draw version grouped by finish. Moving internals have
## their own batches. All units are local, with the working face toward +Z.
import std/math
import ./[api,finishbatch,socketrail]

type
  Stock = enum casting,bright,bronze,seal,paint
  PowerFinishes* = array[Stock,Finish]
  Component = object
    shape:Mesh
    stock:Stock
    axis:Pose
    size:Vec3
  Tooling = object
    loose:seq[Component]
    packed:seq[Piece]
  PowerPack* = object
    finishes:PowerFinishes
    grille,body,shaft,poppet,frame,impeller:Tooling
    racks:array[6,Tooling]
    ports:int
    individual:bool
  PowerSpec* = object
    ports*,fins*,vanes*,rings*:int

func powerFinishes*(iron,steel,copper,rubber,coat:Finish):PowerFinishes =
  [iron,steel,copper,rubber,coat]

func powerSpec*(ports=6,fins=16,vanes=9,rings=6):PowerSpec =
  if ports notin 3..14 or fins notin 6..48 or vanes notin 5..18 or rings notin 3..14:
    raise newException(ValueError,"Power pack pitch outside tooling range")
  PowerSpec(ports:ports,fins:fins,vanes:vanes,rings:rings)

func rx(d:float32):Pose=pitch(radians(d*PI.float32/180))
func rz(d:float32):Pose=roll(radians(d*PI.float32/180))
let
  slab=blockMesh()
  pin=revolve(@[(0'f32,-0.5'f32),(1.0,-0.5),(1.0,0.5),(0,0.5)],8)
  nut=revolve(@[(0'f32,-0.5'f32),(1.0,-0.5),(1.0,0.5),(0,0.5)],6)
  fair=facetedPlate([[-0.50'f32,-0.22],[-0.32,-0.5],[0.375,-0.5],[0.5,-0.17],
                     [0.46,0.34],[0.285,0.50],[-0.44,0.45]],metres(1),crown=0.07)
  shoe=facetedPlate([[-0.5'f32,0.28],[-0.28,-0.5],[0.32,-0.38],[0.5,0.48],[-0.25,0.5]],
                    metres(1),crown=0.18)
  disk=revolve(@[(0'f32,-0.5'f32),(1.0,-0.5),(1.0,0.5),(0,0.5)],24)

proc add(t:var Tooling,shape:Mesh,key:Stock,axis:Pose,w,h,d:float32) =
  t.loose.add Component(shape:shape,stock:key,axis:axis,size:vec3(w,h,d))

proc bolt(t:var Tooling,axis:Pose,r:float32) =
  let site=axis*rx(90)
  t.add(pin,seal,site,r*1.34,r*0.32,r*1.34)
  t.add(nut,bright,site*moveBy(0,r*0.39,0),r,r*0.55,r)
  t.add(nut,casting,site*moveBy(0,r*0.69,0),r*0.44,r*0.052,r*0.44)

proc bake(t:var Tooling,finishes:PowerFinishes) =
  var batch=finishBatch(Stock)
  for part in t.loose:
    let v=part.size
    batch.stampMesh(part.stock,part.shape,part.axis,v[0],v[1],v[2])
  t.packed=batch.finishSet("stock",finishes).pieces
  t.loose.setLen(0)

const
  # Unit stroke. The outer shoes take up play first, then the two longer
  # slides telescope across them. Return retraces exactly, even on a seek.
  slideOrder=driveBank(0,1,0.63,[0.53'f32,0.69,1.2,0.73,1.58,1.11])
  throw=[0.036'f32,0.124,0.216]

proc cooler(k:var PowerPack,spec:PowerSpec) =
  # Three depth lanes per side. Opposite racks never cross the centreline.
  # Every fin and its two polished faces stay rigid on the same carriage.
  k.grille.add(fair,seal,moveBy(0,0,0.06),1,1,0.13)
  for i in 0..<k.racks.len:
    let s=if i mod 2==0: -1'f32 else: 1'f32
    let lane=i div 2
    let z=0.258+0.218*lane.float32
    let start=0.208-0.1*lane.float32
    let n=(i+1)*spec.fins div 6-i*spec.fins div 6
    let pitch=0.1/n.float32
    for j in 0..<n:
      let x=s*(start+pitch*(j.float32+0.5))
      k.racks[i].add(slab,casting,moveBy(x,0,z),pitch*0.76,0.754,0.112)
      for q in [-1'f32,1]:
        k.racks[i].add(slab,bright,moveBy(x,q*0.182,z+0.086)*rx(-q*7),
          pitch*0.38,0.338,0.059)
    if lane==2:
      k.racks[i].add(slab,bronze,moveBy(s*0.009,0,z+0.105),0.014,0.73,0.095)
  for s in [-1'f32,1]:
    k.grille.add(slab,casting,moveBy(0,s*0.42,0.442),0.876,0.11,0.635)
    k.grille.add(slab,bright,moveBy(0,s*0.42,0.783),0.77,0.028,0.063)
    k.grille.add(shoe,paint,moveBy(0.426*s,0,0.36)*rz(90*s),0.98,0.133,0.54)
    for y in [-0.248'f32,0.248]:
      # Compress the washer along the long axis of the cartridge.
      k.grille.add(pin,seal,moveBy(s*0.418,y,0.68)*rx(90),0.032,0.094,0.134)
      k.grille.add(nut,bright,moveBy(s*0.418,y,0.767)*rx(90),0.021,0.137,0.093)
      k.grille.add(nut,casting,moveBy(s*0.418,y,0.842)*rx(90),0.009,0.022,0.041)

proc manifold(k:var PowerPack,spec:PowerSpec) =
  # A radial port cap, two hydraulic galleries, individual spool guides.
  let step=0.84/spec.ports.float32
  k.body.add(fair,casting,moveBy(0,0,0.017),1,0.36,0.06)
  for s in [-1'f32,1]:
    let y=0.131*s
    k.body.add(pin,bronze,moveBy(0,y,0.065)*rz(90),0.023,0.91,0.023)
    for x in [-0.454'f32,0.454]:
      k.body.add(fair,paint,moveBy(x,0,0.057),0.073,0.325,0.084)
      k.body.bolt(moveBy(x,s*0.106,0.102),0.017)
  for i in 0..<spec.ports:
    let at=moveBy(step*(i.float32+0.5)-0.42,0,0.082)
    k.body.add(pin,seal,at,step*0.22,0.285,step*0.22)
    for n in 0..<spec.rings:
      let y=0.204*((n.float32+0.5)/spec.rings.float32-0.5)
      k.body.add(pin,if n mod 4==0:bright else:casting,at*moveBy(0,y,0),
                 step*0.283,0.122/spec.rings.float32,step*0.283)
    for s in [-1'f32,1]:
      let endAt=at*moveBy(0,s*0.128,0)
      k.body.add(nut,bronze,endAt,step*0.323,0.044,step*0.323)
      k.body.add(pin,bright,endAt*moveBy(0,0.024*s,0),step*0.253,0.009,step*0.253)
      k.body.bolt(endAt*moveBy(0,0,step*0.291),step*0.126)
  k.poppet.add(pin,bright,moveBy(0,0.14,0),step*0.145,0.139,step*0.145)
  k.poppet.add(nut,casting,moveBy(0,0.207,0),step*0.263,0.023,step*0.263)
  k.poppet.add(pin,bronze,moveBy(0,0.221,0),step*0.193,0.009,step*0.193)
  k.poppet.add(shoe,paint,moveBy(0,0.22,0.02),step*0.62,0.031,0.037)
  k.shaft.add(pin,bright,rz(90),0.019,0.927,0.019)
  for i in 0..<spec.ports:
    let station=moveBy(step*(i.float32+0.5)-0.42,0,0)*rx(i.float32*360/spec.ports.float32)
    k.shaft.add(pin,casting,station*moveBy(0,0.019,0)*rz(90),0.036,step*0.47,0.036)
    for s in [-1'f32,1]:
      k.shaft.add(pin,bronze,station*moveBy(s*step*0.29,0,0)*rz(90),0.025,step*0.074,0.025)

proc turbine(k:var PowerPack,spec:PowerSpec) =
  # Cast volute with open face, stepped lip, skew vanes and a rotating hub.
  k.frame.add(disk,seal,moveBy(0,0,0.009)*rx(90),0.5,0.058,0.5)
  let rim=revolve(@[(0.382'f32,0'f32),(0.48,0.0),(0.47,0.108),(0.395,0.135),(0.382,0.0)],48)
  k.frame.add(rim,casting,rx(90),1,1,1)
  k.frame.add(torus(0.39,0.012,48,5),bright,moveBy(0,0,0.135)*rx(90),1,1,1)
  for j in 0..<spec.vanes:
    let site=rz(j.float32*360/spec.vanes.float32)
    let foot=site*moveBy(0,0.437,0.123)
    k.frame.add(shoe,if j mod 3==0:paint else:casting,foot,0.133,0.116,0.052)
    k.frame.bolt(foot*moveBy(0,0,0.029),0.021)
    for q in [-1'f32,1]:
      k.frame.add(slab,bronze,foot*moveBy(q*0.096,0,-0.012)*rz(-q*13),0.012,0.077,0.023)
    let blade=site*moveBy(0,0.259,0.077)*rz(17)*rx(-6)
    k.impeller.add(shoe,if j mod 3==0:bright else:casting,blade,0.65/spec.vanes.float32,0.231,0.035)
    k.impeller.add(slab,bright,blade*moveBy(-0.19/spec.vanes.float32,0,0.021),0.009,0.188,0.011)
    k.impeller.bolt(site*moveBy(0,0.14,0.135),0.015)
  k.impeller.add(disk,bronze,moveBy(0,0,0.091)*rx(90),0.177,0.082,0.177)
  k.impeller.add(nut,bright,moveBy(0,0,0.134)*rx(90),0.091,0.047,0.091)
  k.impeller.add(pin,seal,moveBy(0,0,0.158)*rx(90),0.044,0.006,0.044)

proc buildPowerPack*(spec:static[PowerSpec],finishes:PowerFinishes,
                     individual=defined(powerIndividual)):PowerPack =
  ## Prepare at module scope. Use individual=true to address every solid
  ## for diagnostics. The default groups only stock with identical motion.
  static: doAssert spec==powerSpec(spec.ports,spec.fins,spec.vanes,spec.rings)
  result.finishes=finishes
  result.ports=spec.ports
  result.cooler(spec)
  result.manifold(spec)
  result.turbine(spec)
  result.individual=individual
  if individual:return
  result.grille.bake(finishes)
  for rack in result.racks.mitems:rack.bake(finishes)
  result.body.bake(finishes)
  result.shaft.bake(finishes)
  result.poppet.bake(finishes)
  result.frame.bake(finishes)
  result.impeller.bake(finishes)

proc install(a:var Sculpture,m:Mount,k:PowerPack,t:Tooling) =
  if k.individual:
    for i,p in t.loose:
      let v=p.size
      a.put(m,"item" & $i,p.shape,k.finishes[p.stock],p.axis*stretch(v[0],v[1],v[2]))
  else:
    for p in t.packed:a.put(m,string(p.id)[1..^1],p.mesh,p.finish)

proc requireSize(k:PowerPack,dimensions:Vec3,angle:float32=0) =
  if k.ports==0 or min(dimensions)<=0 or not isFinite(dimensions) or
      not isFinite(angle):
    raise newException(ValueError,"Expected initialized equipment, positive size and finite phase")

proc coolerCore*(a:var Sculpture,m:Mount,k:PowerPack,w,h,d:float32,vent=0'f32) =
  ## Vent is normalized actuator travel. Zero closes the face. One opens
  ## a central passage. Stroke limits absorb upstream spring overshoot.
  k.requireSize(vec3(w,h,d),vent)
  let base=m.child("core",stretch(w,h,d))
  a.install(base,k,k.grille)
  let strokes=slideOrder.cascadeAt(seconds(clamp(vent,0'f32,1'f32)),0,1)
  for i,rack in k.racks:
    let dx=throw[i div 2]*strokes[i]*(if i mod 2==0: -1'f32 else: 1'f32)
    a.install(base.child("rack" & $i,moveBy(dx,0,0)),k,rack)

proc pumpRotor*(a:var Sculpture,m:Mount,k:PowerPack,diameter,angleDeg:float32) =
  k.requireSize(vec3(diameter,diameter,diameter),angleDeg)
  let hub=m.child("volute",stretch(diameter,diameter,diameter))
  a.install(hub,k,k.frame)
  a.install(hub.child("impeller",rz(angleDeg)),k,k.impeller)

proc valveBank*(a:var Sculpture,m:Mount,k:PowerPack,width,angleDeg:float32) =
  ## The shaft cam and the sliding follower share the same eccentricity.
  k.requireSize(vec3(width,width,width),angleDeg)
  let base=m.child("manifold",stretch(width,width,width))
  a.install(base,k,k.body)
  a.install(base.child("shaft",moveBy(0,0.279,0.082)*rx(angleDeg)),k,k.shaft)
  for i in 0..<k.ports:
    let angle=(angleDeg+i.float32*360/k.ports.float32)*PI.float32/180
    let y=0.279-0.036-0.0155+0.019*cos(angle)
    let x=0.84*(i.float32+0.5)/k.ports.float32-0.42
    a.install(base.child("valve" & $i,moveBy(x,y-0.22,0.082)),k,k.poppet)

type BladeCassette*[N:static[int]] = object
  ## Parallel sliding heat shields. Each shoe and its ribbed heat sink
  ## share one mount. Only the bearing bed is stationary.
  stock:PowerPack
  bed,shield:Tooling

proc buildCassette*(slots,ribs:static[int],finishes:PowerFinishes,
                    individual=defined(powerIndividual)):BladeCassette[slots] =
  ## Unit face in XY, front +Z. A shoe exposes the return gallery by
  ## sliding down its own lane. Solid inspection uses the same dies.
  static:
    doAssert slots in 2..32 and ribs in 2..20
  result.stock.finishes=finishes
  result.stock.individual=individual
  let pitch=0.94'f32/slots.float32
  result.bed.add(fair,seal,moveBy(0,0,0.09),1,1,0.16)
  for s in [-1'f32,1]:
    result.bed.add(slab,casting,moveBy(s*0.48,0,0.39),0.036,0.88,0.63)
    result.bed.add(slab,bright,moveBy(s*0.48,0,0.72),0.014,0.81,0.045)
    result.bed.add(slab,casting,moveBy(0,s*0.473,0.27),0.943,0.041,0.35)
  for i in 0..<slots:
    let x=(i.float32+0.5)*pitch-0.47
    result.bed.add(slab,bronze,moveBy(x,0,0.238),0.19*pitch,0.898,0.116)
    result.bed.add(slab,casting,moveBy(x,0,0.333),0.42*pitch,0.898,0.071)
  result.shield.add(shoe,casting,moveBy(0,0,0.49),0.90*pitch,0.482,0.234)
  result.shield.add(slab,casting,moveBy(0,0.012,0.615),0.79*pitch,0.374,0.126)
  # Raised ribs and bevel lands. Share vertices only within a rigid shoe.
  for i in 0..<ribs:
    let y=0.302*((i.float32+0.5)/ribs.float32-0.5)+0.015
    let w=pitch*(0.70-0.16*abs(5*y))
    result.shield.add(slab,casting,moveBy(0,y,0.736),w,0.175/ribs.float32,0.13)
    result.shield.add(slab,bright,moveBy(0,y,0.815),w*0.84,0.089/ribs.float32,0.038)
  result.shield.add(fair,paint,moveBy(0,-0.178,0.72),pitch*0.72,0.066,0.207)
  result.shield.add(slab,bright,moveBy(0,-0.18,0.844),pitch*0.51,0.015,0.049)
  if not individual:
    result.bed.bake(finishes)
    result.shield.bake(finishes)

proc slideShields*[N:static[int]](a:var Sculpture,m:Mount,k:BladeCassette[N],
                                w,h,d:float32,travel:array[N,float32]) =
  ## Each normalized drive has 40% of face height in usable travel.
  ## Hard end stops keep overshoot off the end bars.
  if min(vec3(w,h,d))<=0 or not isFinite(vec3(w,h,d)) or
      (k.bed.packed.len==0 and k.bed.loose.len==0):
    raise newException(ValueError,"Expected initialized cassette with finite positive dimensions")
  let base=m.child("cassette",stretch(w,h,d))
  a.install(base,k.stock,k.bed)
  for i,v in travel:
    if not isFinite(v):raise newException(ValueError,"Invalid heat shield drive")
    let x=0.94*(i.float32+0.5)/N.float32-0.47
    let y=0.20-0.40*clamp(v,0'f32,1'f32)
    a.install(base.child("slider" & $i,moveBy(x,y,0)),k.stock,k.shield)
