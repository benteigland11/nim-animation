# Included by procession. Compile one simulation node per shared pattern
# corner, including the three-way junctions under the pelvis.
const
  strideU=4
  strideV=2
  clothTicks=800
type LegLength* {.pure.} = enum full, cropped, bermuda, midThigh

func hemRow(length:LegLength):int =
  [0,14,38,50][length.ord]

# Build only the retained courses. A shorts hem has no links to the
# knee or shin. Keep the rise and its original ordering for the coat.
func legGrid(hem:int):tuple[lookup:array[skinSize,int],ids:seq[int],faces:seq[array[3,int32]]] =
  doAssert hem mod strideV==0 and hem>=0 and hem<legRows-2
  var lut:array[skinSize,int]
  var ids:seq[int]
  var faces:seq[array[3,int32]]
  template sew(indices:untyped,cols,rows:static[int],start:int) =
    static:doAssert cols mod strideU==0 and rows mod strideV==0
    for j in countup(start,rows,strideV):
      for i in countup(0,cols-1,strideU):
        let k=indices[j*cols+i]
        if lut[k]==0:
          ids.add k
          lut[k]=ids.len
        if j>start:
          let prior=(i+cols-strideU) mod cols
          if i!=0:
            let a=int32(lut[indices[(j-strideV)*cols+prior]]-1)
            let b=int32(lut[indices[(j-strideV)*cols+i]]-1)
            let c=int32(lut[k]-1)
            let d=int32(lut[indices[j*cols+prior]]-1)
            faces.add [a,b,c]
            faces.add [a,c,d]
      if j>start:
        let a=int32(lut[indices[(j-strideV+1)*cols-strideU]]-1)
        let b=int32(lut[indices[(j-strideV)*cols]]-1)
        let c=int32(lut[indices[j*cols]]-1)
        let d=int32(lut[indices[(j+1)*cols-strideU]]-1)
        faces.add [a,b,c]
        faces.add [a,c,d]
  sew(limbMap[0],legCols,legRows,hem)
  sew(limbMap[1],legCols,legRows,hem)
  sew(riseMap,riseCols,riseRows,0)
  (lookup:lut,ids:ids,faces:faces)
const legGrids=block:
  var grids:array[LegLength,typeof(legGrid(0))]
  for length in LegLength:grids[length]=legGrid(length.hemRow)
  grids

type
  TrouserLine* = object
    cuff,knee,press,extra:float32
  TrouserPattern* = object
    length:LegLength
    line:TrouserLine
    ease,mass,stretch,bend:float32
  TrouserTake* = ref object
    length:LegLength
    supports:seq[seq[Point[Local]]]
    sim:Simulation
    sheet:Fabric
  StrideTrack* = proc(t:Tick):WalkBeat {.closure,noSideEffect.}

func trouserLine*(cuffMm,kneeMm:float32,pressMm=4'f32,breakMm=6'f32):TrouserLine =
  ## Minimum cuff and knee circumferences, pressed ridge height and
  ## spare warp for the break above the shoe. All dimensions in mm.
  if not (cuffMm in 310'f32..470'f32 and kneeMm in 380'f32..520'f32 and
          kneeMm>=cuffMm and kneeMm-cuffMm<=145 and pressMm in 0'f32..6'f32 and breakMm in 0'f32..20'f32):
    raise newException(ValueError,"Invalid trouser opening or knee circumference")
  TrouserLine(cuff:cuffMm*0.001/Turn,knee:kneeMm*0.001/Turn,press:pressMm*0.001,extra:breakMm*0.001)

const straightLeg* = trouserLine(406,466)

