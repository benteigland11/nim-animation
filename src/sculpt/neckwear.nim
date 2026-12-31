## Secondary drape in the parent frame. Key the fitted collar and shirt on
## the film clock, then integrate the hanging fabric on the dynamics clock.
import ./dynamics, ./clayclothes
from ./api import ease

type
  NeckPiece* = enum rightPoint, leftPoint, tieBlade
  NeckwearCloth* = object
    pointMass,bladeMass,knotMass,flex,friction,bladeSlack:float32
  NeckwearGuide* = array[NeckPiece,seq[Point[Local]]]
  NeckwearFrame* = ref object
    ## Offsets from the moving pattern in collar coordinates, metres.
    offset*:array[NeckPiece,seq[Vec3]]
    knot*:Vec3
    report*:SimulationReport
  SupportKeys = ref object
    samples:seq[NeckwearGuide]
  NeckwearRig* = ref object
    keys:SupportKeys
    sim:Simulation
    panels:array[NeckPiece,Fabric]
    cloth:NeckwearCloth
    hung*:bool ## For clay: the tie stays where it is cut, see `asCut`.

const
  pieceCols* = [rightPoint:6,leftPoint:6,tieBlade:4]
  pieceRows* = [rightPoint:8,leftPoint:8,tieBlade:20]
  keyTicks = 2000'i64

