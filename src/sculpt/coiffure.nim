## Scalp-bound swept hair for an existing character mesh. Y up, +Z face.
import std/math
import ./surface as shading
import ./groom, ./effects

type
  HairStyle* = enum sidePart, pulledBack, shortCrop, receding
  Scalp = object
    center:Vec3
    radius:array[96,array[49,float32]]
    style:HairStyle

func hairline(az:float32,style:HairStyle):float32 =
  let a = abs(az)
  if style==shortCrop:
    return 0.868+0.012*sin(13*az)+0.016*cos(21*az)-0.071*ease(0.2,0.72,a)+
      0.48*ease(0.74,0.94,a)+0.32*ease(1.0,1.23,a)-0.19*ease(1.25,1.47,a)+
      0.94*ease(1.5,2.38,a)
  if style==receding:
    # A thin forelock between two open temples, blending to short sideburns.
    return 0.62+0.022*sin(17*az)+0.012*cos(29*az)-0.29*ease(0.08,0.66,a)+
      0.83*ease(0.66,1.20,a)+0.38*ease(1.06,1.28,a)-0.21*ease(1.32,1.53,a)+
      0.91*ease(1.59,2.52,a)
  let recede = if style==sidePart:0.172'f32 else:0.046'f32
  let temple = ease(0.51,1.13,a)
  0.845+0.017*sin(27*az)+0.012*sin(41*az)-recede*exp(-16*(a-0.61)*(a-0.61))+0.019*sin(az*7)+0.014*cos(az*13)+
    0.363*temple+0.335*ease(1.08,1.22,a)-0.187*ease(1.32,1.51,a)+0.91*ease(1.59,2.52,a)

func radial(az,theta:float32):Vec3 =
  vec3(sin(az)*sin(theta),cos(theta),cos(az)*sin(theta))