func trouserPattern*(easeMm=15'f32,massKg=0.48'f32,stretch=0.00004'f32,
                     bend=0.011'f32,line=straightLeg):TrouserPattern =
  if not (line.cuff>0 and easeMm in 6'f32..30'f32 and massKg in 0.1'f32..1.5'f32 and
      stretch in 0.000001'f32..0.001 and bend in 0.0001'f32..0.1):
    raise newException(ValueError,"Invalid trouser ease or cloth")
  TrouserPattern(line:line,ease:easeMm*0.001,mass:massKg,stretch:stretch,bend:bend)

func hemmed*(pattern:TrouserPattern,length:LegLength):TrouserPattern =
  ## Change the free edge without changing the waist, material or fit.
  if pattern.mass<=0:raise newException(ValueError,"Missing trouser pattern")
  result=pattern
  result.length=length

func legLength*(pattern:TrouserPattern):LegLength=pattern.length
func legLength*(take:TrouserTake):LegLength =
  if take==nil:LegLength.full else:take.length

func legParticles*(take:TrouserTake):int =
  if take==nil:0 else:legGrids[take.length].ids.len

func trouserTape*(shell:Mesh,left=false,cut=LegLength.full):tuple[cuffMm,kneeMm:float32] =
  ## Tape the free hem and knee in motion. Shorts have no knee course (zero).
  if shell==nil or shell.vertices.len!=skinSize:
    raise newException(ValueError,"Expected a welded trouser shell")
  const kneeRow=round(legRows.float32*0.5/0.875).int
  template circumference(row:int):float32 =
    var distance=0'f32
    for i in 0..<legCols:
      let a=limbMap[int(left)][row*legCols+i]
      let b=limbMap[int(left)][row*legCols+(i+1) mod legCols]
      distance+=length((shell.vertices[a]-shell.vertices[b]).rawVec3)
    1000*distance
  result.cuffMm=circumference(cut.hemRow)
  if cut.hemRow<=kneeRow:result.kneeMm=circumference(kneeRow)

func hemOverhang*(frame:DrapeFrame,shell:Mesh,front=false):float32 =
  ## Signed projection of the outer hem past the trousers in profile, mm.
  ## Compare points within 24 mm of the same height. This is a silhouette
  ## measurement, independent of the closest triangle contact distance.
  if frame==nil or frame.garment.len!=(drapeRows+1)*frame.garmentColumns or
      shell==nil or shell.vertices.len!=skinSize:
    raise newException(ValueError,"Expected a fitted coat and welded trousers")
  let sign=if front:1'f32 else: -1'f32
  var hem= -Inf.float32
  var height=0'f32
  for j in drapeRows*frame.garmentColumns..<frame.garment.len:
    let q=frame.garment[j]
    if sign*q.z>hem:
      hem=sign*q.z
      height=q.y
  var seat= -Inf.float32
  for p in shell.vertices:
    if abs(p.y-height)<0.024:seat=max(seat,p.z*sign)
  if seat == -Inf.float32:raise newException(ValueError,"Hem above trouser waist")
  1000*(hem-seat)

func supportAt(points:seq[seq[Point[Local]]],t:Tick):seq[Point[Local]] =
  let tick=clamp(int64(t),0'i64,int64(points.high*clothTicks))
  let a=int(tick div clothTicks)
  let f=float32(tick mod clothTicks)/clothTicks
  result=points[a]
  if f>0:
    for i,p in result.mpairs:p=lerp(p,points[a+1][i],f)

func requireLegLimits*(plan:AnatomyPlan,w:WalkPose) =
  ## Reject unreachable IK solutions instead of changing a planted foot.
  for leg in w.legs:
    let thigh=unit(leg.knee-leg.hip)
    let shin=unit(leg.ankle-leg.knee)
    let knee=arccos(clamp(dot(thigh,shin),-1'f32,1'f32))
    let hip=arctan2(thigh[2],-thigh[1])
    if plan.restricted(kneeFlex,knee)!=knee or plan.restricted(hipFlex,hip)!=hip:
      raise newException(ValueError,"Lower limb outside compiled limits")

proc sewTrousers*(actor:BodyTake,legs:LegTake,track:StrideTrack,last:Tick,
                  pattern=trouserPattern()):TrouserTake =
  ## Grade once in a neutral stance. Contact positions come from the
  ## moving welded skin, never from the previous frame of the garment.
  if actor==nil or legs==nil or track==nil or int64(last)<0 or int64(last) mod clothTicks!=0 or pattern.mass<=0:
    raise newException(ValueError,"Expected a lower body and a complete contact interval")
  let plan=actor.bodyPlan
  let first=track(Tick(0))
  var neutral=first
  neutral.gait.twist=0
  neutral.gait.tilt=0
  for i,leg in neutral.gait.legs.mpairs:
    let thigh=length(leg.knee-leg.hip)
    let shin=length(leg.ankle-leg.knee)
    leg.hip=neutral.gait.pelvis+vec3(0.089*(2*i.float32-1),0,0)
    leg.knee=leg.hip-vec3(0,thigh,0)
    leg.ankle=leg.knee-vec3(0,shin,0)
  let shape=actor.torsoSection(Tick(0))
  let rest=lowerBody(neutral,shape).surface
  template coarse:untyped=legGrids[pattern.length]
  let cut=Mesh(triangles:coarse.faces)
  # Grade the cut on rings about the neutral shin instead of copying
  # the ankle and calf muscles into the trouser block.
  var room,drop,travel:array[skinSize,float32]
  for side,leg in neutral.gait.legs:
    for j in countup(pattern.length.hemRow,legRows,strideV):
      let height=j.float32/legRows*0.875
      let blend=ease(0.73,0.47,height)

      let size=pattern.line
      let target=size.cuff+(size.knee-size.cuff)*min(1'f32,2*height)
      for i in countup(0,legCols-1,strideU):
        let k=limbMap[side][j*legCols+i]
        let d=(rest.vertices[k].rawVec3-leg.ankle)
        let width=sqrt(d[0]*d[0]+d[2]*d[2])
        let a=Turn*i.float32/legCols
        let press=size.press*ridge(sin(a)/0.19)
        room[k]=blend*(max(0'f32,target-width-pattern.ease)+press)
        # The inseam and back of the cuff stay short. Lengthen the
        # front warp over the instep before the engine measures links.
        if pattern.length==LegLength.full:drop[k]=size.extra*ease(-0.75,0.8,cos(a))*ease(0.22,0,height)
        # Allow a loose ankle and ease into a closer upper outseam.
        let ankle=max(0.047'f32,size.cuff-0.014)
        let outer=ease(0.35,0.86,sin(a)*(2*side-1).float32)
        travel[k]=0.026+(ankle-0.026)*ease(0.56,0.13,height)-
          0.012*outer*ease(0.48,0.61,height)*ease(0.875,0.80,height)
  var limits:seq[Metres]
  for k in coarse.ids:
    limits.add metres(if travel[k]>0:travel[k] else:0.026'f32)
    let waist=k>=skinSize-riseCols
    let allowance=if waist:0'f32 elif k>=riseStart:0.006'f32 else:pattern.ease+room[k]
    cut.vertices.add Point[Local](rest.vertices[k].rawVec3+rest.normals[k].rawVec3*allowance-vec3(0,drop[k],0))
    cut.normals.add rest.normals[k]
    cut.uv.add rest.uv[k]
  var frames:seq[seq[Point[Local]]]
  proc fitted(n:int):seq[Point[Local]] =
    let t=Tick(n*clothTicks)
    let beat=track(t)
    plan.requireLegLimits(beat.gait)
    let body=lowerBody(beat,actor.torsoSection(t),legs.sampleLegs(t))
    for k in coarse.ids:result.add body.surface.vertices[k]
  let count=int(int64(last) div clothTicks)+1
  # Copies of the process are only safe before a graphics card is opened.
  if movementOnly:frames=spread(count,fitted)
  else:
    for n in 0..<count:frames.add fitted(n)
  var system:System
  let fraction=coarse.faces.len.float32/legGrids[LegLength.full].faces.len.float32
  let cloth=system.fabric(cut,pattern.mass*fraction,pattern.stretch,pattern.bend)
  func contact(t:Tick):seq[Point[Local]]=supportAt(frames,t)
  func belt(i:int):PathFn =
    result=func(t:Tick):Point[Local]=
      let tick=clamp(int64(t),0'i64,last.int64)
      let a=int(tick div clothTicks)
      lerp(frames[a][i],frames[min(a+1,frames.high)][i],float32(tick mod clothTicks)/clothTicks)
  var initial=frames[0]
  for i,k in coarse.ids:
    if k>=skinSize-riseCols:system.pin(cloth.node(i),belt(i))
    else:initial[i]=Point[Local](initial[i].rawVec3+cut.normals[i].rawVec3*(pattern.ease+room[k]))
  system.drapeOver(cloth,contact,initial,clearance=metres(0.004),friction=0.36,travelMap=limits)
  # Rounded instep and heel counter follow each planted or rolling shoe.
  # Face contacts catch the open cuff even between neighbouring nodes.
  func shoe(side:int,z:float32):PathFn =
    result=func(t:Tick):Point[Local]=
      let foot=track(Tick(clamp(int64(t),0'i64,int64(last)))).gait.legs[side]
      apply(foot.footMount(side==1),localPoint(0,-0.023,z))
  if pattern.length==LegLength.full:
    for side in 0..1:
      system.faceSphere(shoe(side,0.064),metres(0.048),0.4)
      system.faceSphere(shoe(side,-0.029),metres(0.046),0.4)
  result=TrouserTake(length:pattern.length,sheet:cloth,supports:frames,sim:system.simulate(
    settings(stepTicks=200,iterations=9,damping=12,airDensity=0),start=Tick(-9600)))

proc clearShell(skin:Mesh,proposed:sink seq[Vec3],t:Tick,hem=0):Mesh =
  # The static fitting shell and the simulated garment have the same
  # contact obligation. Resolve the outer layer against immutable skin.
  var offsets=move(proposed)
  # A coarse strip can bridge both sides of a narrow fold. Estimate the
  # local radius of concavity from the normal change along each edge.
  # Bound slip before testing triangle interiors against the whole wearer.
  var radius=newSeq[float32](skinSize)
  var inner,outer=newSeq[Vec3](skinSize)
  for i,p in skin.vertices:
    inner[i]=p.rawVec3
    radius[i]=Inf
  var uncovered:array[skinSize,bool]
  for side in 0..1:
    for i in 0..<hem*legCols:uncovered[limbMap[side][i]]=true
  var faces:seq[array[3,int32]]
  for face in skin.triangles:
    if uncovered[face[0]] or uncovered[face[1]] or uncovered[face[2]]:continue
    if max(face[0],max(face[1],face[2]))<skinSize-riseCols:faces.add face
    for j,a in face:
      let b=face[(j+1) mod 3]
      let edge=inner[b]-inner[a]
      let dn=skin.normals[b].rawVec3-skin.normals[a].rawVec3
      if dot(edge,dn)<0:
        let limit=0.4*length(edge)/max(1e-6'f32,length(dn))
        radius[a]=min(radius[a],limit)
        radius[b]=min(radius[b],limit)
  for i,d in offsets.mpairs:
    let factor=min(1'f32,radius[i]/max(1e-8'f32,length(d)))
    d=d*factor
    outer[i]=inner[i]+d
  # Backtrack only inside the offending material neighbourhood. Keep the
  # waist pinned and a positive outward thickness where slip is exhausted.
  for iteration in 0..23:
    let hit=meshClearance(inner,skin.triangles,outer,faces)
    if hit.distance>0.000035:break
    if iteration==23:raise newException(ValueError,"Unresolved trouser contact at tick " & $int64(t) & " " & $hit)
    let centre=vec3(float32(hit.pointB[0]),float32(hit.pointB[1]),float32(hit.pointB[2]))
    let f=faces[hit.faceB]
    let span=2*max(length(inner[f[0]]-inner[f[1]]),length(inner[f[2]]-inner[f[1]]))
    for i,d in offsets.mpairs:
      let dist=length(centre-inner[i])
      let weight=ease(span+0.065,span+0.024,dist)
      if weight==0:continue
      let normal=skin.normals[i].rawVec3
      # A close stance may leave less than 1 mm between the thighs.
      # Keep reducing the local shell offset until it clears both surfaces.
      let depth=dot(d,normal)
      let reduced=clamp(0.5*depth,0.0001'f32,0.001'f32)
      d=d*(1-weight)+normal*(weight*min(reduced,depth))
      outer[i]=inner[i]+d
  var k= -1
  result=skin.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    inc k
    Point[Local](p.rawVec3+offsets[k]))
  if hem>0:
    # Preserve welded vertex IDs for the waistband and measuring tape.
    # Emit no skin-coincident triangles below the cut in mesh exports.
    var visible:seq[array[3,int32]]
    for face in skin.triangles:
      if not (uncovered[face[0]] or uncovered[face[1]] or uncovered[face[2]]):
        visible.add face
    result.triangles=move(visible)
  for i in skinSize-riseCols..<skinSize:result.normals[i]=skin.normals[i]

proc bridgeSeat(body:LowerBody,offsets:var seq[Vec3]) =
  # A coarse face can hinge abruptly across the line where two legs
  # meet the pelvis. Relax the *cloth* across that weld, then project
  # outwards against the unchanged wearer. Stay off the pinned belt.
  let skin=body.surface
  let back=inverse(pelvisSpace(body.gait)).value
  var weights=newSeq[float32](skinSize)
  var ring:seq[int]
  for i,v in skin.vertices:
    let p=apply(back,v).rawVec3
    if p[1] < -0.22 or p[1]>0.09 or p[2]>0.105:continue
    # Carry the blend around the lateral seam so a moving crease
    # cannot stop abruptly at the outer face of the thigh.
    let outer=ease(0.072,0.143,abs(p[0]))
    let wrap=max(ease(0.018,-0.064,p[2]),outer*ease(0.105,0.016,p[2]))
    let w=wrap*ease(-0.22,-0.13,p[1])*ease(0.09,0.014,p[1])
    if w>0 and i<skinSize-riseCols:
      ring.add i
      weights[i]=w
  var neighbours=newSeq[seq[int]](skinSize)
  for face in skin.triangles:
    for i,k in face:
      if weights[k]>0:neighbours[k].add face[(i+1) mod 3]
  var next=newSeq[Vec3](ring.len)
  for pass in 0..<9:
    for i,k in ring:
      var sum:Vec3
      for j in neighbours[k]:sum=sum+skin.vertices[j].rawVec3+offsets[j]
      let delta=sum*(1'f32/neighbours[k].len.float32)-skin.vertices[k].rawVec3
      let d=offsets[k]+(delta-offsets[k])*(0.52*weights[k])
      let axis=skin.normals[k].rawVec3
      next[i]=d+axis*max(0'f32,0.003-dot(d,axis))
    for i,k in ring:offsets[k]=next[i]

proc dressedLegs*(take:TrouserTake,body:LowerBody,t:Tick):Mesh =
  ## Prolong the solved displacements to the high-resolution seam mesh.
  let skin=body.surface
  let frame=take.sim.sample(t)
  let points=supportAt(take.supports,t)
  template coarse:untyped=legGrids[take.length]
  var delta=newSeq[Vec3](points.len)
  for i,p in points:delta[i]=(frame.position(take.sheet.node(i))-p).rawVec3
  var offsets=newSeq[Vec3](skinSize)
  template spread(indices:untyped,cols,rows:static[int],start:int) =
    for j in start..rows:
      let y=j-j mod strideV
      let v=(j-y).float32/strideV
      for i in 0..<cols:
        let x=i-i mod strideU
        let u=(i-x).float32/strideU
        let k=indices[j*cols+i]
        template at(a,b:int):Vec3=delta[coarse.lookup[indices[min(b,rows)*cols+(a mod cols)]]-1]
        let d=(at(x,y)*(1-u)+at(x+strideU,y)*u)*(1-v)+
          (at(x,y+strideV)*(1-u)+at(x+strideU,y+strideV)*u)*v
        let axis=skin.normals[k].rawVec3
        let depth=dot(d,axis)
        # Resolve contact on the fine surface too. The waistband is sewn.
        let room=if k>=riseStart:ease(1,0.69,(j.float32/rows)) else:1'f32
        offsets[k]=(axis*max(0.003'f32,depth)+(d-axis*depth)*0.45)*room
  let hem=take.length.hemRow
  spread(limbMap[0],legCols,legRows,hem)
  spread(limbMap[1],legCols,legRows,hem)
  spread(riseMap,riseCols,riseRows,0)
  body.bridgeSeat(offsets)
  clearShell(skin,move(offsets),t,hem)

proc waistbandTrack*(take:TrouserTake):SurfaceTrack =
  ## Sample the outer cloth on its mechanical clock before fitting the
  ## next layer. Like the body bake this track can be read in any order.
  var poses:seq[seq[Point[Local]]]
  for n,surface in take.supports:
    let frame=take.sim.sample(Tick(n*clothTicks))
    var points:seq[Point[Local]]
    for i,k in legGrids[take.length].ids:
      if k<riseStart and k mod legSize < legCols*(legRows-16):continue
      points.add frame.position(take.sheet.node(i))
    poses.add move(points)
  result=func(t:Tick):seq[Point[Local]]=supportAt(poses,t)