func neckwearCloth*(pointGrams=2.2'f32,bladeGrams=21'f32,knotGrams=9'f32,
                    flex=0.002'f32,friction=0.26'f32,bladeSlackMm=5'f32):NeckwearCloth =
  ## Mass per shirt point, exposed blade and lower knot. Larger bending
  ## compliance gives a softer fold. Friction is against the shirt.
  ## Blade slack in mm is largest on the exposed silk, between knot and coat.
  if not (pointGrams in 0.3'f32..12'f32 and bladeGrams in 5'f32..80'f32 and
          knotGrams in 1'f32..40'f32 and flex in 0.00001'f32..0.05 and
          bladeSlackMm in 1'f32..25'f32 and friction in 0'f32..1'f32):
    raise newException(ValueError,"Invalid neckwear weight, compliance or friction")
  NeckwearCloth(pointMass:pointGrams*0.001,bladeMass:bladeGrams*0.001,
    knotMass:knotGrams*0.001,flex:flex,friction:friction,bladeSlack:bladeSlackMm*0.001)

const pressedLinen* = neckwearCloth()

proc prepareNeckwear*(cloth=pressedLinen):NeckwearRig =
  if cloth.pointMass==0:raise newException(ValueError,"Expected a neckwear profile")
  NeckwearRig(keys:SupportKeys(),cloth:cloth,hung:movementOnly)

proc asCut*():NeckwearFrame =
  ## A tie and shirt points that have not moved from their pattern.
  result=NeckwearFrame()
  for p in NeckPiece:result.offset[p]=newSeq[Vec3]((pieceCols[p]+1)*(pieceRows[p]+1))

func position(keys:SupportKeys,p:NeckPiece,i:int,t:Tick):Point[Local] =
  let tick=max(0'i64,int64(t))
  let j=int(tick div keyTicks)
  let a=keys.samples[j][p][i]
  if tick mod keyTicks==0:return a
  lerp(a,keys.samples[j+1][p][i],float32(tick mod keyTicks)/float32(keyTicks))

proc attach(model:var System,keys:SupportKeys,p:static NeckPiece,
            cloth:NeckwearCloth):Fabric =
  const
    cols=pieceCols[p]
    rows=pieceRows[p]
    width=cols+1
    blade=p==tieBlade
  let rest=keys.samples[0][p]
  let mesh=patch(cols,rows,proc(u,v:float32):Point[Local]=
    rest[int(v*rows.float32+0.5)*width+int(u*cols.float32+0.5)])
  func seam(i:int):PathFn =
    result=func(t:Tick):Point[Local]=keys.position(p,i,t)
  var lining:seq[Particle]
  when not blade:
    # A turned point can double back at its outer corner. Take the
    # pressure direction from the chest, not the curling cloth edge.
    # Its contact origins still ride on the moving shirt.
    func chest(t:Tick):tuple[across,down:Direction[Local]] =
      const n=pieceCols[tieBlade]
      const side=when p==leftPoint:1'f32 else: -1'f32
      let start=keys.position(tieBlade,0,t)
      let across=keys.position(tieBlade,n,t)-start
      result.down=keys.position(tieBlade,12*(n+1)+n div 2,t)-start
      let outward=unit(cross(across,result.down).rawVec3)
      result.across=Direction[Local](across.rawVec3+outward*(side*length(across)*0.06))
    func underFold(i:int):PathFn =
      result=func(t:Tick):Point[Local]=
        let v=float32(i div width)/rows.float32
        let (across,down)=chest(t)
        let normal=unit(cross(across,down).rawVec3)
        # The pressed roll has space to flatten near the collar seam.
        let depth=0.0015*ease(0.68,0.35,v)
        Point[Local](keys.position(p,i,t).rawVec3-normal*depth)
    for i,q in rest:
      let pin=model.particle(q)
      model.pin(pin,underFold(i))
      lining.add pin
  result=model.fabric(mesh,mass=(if blade:cloth.bladeMass else:cloth.pointMass),
    stretch=0.000003,flex=cloth.flex*(if blade:2.5 else:3.5))
  func support(t:Tick):seq[Point[Local]] =
    result=newSeq[Point[Local]](width*(rows+1))
    when blade:
      for i,q in result.mpairs:q=keys.position(p,i,t)
    else:
      let (across,down)=chest(t)
      let start=keys.position(tieBlade,0,t)
      for i,q in result.mpairs:
        q=start+across*(float32(i mod width)/cols.float32)+down*(float32(i div width)/rows.float32)
  # The moving pattern is the outside of the pressed shirt, including
  # the roll and dimple. It can push outward but cannot pull fabric down.
  var travel:seq[Metres]
  when blade:
    # Keep the gathered silk seated in the knot, let the middle flex
    # against the shirt, then restrain it again beneath the lapels.
    for row in 0..rows:
      let v=row.float32/rows.float32
      let free=ease(0,0.38,v)*ease(1,0.67,v)
      let edge=0.22'f32+0.12*v
      for col in 0..cols:
        travel.add metres(cloth.bladeSlack*(edge+(1-edge)*free))
    for i in 0..<width:
      # The gathered top is fed through the knot. Share its extra mass
      # across the course so the knot can rock without a loose centre.
      model.setMass(result.node(i),cloth.knotMass/width)
      model.guideNode(result.node(i),seam(i),Tick(0),travel[i])
      # Trapped beneath the buttoned coat. Leave a little sliding room.
      let endNode=rows*width+i
      model.guideNode(result.node(endNode),seam(endNode),Tick(0),travel[endNode])
  else:
    for i in 0..<width:model.pin(result.node(i),seam(i))
    # A pressed interlining resists sideways sweep without pinning the tip.
    let stay=(rows div 2)*width+cols div 2
    model.guideNode(result.node(stay),seam(stay),Tick(0),metres(0.004),0.40)
  model.drapeOver(result,support,rest,clearance=metres(0),
    travel=metres(if blade:cloth.bladeSlack else:0.022),travelMap=travel,
    friction=cloth.friction*(if blade:1.0 else:0.50),lining=lining)

proc sampleNeckwear*(rig:NeckwearRig,t:Tick,back:Pose,
                     guide:proc(at:Tick):NeckwearGuide {.closure.}):NeckwearFrame =
  ## Grow a prefix only as far as the requested shutter sample. A backward
  ## seek reuses the exact same supports. No fractional pose becomes a key.
  let tick=max(0'i64,int64(t))
  let last=(tick+keyTicks-1) div keyTicks
  while rig.keys.samples.len<=last:
    let key=guide(Tick(int64(rig.keys.samples.len)*keyTicks))
    for p in NeckPiece:
      if key[p].len!=(pieceCols[p]+1)*(pieceRows[p]+1):
        raise newException(ValueError,"Wrong neckwear grid for " & $p)
    rig.keys.samples.add key
  if rig.sim==nil:
    var model:System
    template bindPiece(p:static NeckPiece) =
      rig.panels[p]=model.attach(rig.keys,p,rig.cloth)
    bindPiece(rightPoint)
    bindPiece(leftPoint)
    bindPiece(tieBlade)
    rig.sim=model.simulate(settings(stepTicks=100,iterations=48,damping=19,
      airDensity=0,checkpointSteps=48,maxCheckpoints=40),start=Tick(-14400))
  let frame=rig.sim.sample(Tick(tick))
  result=NeckwearFrame(report:rig.sim.report("neckwear",frame))
  for p in NeckPiece:
    for i in 0..<(pieceCols[p]+1)*(pieceRows[p]+1):
      let delta=frame.position(rig.panels[p].node(i))-rig.keys.position(p,i,Tick(tick))
      result.offset[p].add apply(back,delta).rawVec3
  for i in 0..pieceCols[tieBlade]:
    result.knot=result.knot+result.offset[tieBlade][i]*(1'f32/(pieceCols[tieBlade]+1))
