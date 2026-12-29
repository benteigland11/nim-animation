# Included by procession. Build the anatomical mesh before fitting any costume.
import std/tables

proc joinNape(skin,head:Mesh,base:array[drapeCols,int32],eyeY,radius:float32,collar:Pose) =
  # Extract the single oriented open boundary. Use the undeformed head
  # to bind the seam so a nod never advances an index along the throat.
  if head.varying.len!=head.vertices.len or head.vertices.len==0:
    raise newException(ValueError,"Expected a welded head with rest coordinates")
  var border=initTable[(int32,int32),bool]()
  for face in head.triangles:
    for i,a in face:
      let b=face[(i+1) mod 3]
      if border.hasKey((b,a)):border.del((b,a))
      else:border[(a,b)]=true
  if border.len<3:
    raise newException(ValueError,"Expected a single supported neck loop")
  var prev=initTable[int32,int32]()
  var first= -1'i32
  var best= -Inf.float32
  for (a,b) in border.keys:
    if b in prev:raise newException(ValueError,"Branched head boundary")
    prev[b]=a
    let p=head.varying[b]
    let score=p[2]-abs(p[0])
    if score>best or (score==best and b<first):
      best=score
      first=b
  if first<0:raise newException(ValueError,"Expected open neck on cast head")
  var loop:seq[int32]
  var k=first
  while true:
    if k notin prev or loop.len>=prev.len:
      raise newException(ValueError,"Incomplete head boundary")
    loop.add k
    k=prev[k]
    if k==first:break
  if loop.len!=prev.len:raise newException(ValueError,"Expected one head boundary")
  # Locate each point by its polar angle on the neutral section. Smooth
  # the angular parameter across the cropped ends of the original scan.
  var centre:Vec3
  for i in loop:centre=centre+head.varying[i]
  centre=centre*(1'f32/loop.len.float32)
  var arc=newSeq[float32](loop.len+1)
  for j,i in loop:
    let v=head.varying[i]-centre
    var a=arctan2(-v[0],v[2])/Turn
    if a < -0.20 or (j>loop.len div 2 and a<0.25):a+=1
    arc[j]=a
  arc[0]=0
  arc[^1]=1
  for pass in 0..<14:
    let old=arc
    for i in 1..<loop.len:arc[i]=0.25*(old[i-1]+2*old[i]+old[i+1])
  let pitch=min(0.001'f32,0.5'f32/loop.len.float32)
  for i in 1..<loop.len:
    arc[i]=clamp(arc[i],arc[i-1]+pitch,1-pitch*(loop.len-i).float32)
  let start=skin.vertices.len.int32
  for p in head.vertices:
    skin.vertices.add p
    skin.normals.add Normal[Local](vec3(0,1,0))
    skin.uv.add [0'f32,0]
  for f in head.triangles:skin.triangles.add [f[0]+start,f[1]+start,f[2]+start]
  var ring:seq[int32]
  for i in loop:ring.add i+start
  var i,j:int
  while i<loop.len or j<drapeCols:
    let a=ring[i mod ring.len]
    let b=base[j mod drapeCols]
    if i<loop.len and (j==drapeCols or arc[i+1]*drapeCols<=j.float32+1):
      skin.triangles.add [a,ring[(i+1) mod ring.len],b]
      inc i
    else:
      skin.triangles.add [a,base[(j+1) mod drapeCols],b]
      inc j
  # Harmonic relaxation on the cropped neck alone. Preserve expression
  # vertices, including the jaw. Let the root move more slowly than the neck.
  var around=newSeq[seq[int32]](skin.vertices.len)
  for face in skin.triangles:
    for j,id in face:
      around[id].add face[(j+1) mod 3]
  var band=ring
  var level=newSeq[int](head.vertices.len)
  for v in ring:level[v-start]=1
  var idx=0
  while idx<band.len:
    let id=band[idx]
    inc idx
    if level[id-start]>=26:continue
    for u in around[id]:
      if u>=start and level[u-start]==0:
        band.add u
        level[u-start]=level[id-start]+1
  band.add base
  var next=newSeq[Vec3](band.len)
  var weights=newSeq[float32](band.len)
  for j,id in band:
    if id<start:weights[j]=0.034
    else:
      let v=head.varying[id-start]
      let nape=ease(0.008,-0.043,v[2])
      let drop=eyeY-v[1]+0.037*nape
      weights[j]=0.72*ease(0.091,0.129,drop)*ease(0.062,0.035,v[2])
  let inv=inverse(collar)
  if inv.issues.len!=0:raise newException(ValueError,"Invalid neck frame")
  let into=inv.value
  # Support the neck inside the transition. The front root sits lower
  # than the nape. Move the SCM towards the sternum as it descends.
  proc support(p:Vec3):Vec3 =
    let q=apply(into,Point[Local](p)).rawVec3
    let drop= -q[1]
    let offset=vec3(q[0],0,q[2]+0.013+0.011*ease(0.093,0.17,drop))
    let r=length(offset)
    if r<=0.001:return p
    let dir=offset*(1'f32/r)
    let a=abs(dir[0])
    let c=dir[2]
    let front=max(c,0'f32)
    let rear=max(-c,0'f32)
    let high=ease(0.072+0.035*front,0.139+0.016*front,drop)
    let low=ease(0.186+0.017*front,0.143+0.015*front,drop)
    let u=ease(0.078,0.186,drop)
    let scm=ridge((a-0.98+0.57*u)/0.16)*ease(0,0.46,c)
    let target=radius*(0.90+0.13*u+0.085*scm+0.055*rear)
    let d=target-r
    let push=0.5*(sqrt(d*d+0.000004)+d)
    result=p+apply(collar,Direction[Local](dir)).rawVec3*(push*high*low)
  template relaxNeck(passes:static[int],afterSupport:static[bool]) =
    for pass in 0..<passes:
      for j,id in band:
        var avg:Vec3
        for u in around[id]:avg=avg+skin.vertices[u].rawVec3
        let p=skin.vertices[id].rawVec3
        when afterSupport:
          let w=if id<start:0.105 else:weights[j]*0.85
        else:
          let w=weights[j]
        next[j]=p+(avg*(1'f32/around[id].len.float32)-p)*w
      for j,id in band:skin.vertices[id]=Point[Local](next[j])
  relaxNeck(150,false)
  for j,id in band:
    let p=skin.vertices[id].rawVec3
    let w=if id<start:0.72'f32 else:min(1'f32,weights[j]*2)
    skin.vertices[id]=Point[Local](p+(support(p)-p)*w)
  relaxNeck(23,true)

# Sample a denser skin over the chest and proximal humerus. Membership
# comes from the sewn courses, never facing, stretch or camera distance.
type ChestGrid = array[waistRow,array[drapeCols,int32]]

const armholeCols=20 # four top and bottom edges and six on either side

proc refineChest(mesh:Mesh,grid:ChestGrid,armStarts:array[2,int],visible:var seq[bool]):seq[bool] =
  static:doAssert drapeCols==40 and waistRow>14
  template pos(id:untyped):Vec3=mesh.vertices[id].rawVec3
  var patch=newSeq[bool](mesh.vertices.len)
  for row in 1..14:
    for col,id in grid[row]:
      if id!=0 and abs(col-20)>=6:patch[id]=true
  for start in armStarts:
    for id in start..<start+7*armholeCols:patch[id]=true
  # Split an edge on both incident triangles. The transition has just
  # one marked edge, the interior three. Keep the neck loop intact.
  for pass in 0..<2:
    var mids=initTable[(int32,int32),int32]()
    var faces:seq[array[3,int32]]
    for f in mesh.triangles:
      var mid:array[3,int32]
      var count,last:int
      for j,a in f:
        let b=f[(j+1) mod 3]
        if patch[a] and patch[b]:
          let key=(min(a,b),max(a,b))
          let k=mids.mgetOrPut(key,mesh.vertices.len.int32)
          if k==mesh.vertices.len:
            mesh.vertices.add Point[Local]((pos(a)+pos(b))*0.5)
            mesh.normals.add Normal[Local](vec3(0,1,0))
            mesh.uv.add [0'f32,0]
            if visible.len>0:visible.add visible[a] and visible[b]
            patch.add true
          mid[j]=k
          inc count
          last=j
      case count
      of 0:faces.add f
      of 1:
        let c=f[(last+2) mod 3]
        faces.add [f[last],mid[last],c]
        faces.add [mid[last],f[(last+1) mod 3],c]
      else:
        for j,a in f:faces.add [a,mid[j],mid[(j+2) mod 3]]
        faces.add mid
    mesh.triangles=move(faces)
    # Smooth inside the patch only. Freeze the transition to the coarse
    # rings so neither the throat nor the arm below the insertion drifts.
    for sweep in 0..3:
      var sum=newSeq[Vec3](patch.len)
      var degree=newSeq[int](patch.len)
      var border=newSeq[bool](patch.len)
      for f in mesh.triangles:
        for j,a in f:
          let b=f[(j+1) mod 3]
          if patch[a]:
            if not patch[b]:border[a]=true
            else:
              sum[a]=sum[a]+pos(b)
              inc degree[a]
      for i,n in degree:
        if n>0 and not border[i]:mesh.vertices[i]=Point[Local](pos(i)*0.43+sum[i]*(0.57/n.float32))

  move(patch)

proc modelChest(mesh:Mesh,grid:ChestGrid,armStarts:array[2,int],bones:TrunkBones,
                tissues:array[2,ArmTissue],visible:var seq[bool]) =
  # Use millimetres in the posed thoracic frame. The outer arm has a
  # separate moving basis so cap detail follows the humerus.
  template pos(id:untyped):Vec3=mesh.vertices[id].rawVec3
  let patch=mesh.refineChest(grid,armStarts,visible)
  let centre=pos(grid[4][0])
  let across=unit(pos(grid[12][30])-pos(grid[12][10]))
  let front=unit(cross(across,bones.spine[^1]-bones.spine[0]))
  let up=cross(front,across)
  let scale=clamp(length(bones.arm[1][0]-bones.arm[0][0])/0.36,0.8'f32,1.2'f32)
  var radius:array[2,float32]
  for i,muscle in tissues:
    radius[i]=1000*muscle.skinRadius(0.17,0,1)
  for id,active in patch:
    if not active:continue
    let p=pos(id)
    let d=(p-centre)*1000
    let lateral=dot(d,across)
    let side=int(lateral>0)
    let arm=bones.arm[side]
    let x=abs(lateral)/scale
    let y=dot(d,up)
    let z=dot(d,front)
    let axis=unit(arm[1]-arm[0])
    let reach=ease(0.88,0.20,-dot(axis,up))
    let load=tissues[side].activation
    # Roll over the medial end of the clavicle, then sweep out and
    # back to the acromion. Move the lateral end with the socket.
    let rise=dot(arm[0]-centre,up)*1000+26
    let u=clamp(x/155,0'f32,1'f32)
    let height= -3+32*u-3*sin(PI.float32*2*u)+u*u*rise
    let h=y-height
    let collar=ease(2,20,x)*ease(157,116,x)
    let bone=collar*(5.3*ridge(h/11)-3.5*ridge((h-17)/14)-
      1.3*ridge((h+17)/16))
    let notch= -3.1*ridge(x/14)*ridge((y-4)/12)
    # Follow the diagonal interval from the outer clavicle to the
    # anterior fold. The reaching arm draws the fold up the chest.
    let gap=x-108+0.53*h
    let groove=ridge(gap/16)*ridge((h+37)/48)
    let wall=ease(-58,-10,z)*ease(46,26,y)*ease(-136,-110,y)
    let tendon=2.7*ridge((x-25-0.52*y)/10)*ridge((y-21)/21)
    let crease=ridge(x/11)*ridge((y+52)/52)
    let pec=wall*(bone+notch+tendon-3.2*crease-6.8*groove*(1-0.55*reach))
    # Deltoid heads converge onto the outer humerus. Evaluate in the
    # transported arm basis, including during flexion and protraction.
    let outDir=bones.armOutward[side]
    let forward=cross(axis,outDir)*(2*side.float32-1)
    let v=(p-arm[0])*1000
    let run=dot(v,axis)
    let radial=v-axis*run
    let r=length(radial)
    let normal=radial*(1'f32/max(1'f32,r))
    let a=dot(normal,forward)
    let b=dot(normal,outDir)
    let drop=clamp(run/124,0'f32,1'f32)
    let arc=0.97-0.49*drop
    let anterior=(10+4*load[ArmHead.frontDeltoid])*ridge((a-arc)/0.41)
    let posterior=(7+3*load[ArmHead.rearDeltoid])*ridge((a+arc)/0.46)
    let middle=(9+4*load[ArmHead.middleDeltoid])*ridge(a/0.68)
    let insertion=107-23*abs(a)
    let band=ease(-0.74,0.19,b)*ease(7,46,r)*ease(106,64,r)
    let cap=(anterior+posterior+middle)*ridge((run-24)/69)*
      ease(-54,-8,run)*ease(insertion+24,insertion-28,run)
    let deltoid=band*(cap-2.0*ridge((run-insertion)/29))
    let shoulder=ridge((x-174)/38)*ridge((y-2)/40)*ridge((z+55)/56)
    # Fairing the armhole can cut through the middle head on a lift.
    # Support the lateral sheet from the muscle radius, rolling off
    # towards the shoulder tip and both axillary folds.
    let offset=front*pec+normal*deltoid+up*(6.5*shoulder*(1-reach))
    let outer=dot(v,outDir)
    # The lateral bearing becomes the top of the arm on abduction.
    # The deltoid is already present in skinRadius there. Only replace
    # volume lost to fairing instead of adding a second muscle.
    let overlap=ease(0.31,0.86,dot(outDir,up))
    let support=radius[side]*(0.18+0.30*reach)*(1-overlap)*
      ridge((run-19-18*reach)/60)*ridge(dot(v,forward)/51)*ease(-22,26,outer)
    var relief=offset+outDir*support
    if overlap>0 and run > -78 and run<160 and b>0 and r>1:
      let u=clamp(run/(1000*length(arm[1]-arm[0])),0'f32,1'f32)
      let target=1000*tissues[side].skinRadius(u,a,b)
      let influence=overlap*ease(-78,0,run)*ease(160,72,run)*ease(0,0.82,b)
      # Blend along the surface normal, retaining the cap's curvature
      # and leaving the axillary side and the inner clavicle free.
      let error=r+dot(relief,normal)-target*(1+0.14*ridge((run-8)/62))
      relief=relief-normal*(influence*error)
    mesh.vertices[id]=Point[Local](p+relief*0.001)

func armSections(bones:TrunkBones,side:int,muscle:ArmTissue):array[21,array[armholeCols,Vec3]] =
  # Share the transported section frames and the flexed elbow with the body study.
  let arm=bones.arm[side]
  let upper=unit(arm[1]-arm[0])
  let lower=unit(arm[2]-arm[1])
  let humerus=length(arm[1]-arm[0])
  let forearm=length(arm[2]-arm[1])
  let turn=ease(0.50,0.20,dot(upper,lower))
  var transverse=bones.armOutward[side]
  for ring in 1..21:
    let u=0.15+0.85*ring.float32/10
    let v=max(0'f32,(ring.float32-10)/11)
    var centre=if ring<=10:arm[0]+(arm[1]-arm[0])*u else:arm[1]+(arm[2]-arm[1])*v
    let blend=ease(8,12,ring.float32)
    var axis=unit(upper*(1-blend)+lower*blend)
    if turn>0:
      # Ease the inside of a flexed elbow around the joint instead
      # of stacking several circumferences on one sharp corner.
      let radius=0.34'f32*min(humerus,forearm)
      let d=if ring<=10:(u-1)*humerus else:v*forearm
      let a=clamp(0.5'f32*(1+d/radius),0'f32,1'f32)
      let run=if d>=radius:d else:radius*a*a
      let curve=arm[1]+upper*(d-run)+lower*run
      centre=centre+(curve-centre)*turn
      axis=unit(axis*(1-turn)+unit(upper*(1-a)+lower*a)*turn)
    transverse=unit(transverse-axis*dot(transverse,axis))
    let across=cross(axis,transverse)
    for i in 0..<armholeCols:
      let angle=Turn*(i.float32-2)/armholeCols.float32
      # The armhole uses the torso winding, so the flexor direction
      # around the ring reverses between left and right.
      let radius=if ring<=10:
          muscle.skinRadius(u,(2*side.float32-1)*sin(angle),cos(angle))
        else:0.036+0.009*sin(PI.float32*v)-0.011*v
      result[ring-1][i]=centre+(transverse*cos(angle)+across*sin(angle))*radius

proc addExposedArms*(art:var Sculpture,site:Mount,actor:BodyTake,t:Tick,frame:DrapeFrame,skin:Finish) =
  ## Continue the anatomical arm a few courses under the moving hem.
  if frame.sleeveLength==SleeveLength.full:return
  let start=case frame.sleeveLength
    of SleeveLength.threeQuarter:12
    of SleeveLength.elbow:6
    else:3
  let bones=actor.bonesAt(t)
  for side in 0..1:
    let sections=armSections(bones,side,actor.armAt(t,side))
    let surface=patch(armholeCols,20-start,proc(u,v:float32):Point[Local]=
      let j=start+round(v*(20-start).float32).int
      let col=round(u*armholeCols).int
      if frame.sleeveLength==SleeveLength.short and j<6:
        # Carry the skin under the slanted hem, stopping before the
        # armhole on the inside where the cap is sewn to the ribs.
        let inner=0.5-0.5*cos(Turn*(col.float32-2)/armholeCols)
        let ring=j.float32+inner*2*(6-j).float32/3
        let lo=int(ring)
        return lerp(Point[Local](sections[lo][col]),Point[Local](sections[lo+1][col]),ring-lo.float32)
      Point[Local](sections[j][col]),true)
    art.put(site,"bareArm" & $side,surface,skin)

type SkinArea* {.pure.}=enum whole, neckline, shoulders

proc bodySurface*(actor:BodyTake,legs:LegTake,t:Tick,beat:WalkBeat,layer=adipose,
                  throat:seq[Point[Local]]= @[],head:Mesh=nil,eyeY=0'f32,collar=identity[Local,Local](),
                  area=SkinArea.whole):Mesh =
  ## One indexed, closed study mesh. The waist is sewn 2:1. Arm sockets
  ## reuse the torso perimeter. Pass a posed studyCage in actor space and
  ## its bind eye height to sew the neck, or leave the neck capped.
  if head!=nil and throat.len!=0:
    raise newException(ValueError,"Choose a welded head or capped throat")
  let top=actor.torsoSection(t,layer)
  let mesh=lowerBody(beat,top,legs.sampleLegs(t)).surface
  let bones=actor.bonesAt(t)
  proc vertex(p:Vec3):int32 =
    result=mesh.vertices.len.int32
    mesh.vertices.add Point[Local](p)
    mesh.normals.add Normal[Local](vec3(0,1,0))
    mesh.uv.add [0'f32,0]
  template tri(a,b,c:int32)=mesh.triangles.add [a,b,c]
  proc cap(ids:openArray[int32],reverse:bool) =
    var centre:Vec3
    for id in ids:centre=centre+mesh.vertices[id].rawVec3
    let tip=vertex(centre*(1'f32/ids.len.float32))
    for i,id in ids:
      let next=ids[(i+1) mod ids.len]
      if reverse:tri(next,id,tip)
      else:tri(id,next,tip)
  var grid:ChestGrid
  var armStarts:array[2,int]
  var tissues:array[2,ArmTissue]
  for j,row in grid.mpairs:
    for i,id in row.mpairs:
      if j in 5..9 and (i in 9..11 or i in 29..31):continue
      id=vertex(top.body[j*drapeCols+i].rawVec3)
  if throat.len>0:
    static:doAssert neckCols==drapeCols
    if throat.len!=neckCols*(neckRows+1):
      raise newException(ValueError,"Expected full posed throat sections")
    # Sink the cap just inside the posed head, then blend onto the
    # trapezius. Match the angular ordering used for collar contact.
    var centre:Vec3
    for col in 0..<neckCols:centre=centre+throat[col].rawVec3
    centre=centre*(1'f32/neckCols)
    for i,id in grid[0]:
      let q=throat[i].rawVec3
      let lower=throat[neckRows*neckCols+i].rawVec3
      mesh.vertices[id]=Point[Local](q+vec3(centre[0]-q[0],0,centre[2]-q[2])*(if area==SkinArea.whole:0.10 else:0.017))
      let base=mesh.vertices[grid[2][i]].rawVec3
      mesh.vertices[grid[1][i]]=Point[Local](lower*0.74+base*0.26)
  # The visible chest omits the cap. Its inward-facing fan must not
  # pull the normals at the open edge up towards the chin.
  if head==nil and area==SkinArea.whole:cap(grid[0],true)
  for j,row in grid:
    for i,a in row:
      if j in 4..9 and (i in 8..11 or i in 28..31):continue
      let k=(i+1) mod drapeCols
      let b=row[k]
      if j+1==waistRow:
        template rim(offset:int):int32=int32(riseMap[riseRows*riseCols+(riseCols-2*i-offset) mod riseCols])
        tri(a,b,rim(2))
        tri(a,rim(2),rim(1))
        tri(a,rim(1),rim(0))
      else:
        tri(a,b,grid[j+1][k])
        tri(a,grid[j+1][k],grid[j+1][i])
  template point(id:untyped):Vec3=mesh.vertices[id].rawVec3
  let chestAxis=unit(point(grid[12][30])-point(grid[12][10]))
  for side,arm in bones.arm:
    let muscle=actor.armAt(t,side)
    let c=10+side*20
    var loop:seq[int32]
    var relax:seq[tuple[id:int32,shoulder:bool]]
    for i in c-2..<c+2:loop.add grid[4][i]
    for row in 4..<10:loop.add grid[row][c+2]
    for i in countdown(c+2,c-1):loop.add grid[10][i]
    for row in countdown(10,5):loop.add grid[row][c-2]
    let start=mesh.vertices.len
    doAssert loop.len==armholeCols
    armStarts[side]=start
    tissues[side]=muscle
    let upper=unit(arm[1]-arm[0])
    let reach=ease(0.42,0.62,length(vec3(upper[0],0,upper[2])))
    let sections=armSections(bones,side,muscle)
    for ring in 1..21:
      var next:seq[int32]
      for q in sections[ring-1]:next.add vertex(q)
      for i,a in loop:
        let k=(i+1) mod loop.len
        tri(a,loop[k],next[k])
        tri(a,next[k],next[i])
      if ring<=3:
        # The shoulder cap needs more smoothing than the underarm fold.
        let edge=if ring==1:7 else:6
        for i,k in loop:relax.add (k,i<=edge or i>=loop.len+4-edge)
      loop=move(next)
    # Fair the armhole over the first two courses. Preserve the measured
    # torso and arm outside the seam while rounding its rectangular rim.
    for j in 3..9:
      for i in c-3..c+3:
        if j==3 or abs(i-c)>2:relax.add (grid[j][i],j<=7)
    var around=newSeq[seq[int32]](mesh.vertices.len)
    for face in mesh.triangles:
      for i,k in face:around[k].add face[(i+1) mod 3]
    for sweep in 0..9:
      var changes:seq[Vec3]
      for (k,_) in relax:
        var sum:Vec3
        for j in around[k]:sum=sum+mesh.vertices[j].rawVec3
        changes.add sum*(0.46/around[k].len.float32)+mesh.vertices[k].rawVec3*0.54
      for j,node in relax:
        if sweep<=6 or node.shoulder:mesh.vertices[node.id]=Point[Local](changes[j])
    # Support the deltoid over the head of the humerus. The outer arc
    # runs from the acromion towards the insertion along the arm.
    let outward=bones.armOutward[side]
    let up=unit(bones.spine[^1]-bones.spine[0])
    # Fade the upright cap construction as the humeral frame rolls up.
    # Otherwise its two basis vectors reinforce each other on a lift.
    let overlap=ease(0.31,0.86,dot(outward,up))
    let span=muscle.skinRadius(0.30,0,1)*(1-0.89*overlap)
    for (k,_) in relax:
      let d=point(k)-arm[0]
      let x=dot(d,outward)
      let h=dot(d,up)
      let canopy=ease(-0.115,-0.023,x)*ease(-0.095,0.009,h)
      let crown=ridge((h-0.018)/0.084)*ease(-0.12,-0.028,x)
      mesh.vertices[k]=Point[Local](point(k)+outward*(span*0.69*crown)+
        up*(span*1.12*canopy))
    # Continue down the lateral fibres without moving the medial arm.
    for i in 0..<4*loop.len:
      let id=start+i
      let d=point(id)-arm[0]
      let outer=ease(-0.020,0.023,dot(d,outward))
      let weight=ease(4,0,(i div loop.len).float32)
      mesh.vertices[id]=Point[Local](point(id)+outward*(span*0.35*outer*weight))
    # Carry the change of slope across the attachment, including the
    # corners shared by the pectoral and scapular surfaces.
    var patchIds:seq[int32]
    for (k,_) in relax:patchIds.add k
    for j in 2..8:
      for i in c-5..c+5:
        if j==2 or abs(i-c)>3:patchIds.add grid[j][i]
    for i in 2*loop.len..<5*loop.len:patchIds.add int32(start+i)
    for sweep in 0..<5:
      var delta=newSeq[Vec3](patchIds.len)
      for j,k in patchIds:
        let p=point(k)
        let w=ease(-0.080,-0.017,dot(p-arm[0],up))
        for nb in around[k]:delta[j]=delta[j]+(point(nb)-p)
        delta[j]=delta[j]*(0.50*w/around[k].len.float32)
      for j,k in patchIds:mesh.vertices[k]=Point[Local](point(k)+delta[j])
    # The inner upper arm and lateral ribs meet along the axillary fold.
    # Split available room between both surfaces while leaving bones fixed.
    let lateral=chestAxis*(2*side.float32-1)
    let rib=point(grid[12][c])
    let contact=arm[0]+(arm[1]-arm[0])*0.42
    let radius=muscle.skinRadius(0.42,0,-1)
    let gap=dot(contact-rib,lateral)-radius
    let plane=rib+lateral*min(0'f32,0.38*gap)
    let blend=ease(0.035,0,gap)*ease(0.18,0.62,-upper[1])
    let front=unit(cross(lateral,vec3(0,1,0)))
    proc bound(id:int32,sign,weight:float32) =
      let v=point(id)
      let depth=dot(v-plane,lateral)*sign-0.0015
      if depth>=0.008:return
      # Smooth the contact boundary over 8 mm. Release tissue when the
      # arm swings in front of or behind the ribs.
      let move=if depth < -0.008: -depth else:(0.008-depth)^2/0.032
      let near=ease(0.16,0.086,abs(dot(v-rib,front)))
      mesh.vertices[id]=Point[Local](v+lateral*(sign*move*blend*weight*near))
    for j in 10..<waistRow:
      for i in c-4..c+4:
        bound(grid[j][i],-1,ease(18,15,j.float32))
    for j in start..<mesh.vertices.len:
      let ring=1+(j-start) div loop.len
      bound(j.int32,1,ease(13,9,ring.float32))
    if reach>0:
      # Allow the anterior and posterior folds to slide as the armpit
      # opens. Relax the shared rim and the two adjacent arm courses.
      var nodes:seq[int32]
      for (k,_) in relax:nodes.add k
      for j in 10..11:
        for i in c-3..c+3:
          if j==11 or abs(i-c)>2:nodes.add grid[j][i]
      var update=newSeq[Vec3](nodes.len)
      for pass in 0..<14:
        for i,k in nodes:
          let p=point(k)
          var delta:Vec3
          for nb in around[k]:delta=delta+point(nb)-p
          let w=ease(0.055,-0.025,dot(p-arm[0],up))
          update[i]=p+delta*(0.56*reach*w/around[k].len.float32)
        for i,k in nodes:mesh.vertices[k]=Point[Local](update[i])
    cap(loop,false)
    var ankle:array[legCols,int32]
    for i,id in ankle.mpairs:id=limbMap[side][i].int32
    cap(ankle,true)
  # Mark the covered courses before subdivision. Keep the entire body
  # until after smoothing so the same deltoid serves every armhole.
  var visible:seq[bool]
  if area!=SkinArea.whole:
    visible=newSeq[bool](mesh.vertices.len)
    for j in 0..14:
      for col,id in grid[j]:
        # The set-in sleeve already covers the cap. Retain the throat
        # and the chest behind its neckline, ending under the yoke.
        let side=min(abs(col-10),abs(col-30))
        if area==SkinArea.neckline and j>=5 and side<4:continue
        if id!=0:visible[id]=true
    if area==SkinArea.shoulders:
      for start in armStarts:
        for i in start..<start+21*armholeCols:visible[i]=true
  mesh.modelChest(grid,armStarts,bones,tissues,visible)
  if head!=nil:mesh.joinNape(head,grid[0],eyeY,top.neckRadius,collar)
  result=mesh.deform(proc(p:Point[Local],u,v:float32):Point[Local]=p)
  if visible.len>0:
    if throat.len>0:
      # Match the slope from the measured neck, not the angled support
      # under the join. The head and chest retain their own UV layouts.
      for i,id in grid[0]:
        let across=throat[(i+1) mod neckCols].rawVec3-throat[(i+neckCols-1) mod neckCols].rawVec3
        let down=throat[3*neckCols+i].rawVec3-throat[i].rawVec3
        let n=cross(across,down)
        if dot(n,n)>1e-14:
          result.normals[id]=Normal[Local](unit(n))
    let full=result
    result=Mesh()
    var indices=newSeq[int32](visible.len)
    for face in full.triangles:
      if not (visible[face[0]] and visible[face[1]] and visible[face[2]]):continue
      var kept:array[3,int32]
      for j,k in face:
        if indices[k]==0:
          result.vertices.add full.vertices[k]
          result.normals.add full.normals[k]
          result.uv.add full.uv[k]
          indices[k]=result.vertices.len.int32
        kept[j]=indices[k]-1
      result.triangles.add kept