proc fitScalp(head:Mesh,style:HairStyle,closeCut=false):Scalp =
  ## Recover a radial height field once per actor. Local averaging smooths
  ## the guides across the temples.
  result.style = style
  result.center = vec3(0,-0.103,0)
  for p in head.vertices:
    let v = p.rawVec3-result.center
    if abs(v[0])>0.066 and abs(v[1])<0.043 and abs(v[2])<0.043:continue
    let r = length(v)
    let a = arctan2(v[0],v[2])
    let t = arccos(clamp(v[1]/r,-1'f32,1'f32))
    if t>2.68 or t>hairline(a,style)+0.27:continue
    let i = round(a*96/Turn).int+96
    let j = round(t*48/2.7).int
    for k in -1..1:
      for h in max(0,j-1)..min(48,j+1):
        let x = (i+k) mod 96
        result.radius[x][h] = max(result.radius[x][h],r)
  for pass in 0..<9:
    let last = result.radius
    for i in 0..95:
      for j in 0..48:
        if last[i][j]>0 and pass<6:continue
        var total,w:float32
        for k in -1..1:
          for h in max(0,j-1)..min(48,j+1):
            let r = last[(i+96+k) mod 96][h]
            if r>0:
              total+=r
              w+=1
        if w>0:result.radius[i][j] = total/w
  if closeCut:
    # For millimetre guards the smoothed outer envelope can float clear
    # of the temple. Intersect scalp rays with the actual rest triangles.
    # Keep the envelope as a fallback across ears and mesh openings.
    var exact:array[96,array[49,float32]]
    var rays:array[96,array[49,Vec3]]
    for x in 0..95:
      for y in 0..48:rays[x][y]=radial(x.float32*Turn/96,y.float32*2.7/48)
    var positions=newSeq[Vec3](head.vertices.len)
    var rings=newSeq[int](head.vertices.len)
    for k,v in head.vertices:
      let p=v.rawVec3-result.center
      positions[k]=p
      rings[k]=int(arccos(clamp(p[1]/max(1e-8'f32,length(p)),-1'f32,1'f32))*48/2.7)
    for tri in head.triangles:
      let a=positions[tri[0]]
      let b=positions[tri[1]]
      let c=positions[tri[2]]
      let ab=cross(a,b)
      let bc=cross(b,c)
      let ca=cross(c,a)
      let volume=dot(ab,c)
      if abs(volume)<1e-14:continue
      let lo=max(0,min(rings[tri[0]],min(rings[tri[1]],rings[tri[2]]))-1)
      let hi=min(48,max(rings[tri[0]],max(rings[tri[1]],rings[tri[2]]))+1)
      for x in 0..95:
        for y in lo..hi:
          let ray=rays[x][y]
          let u=dot(ab,ray)
          if u*volume<0:continue
          let v=dot(bc,ray)
          if v*volume<0:continue
          let w=dot(ca,ray)
          if w*volume<0 or abs(u+v+w)<1e-13:continue
          let d=volume/(u+v+w)
          let point=ray*d
          if abs(d-result.radius[x][y])>=0.013:continue
          # Rays near an ear can hit both the skull and the pinna.
          # Grow hair on the inner surface, including the strip just
          # above the ear that the coarse envelope excluded.
          if abs(ray[0])>0.73 and abs(point[1])<0.048 and abs(point[2])<0.048:
            if exact[x][y]==0 or d<exact[x][y]:exact[x][y]=d
          else:exact[x][y]=max(exact[x][y],d)
    for x in 0..95:
      for y in 0..48:
        if exact[x][y]>0:result.radius[x][y]=exact[x][y]

func surface(s:Scalp,v:Vec3,loft:float32):Vec3 =
  let a = arctan2(v[0],v[2])
  let t = arccos(clamp(v[1],-1'f32,1'f32))
  let x = a*96/Turn+96
  let y = min(47.99'f32,t*48/2.7)
  let i = int(x) mod 96
  let j = int(y)
  let f = x-floor(x)
  let g = y-floor(y)
  let u = s.radius[i][j]*(1-f)+s.radius[(i+1) mod 96][j]*f
  let w = s.radius[i][j+1]*(1-f)+s.radius[(i+1) mod 96][j+1]*f
  s.center+v*(u*(1-g)+w*g+loft)

fibreType edgeFibre, fibreGauge(37,197,0.19,0.28)
fibreType croppedFibre, fibreGauge(51,231,0.26,0.27)

proc combedHair*(head:Mesh,style:HairStyle,hairs=7200):tuple[base,strands:Mesh] =
  if hairs<16:raise newException(ValueError,"Expected at least 16 hair fibres")
  let s = fitScalp(head,style)
  result.base = patch(128,30,proc(u,v:float32):Point[Local] =
    let a = (u-0.5)*Turn
    if style==shortCrop:
      let t = 0.004+v*(hairline(a,style)-0.032)
      let clump = noise3(radial(a,t)*52)
      return Point[Local](s.surface(radial(a,t),0.0029*clump+0.0017-0.008*ease(0.66,1,v)))
    if style==receding:
      let t = 0.004+v*(hairline(a,style)-0.134)
      # Sink the cap below the sparse fibres so scalp shows between locks.
      return Point[Local](s.surface(radial(a,t),-0.0014-0.006*ease(0.59,1,v)))
    let t = 0.004+v*(hairline(a,style)-0.098)
    Point[Local](s.surface(radial(a,t),0.0038-0.009*ease(0.7,1,v))),true)
  var locks = newSeqOfCap[Strand](hairs)
  for i in scatter(hairs,9031):
    let a = i.draw(0,-Turn/2,Turn/2)
    let start = i.draw(1,0,1)
    let boundary=hairline(a,style)
    # Fine follicles trail beyond the terminal band. Nearby hairs share
    # small recessions, with a separate length and diameter for each root.
    let lock=noise3(radial(a,boundary)*24)-0.5
    let edge=boundary+0.064*lock
    if style==shortCrop:
      # Taper the sides, keep more length across the crown. Each coil follows
      # the local scalp basis and a seeded curl phase.
      let t = edge*sqrt(start)+i.draw(2,-0.040,0.056)
      let maturity=ease(edge+0.052,edge-0.054,t)
      let root = radial(a,t)
      let across = vec3(cos(a),0,-sin(a))
      let along = cross(root,across)
      let taper = ease(1.48,0.68,t)*ease(boundary+0.03,boundary-0.12,t)
      let size = (0.0037+0.009*taper)*i.draw(3,0.62,1.29)
      let origin = s.surface(root,-0.0029)
      let cycle = i.draw(4,0,Turn)
      let radius = i.draw(5,0.00039,0.0016)*(0.43+taper)
      var strand=croppedFibre(maturity,i.draw(6),i.draw(7))
      for k in 0..10:
        let f = k.float32/10
        let phase = cycle+f*Turn*1.24
        strand.points.add origin+root*(size*f)+across*(radius*cos(phase))+
          along*(radius*sin(phase)-size*f*0.38)
      locks.add strand
      continue
    # Distribute roots in a soft band. Short, fine hairs break the outline
    # at the temples and have a shallower exit angle than long locks.
    let baby = i.draw(10,0,1)<0.218
    let t = if baby:edge+i.draw(2,-0.097,0.104)
            else:edge*(1-0.81*start*start)+i.draw(2,-0.105,0.061)
    let maturity=ease(edge+0.076,edge-0.069,t)
    let temple=ease(0.64,1.19,abs(a))*ease(1.78,1.32,abs(a))*ease(edge-0.60,edge-0.12,t)
    let origin = radial(a,t)
    let cropped = style==receding
    if cropped and abs(a)<1 and i.draw(12)<0.54:continue
    let part = if style==sidePart: 1'f32 else:0'f32
    let side = if origin[0] < -0.365+i.draw(9,-0.115,0.108): -1'f32 else:1'f32
    let clump = 0.156*sin(21*a+2*t)+0.094*sin(43*a+3*t)
    let fan = (if cropped:0.65'f32 else:0'f32)+(0.121+0.49*part)*side+clump+i.draw(11,-0.137,0.137)
    let h = i.draw(3,0.003,0.009)+0.0021*cos(a*25)+0.001*part*ease(0.4,0.8,origin[2])
    let phase = i.draw(4,0,Turn)
    let reach = if baby:i.draw(5,0.078,0.231) else:i.draw(5,0.34,0.61)
    let silver = i.draw(6,0,1)
    let fly = if i.draw(7,0,1)<0.023:0.0044'f32 else:0'f32
    let calibre=if baby:0.35*maturity else:maturity
    var strand=edgeFibre(calibre,i.draw(8),silver,if baby:0.85'f32 else:1'f32)
    for k in 0..16:
      let f = k.float32/16
      let u = f*reach*(if cropped:0.63'f32 else:1'f32)
      let wave = sin(f*9+phase)*0.041+0.104*sin(f*8+14*a)+0.05*sin(27*a+f*11)
      let dir = vec3(fan+wave,-0.24+0.856*origin[2]+0.067*cos(a*24)+
        temple*(0.38+0.29*sin(5*f+phase)),-0.89)
      let travel = unit(origin*(1-u)+dir*u)
      let lift = h*ease(0,0.31,f)+fly*sin(3.1415*f)+0.0013*cos(f*11+19*a)+
        0.0024*ease(0,0.25,f)-0.0023-0.0024*ease(0.7,1,f)
      let rootLift = if baby:0.51*lift+0.001*sin(f*4+phase) else:lift+0.0012*sin(phase+6*f)
      let dressed=if cropped:0.68*rootLift-0.0006 else:rootLift
      strand.points.add s.surface(travel,dressed-0.46*temple*max(0'f32,dressed))
    locks.add strand
  result.strands = buildCurveMesh(locks,radiusFloor=0.000006)

proc fineHairline*(head:Mesh,style:HairStyle,count=840):Mesh =
  ## Use the portrait groom against the fitted scalp in crown coordinates.
  let scalp = fitScalp(head,style)
  let collider:ColliderSdf = proc(p:Vec3):float32 =
    let v = p-scalp.center
    let n = unit(v)
    dot(p-scalp.surface(n,0),n)
  groomBabyHairs(collider,scalp.center,strandCount=count,
    lengthScale=if style==shortCrop:0.19'f32 else:0.47'f32,
    hairline=proc(angle,jitter:float32):Vec3 =
      scalp.surface(radial(angle,hairline(angle,style)+jitter*9),0))

# A cut is independent of the wearer's colour, face shape and performance.
import std/macros

type
  HairCut* = enum classicCut, buzzCut, pixie, roundedCrop, chinBob, shoulderLength,
    waistLength, highBun, ponytail, braid, taperCut
  CombFlow* = enum sweptBack, parted, brushedForward, curtains
  BarberProfile* = object
    guardMm*,crownMm*,frontMm*,fade*,templeGrey*,whorl*:float32
    flow*:CombFlow
  HairTexture* = enum straight, looseWaves, ringlets, tightCoils
  HairPart* {.pure.} = enum center, left, right
  HairLight* {.pure.} = enum none, chestnut, honey, silver
  HairMotion* {.pure.} = enum fixed, natural
  HairPlan* = object
    cut*:HairCut
    profile*:BarberProfile
    texture*:HairTexture
    part*:HairPart
    density*,layers*,flyaways*,fringe*,recession*,grey*:float32
    clumping*,frizz*,sweepBack*:float32
    crossings*:int
    highlights*:HairLight
    motion*:HairMotion
    lengthMm*:float32
    seed*:uint32

func checkProfile(p:BarberProfile) =
  if not (p.guardMm in 0.5'f32..18'f32 and p.crownMm in p.guardMm..95'f32 and
          p.frontMm in p.guardMm..118'f32 and p.fade in 0'f32..1'f32 and
          p.templeGrey in 0'f32..1'f32 and p.whorl in -1'f32..1'f32):
    raise newException(ValueError,"Invalid taper lengths, fade, temple grey or whorl")

func barberProfile*(guardMm=3'f32,crownMm=36'f32,frontMm=48'f32,
                    fade=0.42'f32,flow=parted,templeGrey=0'f32,
                    whorl=0.62'f32):BarberProfile =
  ## Nominal contour lengths before layering or curling. Signed whorl sets handedness.
  result=BarberProfile(guardMm:guardMm,crownMm:crownMm,frontMm:frontMm,
    fade:fade,flow:flow,templeGrey:templeGrey,whorl:whorl)
  result.checkProfile()

func validateHair*(p:HairPlan) =
  if p.cut==classicCut:
    if p!=default(HairPlan):raise newException(ValueError,"Use a specific cut for a groom")
    return
  if p.density notin 0.12'f32..1.5'f32:raise newException(ValueError,"Expected hair density in 0.12..1.5")
  for weight in [p.layers,p.flyaways,p.fringe,p.recession,p.grey,p.clumping,p.frizz,p.sweepBack]:
    if weight notin 0'f32..1'f32:raise newException(ValueError,"Expected groom weights in 0..1")
  if p.lengthMm!=0:
    case p.cut
    of chinBob:
      if p.lengthMm notin 145'f32..260'f32:
        raise newException(ValueError,"Ear to chin cuts accept 145–260 mm from the crown")
    of shoulderLength,waistLength:
      if p.lengthMm notin 270'f32..720'f32:
        raise newException(ValueError,"Loose long cuts accept 270–720 mm from the crown")
    else:raise newException(ValueError,"Use a loose cut for a measured length")
  if p.sweepBack>0 and p.cut notin {chinBob,shoulderLength,waistLength}:
    raise newException(ValueError,"Sweep the temples back on a loose cut")
  if p.fringe>0 and p.cut notin {chinBob,shoulderLength,waistLength}:
    raise newException(ValueError,"A fringe needs a loose cut")
  if (p.cut==braid and p.crossings notin 5..24) or (p.cut!=braid and p.crossings!=0):
    raise newException(ValueError,"Only a braid takes crossings, between 5 and 24")
  if p.cut==taperCut:p.profile.checkProfile()
  elif p.profile!=default(BarberProfile):raise newException(ValueError,"Expected a taper cut for a barber profile")

func hairPlan*(cut:HairCut,texture=straight,part=HairPart.center,density=1'f32,
               layers=0.35'f32,flyaways=0.06'f32,fringe=0'f32,recession=0'f32,
               grey=0'f32,highlights=HairLight.none,motion=HairMotion.natural,
               seed=721'u32,clumping=0.68'f32,frizz=0.27'f32,
               crossings=(if cut==braid:13 else:0),
               profile=(if cut==taperCut:barberProfile() else:BarberProfile()),lengthMm=0'f32,sweepBack=0'f32):HairPlan =
  result=HairPlan(cut:cut,texture:texture,part:part,density:density,layers:layers,
    flyaways:flyaways,fringe:fringe,recession:recession,grey:grey,
    highlights:highlights,motion:motion,seed:seed,clumping:clumping,frizz:frizz,
    crossings:crossings,profile:profile,lengthMm:lengthMm,sweepBack:sweepBack)
  if cut==classicCut:raise newException(ValueError,"Choose a specific cut")
  result.validateHair()

macro groom*(body:untyped):untyped =
  ## Lower a named salon recipe to one checked constant. The typed constructor
  ## owns the defaults and units for both procedural and authored designs.
  body.expectKind nnkStmtList
  var recipe=newCall(bindSym"hairPlan")
  var keys:seq[NimNode]
  var controls=newStmtList()
  for clause in body:
    if clause.kind in {nnkCall,nnkCommand} and clause[0].eqIdent("taper"):
      var spec=clause.copyNimTree
      spec[0]=bindSym"barberProfile"
      for entry in [newCall(ident"cut",bindSym"taperCut"),newCall(ident"profile",spec)]:
        entry.copyLineInfo(clause)
        entry[0].copyLineInfo(clause)
        controls.add entry
    else:controls.add clause
  for clause in controls:
    if clause.kind notin {nnkCommand,nnkCall} or clause.len!=2 or clause[0].kind!=nnkIdent:
      error("Expected a groom control and one value",clause)
    let key=clause[0]
    for prev in keys:
      if prev.eqIdent(key):error("Duplicate groom control " & key.strVal,key)
    keys.add key
    var value=clause[1]
    if value.kind==nnkIdent:
      for (field,typ) in [("part",bindSym"HairPart"),("motion",bindSym"HairMotion"),
                        ("highlights",bindSym"HairLight")].items:
        if key.eqIdent(field):value=newDotExpr(typ,value)
    recipe.add newTree(nnkExprEqExpr,key,value)
  result=quote do:
    block:
      const checkedPlan = `recipe`
      checkedPlan

include hairlocks

type
  HeadPath* = proc(t:Tick):Mount {.closure.}
  HairWind* = proc(t:Tick):Vec3 {.closure.}
  HairWindField* = proc(t:Tick,at:Point[World]):Vec3 {.closure.} ## Air velocity in world m/s.
  HairLoad* = object
    ## Filtered world-space accelerations across the head, in m/s².
    left,right,nape:Vec3
    ends:array[3,Vec3]
    contact:ColliderSdf
    fringeLift,fringeClock:float32

func hairLoad*(wind=vec3(0,0,0),acceleration=vec3(0,0,0),contact:ColliderSdf=nil):HairLoad =
  ## A steady wind in m/s. Supply an optional signed-distance boundary
  ## in the crown frame, positive outside the jacket or shoulder.
  if not isFinite(wind) or not isFinite(acceleration):
    raise newException(ValueError,"Nonfinite groom load")
  let force=wind*(0.39*length(wind))-acceleration
  HairLoad(left:force,right:force,nape:force,ends:[force,force,force],contact:contact)

proc hairResponse*(at:Tick,head:HeadPath,wind:HairWind=nil,contact:ColliderSdf=nil,
                   field:HairWindField=nil):HairLoad =
  ## Reintegrate a damped guide at three anchors on a fixed 120 Hz clock.
  ## No mutable simulation cursor. A shutter may seek in either direction.
  if head==nil:raise newException(ValueError,"Expected a head trajectory")
  if wind!=nil and field!=nil:raise newException(ValueError,"Choose a wind track or a spatial field")
  const
    step=400'i64
    dt=1'f32/120
    anchors=[localPoint(-0.08,-0.103,0),localPoint(0.08,-0.103,0),localPoint(0,-0.103,-0.104)]
  var pos,velocity,filtered,rate,ends:array[3,Vec3]
  for frame in -98..0:
    let t=Tick(int64(at)+frame.int64*step)
    let site=head(t)
    # Sample the field along the actual history, including pre-roll. The
    # anchor velocities below already account for head motion through air.
    let air=if field!=nil:field(t,site.worldPoint(localPoint(0,0,0)))
            elif wind!=nil:wind(t)
            else:vec3(0,0,0)
    for j,p in anchors:
      let q=site.worldPoint(p).rawVec3
      let v=(q-pos[j])*(1/dt)
      if frame >= -96:
        let a=(v-velocity[j])*(1/dt)
        let force=hairLoad(air-v,a).left
        # Small-angle response, natural frequency 2.1 Hz and damping 0.52.
        rate[j]=rate[j]+((force-filtered[j])*174-rate[j]*13.7)*dt
        filtered[j]=filtered[j]+rate[j]*dt
        # A secondary response carries a change in direction down the
        # length of the lock. Use the same 120 Hz history for every seek.
        ends[j]=lerp(ends[j],filtered[j],0.12'f32)
      velocity[j]=v
      pos[j]=q
  result=HairLoad(left:filtered[0],right:filtered[1],nape:filtered[2],ends:ends,contact:contact)

func liftFringe*(load:HairLoad,lift,sec:float32):HairLoad =
  ## Blow the fringe up off the forehead, as an upward breath does. Lift is
  ## the angle its ends reach, 0..2 radians. Seconds drive the flutter. The
  ## rest of the hair keeps its own load.
  if lift notin 0'f32..2'f32 or not isFinite(sec):
    raise newException(ValueError,"Expected 0..2 radians of fringe lift")
  result=load
  result.fringeLift=lift
  result.fringeClock=sec

proc guardSegment*(load:HairLoad,prev:Vec3,p:var Vec3,len:float32) =
  ## Constrain one free point against the head-space guard without stretching.
  if load.contact!=nil and load.contact(p)<0.0004:
    for pass in 0..3:
      p=projectToSurface(load.contact,p,0.0007,2)
      let travel=p-prev
      if length(travel)>1e-8:p=prev+unit(travel)*len
      if load.contact(p)>=0.0002:break
    if load.contact(p)<0 and len>1e-8:
      # At a collar seam the closest surface can switch between two
      # folds. Bracket a clear direction on the fixed-length sphere
      # and turn as little as possible toward it.
      let wish=(p-prev)*(1/len)
      var clear=wish
      var score= -2'f32
      for axis in [vec3(1,0,0),vec3(0,1,0),vec3(0,0,1)]:
        for sign in [-1'f32,1'f32]:
          let dir=axis*sign
          if dot(wish,dir)>score and load.contact(prev+dir*len)>=0.0002:
            score=dot(wish,dir)
            clear=dir
      if score >= -1:
        var blocked=wish
        for step in 0..<8:
          if length(blocked+clear)<1e-6:break
          let mid=unit(blocked+clear)
          if load.contact(prev+mid*len)>=0.0002:clear=mid
          else:blocked=mid
        p=prev+clear*len

proc swayedHair*(rest:Mesh,plan:HairPlan,site:Mount,load=HairLoad()):Mesh =
  ## Rotate free tangents under gravity and drag. Follow each displaced
  ## parent, retaining segment lengths, colour, topology and taper.
  if plan.motion==HairMotion.fixed or plan.cut notin {chinBob,shoulderLength,waistLength,highBun,ponytail,braid,taperCut}:return rest
  if rest==nil or rest.curveVertices.len==0 or rest.varying.len!=rest.curveVertices.len:
    raise newException(ValueError,"Expected a dressed groom with strand coordinates")
  let zero=site.localize(worldPoint(0,0,0)).rawVec3
  func tilt(force:Vec3):Vec3 =
    let local=site.localize(Point[World](force+vec3(0,-9.81,0))).rawVec3-zero
    let lateral=vec3(local[0],0,local[2])
    lateral*(1/max(5'f32,abs(local[1])))
  let left=tilt(load.left)
  let right=tilt(load.right)
  let nape=tilt(load.nape)
  let tips=[tilt(load.ends[0]),tilt(load.ends[1]),tilt(load.ends[2])]
  if load.fringeLift==0 and load.contact==nil and max(length(nape),max(length(left),length(right)))<0.00001 and
      max(length(tips[2]),max(length(tips[0]),length(tips[1])))<0.00001:return rest
  new result
  result[]=rest[]
  let tied=plan.cut in {ponytail,braid}
  template at(k:int):Vec3 =
    vec3(rest.curveVertices[k][0],rest.curveVertices[k][1],rest.curveVertices[k][2])
  # Each groom records its own attachment, independent of tessellation.
  for span in rest.curveMotion:
    let pivot=span.a
    let last=span.b
    let anchor=at(pivot)
    let side=ease(-0.08,0.08,anchor[0])
    let back=if tied:1'f32 else:ease(-0.02,-0.095,anchor[2])
    let near=lerp(lerp(left,right,side),nape,back)
    let far=lerp(lerp(tips[0],tips[1],side),tips[2],back)
    # A clipped forelock can point upward or across the head. Use its
    # resting axis and contour length to resolve the perpendicular load.
    let short=plan.cut==taperCut
    let reach=at(last)-anchor
    let restAxis=if short and length(reach)>1e-6:unit(reach) else:vec3(0,-1,0)
    var prev=anchor
    var contour=0'f32
    for k in pivot+1..last:
      let delta=at(k)-at(k-1)
      if short:contour+=length(delta)
      let drop=if short:contour else:anchor[1]-at(k)[1]
      let lean=lerp(near,far,ease(0.042,0.27,drop))
      let torque=cross(restAxis,lean)
      let magnitude=length(torque)
      let axis=if magnitude<0.00001:vec3(1,0,0) else:torque*(1/magnitude)
      let bend=arctan(magnitude) * (if plan.cut==braid:0.62'f32 else:1'f32)
      let angle=bend*(if short:0.44*ease(0.003,0.074,drop) else:ease(0.004,0.14,drop))
      let c=cos(angle)
      var p=prev+delta*c+cross(axis,delta)*sin(angle)+axis*((1-c)*dot(axis,delta))
      load.guardSegment(prev,p,length(delta))
      for d in 0..2:result.curveVertices[k][d]=p[d]
      prev=p
  if load.fringeLift>0:
    # A fringe is combed down and carries no free span. Find its strands by
    # where they end, above the eyes, and roll them up from the hairline.
    var free=newSeq[bool](rest.curveVertices.len)
    for span in rest.curveMotion:free[span.b]=true
    var root=0
    for i,n in rest.curveSegments:
      let v=n.int
      if i==0 or rest.curveSegments[i-1].int!=v-1:root=v
      if i<rest.curveSegments.high and rest.curveSegments[i+1].int==v+1:continue
      let last=v+1
      let tip=at(last)
      if free[last] or tip[2]<0.045 or tip[1]< -0.105 or abs(tip[0])>0.085:continue
      # Neighbouring hairs share a gust, then each tip shivers on its own.
      let lock=variation(5417,int(floor((tip[0]+0.1)*110)))
      let hair=variation(977,root)
      let shiver=0.13*sin(load.fringeClock*(38+9*hair.draw(0))+Turn*lock.draw(1))
      let peak=load.fringeLift*lock.draw(0,0.55,1.05)*hair.draw(1,0.72,1.12)*(1+shiver)
      let axis=cross(vec3(0,-1,0),unit(vec3(tip[0],0,tip[2])))
      var prev=at(root)
      for k in root+1..last:
        let delta=at(k)-at(k-1)
        let angle=peak*ease(0.40,0.86,float32(k-root)/float32(last-root))
        let c=cos(angle)
        let p=prev+delta*c+cross(axis,delta)*sin(angle)+axis*((1-c)*dot(axis,delta))
        for d in 0..2:result.curveVertices[k][d]=p[d]
        prev=p

proc watchCap*(head:Mesh,foldMm=38'f32,loftMm=24'f32):tuple[crown,band:Mesh] =
  ## Fit once in the rest head's crown frame. The turned brim descends
  ## behind the ears. Gather six panels towards the off-centre crown.
  if head==nil or foldMm notin 22'f32..55'f32 or loftMm notin 10'f32..54'f32:
    raise newException(ValueError,"Expected a scalp, 22–55 mm fold and 10–54 mm crown loft")
  let scalp=fitScalp(head,pulledBack)
  func point(u,v:float32,fold:bool):Point[Local] =
    let az= -u*Turn
    let hem=1.46-0.37*cos(az)+0.032*sin(az)
    let theta=if fold:hem-(1-v)*foldMm*0.009 else:0.002+(hem-0.022)*v
    let ray=radial(az,theta)
    let lift=ease(1.14,0,theta)
    let rib=cos(84*az+0.5*theta)*ease(0.24,0.83,theta)
    let tuck=cos(6*az+theta)*sin(PI.float32*lift)
    let edge=if fold:0.006+0.00086*rib-0.009*(1-ease(0,0.14,min(v,1-v))) else:0.00038*rib
    let q=scalp.surface(ray,0.014+edge+0.0028*tuck+0.006*lift)
    Point[Local](q+vec3(-0.006,loftMm*0.001,-0.018)*lift)
  result.crown=patch(252,44,proc(u,v:float32):Point[Local]=point(u,v,false),true)
  result.band=patch(336,24,proc(u,v:float32):Point[Local]=point(u,v,true),true)
