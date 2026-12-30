## Included by gpu_trace. Slot 12 holds the sorted primitive indices followed
## by bottom-up node lists. Shared film rebinds slots 5..7 to its own
## storage, leaving the local vertex and attribute buffers intact.
type
  PoseStream = object
    row0,row1,row2: Vec4
    offsets: array[4,uint32] # points, normals, attributes, material samples
    options: Vec4 # curve scale, UV wrap, UV wrap, skin steps or negative back-face stride
    updates:array[4,uint32] # x: retain, reselect two-sided samples, or rebuild
  Foreseen = object
    source:pointer
    first,bytes:int
    same:bool
  GeometryStream = object
    values:seq[float32]
    ranges:seq[array[2,uint32]] # half-open float offsets, coalesced in staging order
    cursor,previousLen,changes:int
    foreseen:seq[Foreseen] # comparisons already made on all cores, in staging order
    next:int
  StreamFrame = object
    plan:ptr RefitPlan
    updated,facing:int
    moved:bool
    programs:seq[SurfaceProgram]
    poses:seq[PoseStream]
    data,attributes:GeometryStream
    samples:seq[PrimaryMaterial]
    topology:seq[uint32]
    atlas:seq[PrimaryMaterial]
    atlasCount,callbackVertices,residentStrands,keptSkin:int
    fixed:ptr seq[FixedSurface]
    fixedCount,budget:int
    limit:int64
    cold,grown:bool
    same:seq[bool]
    primCursor:int
    sky:ptr Studio
# Skin is a material attached to bind coordinates. Give it a persistent
# triangular lattice, independent of the starting pose or shutter sample.
# All lanes except the bump are scalar responses. Transform the local bump
# by the current inverse transpose at the actual ray hit.
type SkinJob = object
  piece:ptr Piece
  samples:ptr UncheckedArray[PrimaryMaterial]
  steps,first,past:int
  span:float32

# Each lattice starts with one immutable record of bind coordinates.
# Only the grid following the header participates in interpolation.
func latticeSize(steps:int):int=1+(steps+1)*(steps+2) div 2

func skinSteps(p:Piece):int =
  let n=p.mesh.triangles.len
  if p.anatomy==nil or p.finish.dermis==nil or n==0 or
      p.mesh.varying.len!=p.mesh.vertices.len:return 0
  # Subdivision already provides four times as many triangles per level.
  if n<12000:10 elif n<60000:5 elif n<200000:2 else:1

proc shadeSkin(job:ptr SkinJob) {.thread.} =
  template p:untyped=job.piece[]
  template mesh:untyped=p.mesh
  let m=p.finish
  let steps=job.steps
  let phase=p.anatomy[].grainOrigin
  for i in job.first..<job.past:
    let f=mesh.triangles[i]
    var offset=i*latticeSize(steps)
    template anchor(j:static int):Vec4 =
      block:
        let a=mesh.varying[f[j]]+phase
        [a[0],a[1],a[2],0'f32]
    job.samples[offset]=PrimaryMaterial(dyeRough:anchor(0),normalPiece:anchor(1),
      emissionMetal:anchor(2))
    inc offset
    for y in 0..steps:
      for x in 0..steps-y:
        let u=x.float32/steps.float32
        let v=y.float32/steps.float32
        let w=1-u-v
        let q=mesh.varying[f[0]]*w+mesh.varying[f[1]]*u+mesh.varying[f[2]]*v
        let n=vec3(0,0,1)
        var pt=ShadingPoint(neckDye:m.neckDye,local:Point[Local](q),position:Point[World](q),
          varying:q,anatomy:addr p.anatomy[],normal:Normal[World](n),
          view:Direction[World](n),worldToLocal:identity[World,Local](),
          params:m.params,
          facing:1,pixelSpan:job.span,deferGrain:true)
        template coord(k:int):float32=mesh.uv[f[0]][k]*w+mesh.uv[f[1]][k]*u+mesh.uv[f[2]][k]*v
        pt.u=coord(0)
        pt.v=coord(1)
        var surf=m.baseResponse(n,1,pt.u,pt.v,Tick(0))
        if m.shader!=nil:m.shader(pt,surf)
        m.dermis(pt,surf)
        var row=surf.packMaterial(0)
        let d=surf.normal.rawVec3-n
        row.normalPiece=[d[0],d[1],d[2],surf.skinGrain]
        job.samples[offset]=row
        inc offset

func unchanged[T](a,b:seq[T]):bool =
  a.len==b.len and (a.len==0 or equalMem(unsafeAddr a[0],unsafeAddr b[0],a.len*sizeof(T)))

proc bakeSkin(frame:var StreamFrame,p:Piece,steps:int,span:float32) =
  let start=frame.atlas.len
  let count=p.mesh.triangles.len
  let size=start+latticeSize(steps)*count
  if size>16777216 or int64(size)*sizeof(PrimaryMaterial)>frame.limit:
    raise newException(ValueError,"Skin atlas exceeds GPU storage limit")
  frame.atlas.setLen(size)
  # One changed hand makes the whole scene cold. The skin is baked in rest space, so
  # it is still the same skin unless something it was made from has changed.
  let bytes=(size-start)*sizeof(PrimaryMaterial)
  for b in frame.plan.bakes.mitems:
    if b.steps==steps and b.span==span and b.samples.len==size-start and
        b.finish==p.finish and b.fit[]==p.anatomy[] and unchanged(b.tris,p.mesh.triangles) and
        unchanged(b.rest,p.mesh.varying) and unchanged(b.uv,p.mesh.uv):
      copyMem(addr frame.atlas[start],addr b.samples[0],bytes)
      b.used=true
      frame.keptSkin+=size-start
      return
  let workers=min(count,12)
  var jobs=newSeq[SkinJob](workers)
  var pool=newSeq[Thread[ptr SkinJob]](workers)
  for i in 0..<workers:
    jobs[i]=SkinJob(piece:unsafeAddr p,steps:steps,span:span,
      samples:cast[ptr UncheckedArray[PrimaryMaterial]](addr frame.atlas[start]),
      first:i*count div workers,past:(i+1)*count div workers)
    createThread(pool[i],shadeSkin,addr jobs[i])
  joinThreads(pool)
  # Own snapshots: a caller may change the same mesh or anatomy in place.
  var bake=SkinBake(steps:steps,span:span,finish:p.finish,tris:p.mesh.triangles,
    rest:p.mesh.varying,uv:p.mesh.uv,samples:frame.atlas[start..<size],used:true)
  new bake.fit
  bake.fit[]=p.anatomy[]
  frame.plan.bakes.add bake

func activePiece(p:Piece):bool =
  not (p.finish.transmission>=1 and p.finish.shader==nil)

type Twin = object
  a,b:pointer
  bytes,owner:int

proc add[T](list:var seq[Twin],owner:int,a,b:seq[T]) =
  if a.len>0:list.add Twin(a:unsafeAddr a[0],b:unsafeAddr b[0],bytes:a.len*sizeof(T),owner:owner)

proc sameTwins(list:seq[Twin],owners:int):seq[bool] =
  ## Which owners have all their pairs of blocks equal, compared on every core.
  const grain=131072
  result=newSeq[bool](owners)
  for x in result.mitems:x=true
  var parts:seq[Twin]
  for t in list:
    for at in countup(0,t.bytes-1,grain):
      parts.add Twin(a:cast[pointer](cast[uint](t.a)+at.uint),b:cast[pointer](cast[uint](t.b)+at.uint),
        bytes:min(grain,t.bytes-at),owner:t.owner)
  if parts.len==0:return
  var match=newSeq[bool](parts.len)
  # Plain pointers: a worker must not count references on what this thread owns.
  let todo=cast[ptr UncheckedArray[Twin]](addr parts[0])
  let done=cast[ptr UncheckedArray[bool]](addr match[0])
  acrossRows(parts.len,proc(first,past:int) =
    for k in first..<past:done[k]=equalMem(todo[k].a,todo[k].b,todo[k].bytes),least=8)
  for k,t in parts:
    if not match[k]:result[t.owner]=false

proc expect[T](list:var seq[Twin],data:var seq[Foreseen],old:seq[float32],values:seq[T],owners:int) =
  # The next block of the vertex stream, against what lies there now.
  if values.len==0:return
  let first=if data.len==0:0 else:data[^1].first+data[^1].bytes div 4
  let bytes=values.len*sizeof(T)
  if first+bytes div 4<=old.len:
    list.add Twin(a:unsafeAddr old[first],b:unsafeAddr values[0],bytes:bytes,owner:owners+data.len)
  data.add Foreseen(source:unsafeAddr values[0],first:first,bytes:bytes)

proc foresee(plan:RefitPlan,scene:Sculpture,height:int,same:var seq[bool],
             data:var seq[Foreseen]):bool =
  ## Compare a whole scene with the last one before anything is staged. `same` says which
  ## pieces keep their topology, `data` which vertices are already on the card. True when
  ## every piece is the one it was, so that only positions can have changed.
  let count=scene.pieces.len
  same=newSeq[bool](count)
  if plan.height!=height or plan.batches.len==0:return false
  var list:seq[Twin]
  template expect(values:untyped)=list.expect(data,plan.positions,values,count)
  for i,p in scene.pieces:
    let active=activePiece(p)
    template mesh:untyped=p.mesh
    if i<plan.parts.len:
      template part:untyped=plan.parts[i]
      same[i]=part.active==active and (not active or (part.steps==skinSteps(p) and
        part.points==mesh.vertices.len and part.fibres==mesh.curveVertices.len and
        part.tris.len==mesh.triangles.len and part.segments.len==mesh.curveSegments.len and
        (part.steps==0 or (p.finish==part.finish and part.rest.len==mesh.varying.len and
          part.uv.len==mesh.uv.len and part.fit[]==p.anatomy[]))))
      if same[i] and active:
        list.add(i,part.tris,mesh.triangles)
        list.add(i,part.segments,mesh.curveSegments)
        if part.steps!=0:
          list.add(i,part.rest,mesh.varying)
          list.add(i,part.uv,mesh.uv)
    if not active:continue
    if mesh.curveSegments.len>0:
      when defined(sculptGpuDeform):
        if p.strands!=nil:
          expect(p.strands.rows)
          continue
      expect(mesh.curveVertices)
    else:
      expect(mesh.vertices)
      expect(mesh.normals)
  let equal=sameTwins(list,count+data.len)
  result=plan.parts.len==count
  for i in 0..<count:
    same[i]=same[i] and equal[i]
    result=result and same[i]
  for k in 0..data.high:
    # A block past the end of the old stream has nothing to equal.
    data[k].same=equal[count+k] and data[k].first+data[k].bytes div 4<=plan.positions.len

proc remember(part:var RefitPart,p:Piece) =
  # Keep independent snapshots. A caller may mutate the same Mesh in place.
  let m=p.mesh
  part.active=true
  part.points=m.vertices.len
  part.fibres=m.curveVertices.len
  part.tris=m.triangles
  part.segments=m.curveSegments
  part.steps=skinSteps(p)
  if part.steps>0:
    new part.fit
    part.fit[]=p.anatomy[]
    part.finish=p.finish
    part.rest=m.varying
    part.uv=m.uv

proc layout(plan:var RefitPlan,scene:Sculpture,same:seq[bool],count:int,all:bool,
            spans:var seq[array[2,uint32]]):seq[uint32] =
  ## The primitives in scene order, for hardware rays, which bring their own tree. Only the
  ## rows inside `spans` are written: the rest are on the card already, and their memory is
  ## never touched here.
  result=newSeqUninit[uint32](5*count)
  var source=0
  for i,p in scene.pieces:
    template part:untyped=plan.parts[i]
    if not activePiece(p):
      part.active=false
      continue
    let m=p.mesh
    let first=source
    source+=m.triangles.len+m.curveSegments.len
    if same[i] and not all and part.first==first:continue
    if not same[i]:part.remember(p)
    part.first=first
    if source==first:continue
    var k=5*first
    for seg in m.curveSegments:
      result[k]=uint32(i) or 0x80000000'u32
      result[k+1]=seg.uint32
      result[k+2]=0
      result[k+3]=0
      result[k+4]=0
      k+=5
    for j,tri in m.triangles:
      result[k]=i.uint32
      for n in 0..2:result[k+1+n]=tri[n].uint32
      result[k+4]=j.uint32
      k+=5
    if spans.len>0 and spans[^1][1]==uint32(5*first):spans[^1][1]=uint32(k)
    else:spans.add [uint32(5*first),uint32(k)]
  doAssert source==count
  plan.batches= @[count.uint32]

proc schedule(plan:var RefitPlan,indices:openArray[int32],nodes:openArray[GpuBvhNode],scene:Sculpture):seq[uint32] =
  var order=newSeq[int](indices.len)
  for i,source in indices:order[source]=i
  result.setLen(5*order.len)
  var source=0
  for i,p in scene.pieces:
    if not activePiece(p):continue
    let m=p.mesh
    plan.parts[i].remember(p)
    for seg in m.curveSegments:
      let k=5*order[source]
      result[k]=uint32(i) or 0x80000000'u32
      result[k+1]=seg.uint32
      inc source
    for j,tri in m.triangles:
      let k=5*order[source]
      result[k]=i.uint32
      result[k+4]=j.uint32
      for j in 0..2:result[k+1+j]=tri[j].uint32
      inc source
  doAssert source==order.len
  plan.batches = @[source.uint32]
  var heights=newSeq[int](nodes.len)
  var levels:seq[seq[uint32]]
  for i in countdown(nodes.high,0):
    let child=nodes[i].leftOrFirst
    let h=if child<0:0 else:1+max(heights[child],heights[child+1])
    heights[i]=h
    if h>=levels.len:levels.setLen(h+1)
    levels[h].add i.uint32
  for level in levels:
    plan.batches.add level.len.uint32
    result.add level

proc beginStream(stream:var GeometryStream,previous:var seq[float32]) =
  stream.previousLen=previous.len
  stream.values=move(previous)

proc changed(stream:var GeometryStream,first,past:int) =
  inc stream.changes
  if stream.ranges.len>0 and stream.ranges[^1][1]==uint32(first):
    stream.ranges[^1][1]=uint32(past)
  else:stream.ranges.add [uint32(first),uint32(past)]

proc stage[T](stream:var GeometryStream,values:openArray[T]):uint32 =
  # Never trust a Mesh address or a tick. Detect edits even when a caller
  # animates a single allocation in place, and reuse equal regenerated meshes.
  static:doAssert T is float32 or sizeof(T) in [12,16]
  let first=stream.cursor
  let past=first+values.len*(sizeof(T) div 4)
  result=uint32(first)
  stream.cursor=past
  if past==first:return
  let bytes=values.len*sizeof(T)
  if stream.next<stream.foreseen.len and stream.foreseen[stream.next].first==first and
     stream.foreseen[stream.next].source==unsafeAddr(values[0]) and stream.foreseen[stream.next].bytes==bytes:
    inc stream.next
    if stream.foreseen[stream.next-1].same:return
  elif past<=stream.previousLen and equalMem(addr stream.values[first],unsafeAddr values[0],bytes):return
  if past>stream.values.len:stream.values.setLen(past)
  copyMem(addr stream.values[first],unsafeAddr values[0],bytes)
  stream.changed(first,past)

proc stageUV(stream:var GeometryStream,uv:openArray[array[2,float32]],blank:bool) =
  ## Packed coordinates, compared and written in place. `blank` keeps the room but no values.
  let first=stream.cursor
  let past=first+uv.len
  stream.cursor=past
  template packed(i:int):float32=(if blank:0'f32 else:packedUV(uv[i]))
  var i=0
  if past<=stream.previousLen:
    while i<uv.len and cast[uint32](stream.values[first+i])==cast[uint32](packed(i)):inc i
  if i==uv.len:return
  if past>stream.values.len:stream.values.setLen(past)
  while i<uv.len:
    stream.values[first+i]=packed(i)
    inc i
  stream.changed(first,past)

func meshUvInUnit(mesh:Mesh):bool =
  for uv in mesh.uv:
    if not (uv[0]>=0'f32 and uv[0]<=1'f32 and uv[1]>=0'f32 and uv[1]<=1'f32):
      return false
  true

proc packCompactVarying(dst:var seq[PrimaryMaterial],mesh:Mesh,independentOfUV:bool):uint32 =
  ## Pack 7 vertices of `(varying.xyz, packedUV)` into each 112-byte PrimaryMaterial
  ## (16 bytes/vert instead of 112 bytes/vert = 7x less memory & bandwidth).
  let baseRec=dst.len
  let n=mesh.vertices.len
  let rows=(n+6) div 7
  dst.setLen(baseRec+rows)
  for i in 0..<n:
    let q=mesh.varying[i]
    let uvBits=if independentOfUV:0'f32 else:packedUV(mesh.uv[i])
    let v:Vec4=[q[0],q[1],q[2],uvBits]
    let r=baseRec+(i div 7)
    case i mod 7
    of 0:dst[r].dyeRough=v
    of 1:dst[r].normalPiece=v
    of 2:dst[r].emissionMetal=v
    of 3:dst[r].coatSheenSss=v
    of 4:dst[r].deepF0=v
    of 5:dst[r].shallowSun=v
    else:dst[r].shareOpacity=v
  uint32(baseRec*7)

proc reuseVarying(frame:var StreamFrame,p:Piece,mat:var GpuMaterial,pose:var PoseStream):bool =
  ## Store static `readsVarying` dualSurface vertices compactly in persistent `frame.atlas`
  ## (7 vertices per PrimaryMaterial, uploaded once on frame 0 and 0 bytes on warm frames).
  if frame.fixed==nil:return false
  template entry:untyped=frame.fixed[][frame.poses.len]
  let mesh=p.mesh
  let n=mesh.vertices.len
  let m=p.finish
  let rows=(n+6) div 7
  let offset=frame.atlasCount
  if frame.cold:
    if n==0 or rows>frame.budget or int64(offset+rows)*7>=int64(high(uint32)):return false
    entry=FixedSurface(
      uv:(if m.program.independentOfUV: @[] else:mesh.uv),
      varying:mesh.varying,
      atlasRows:rows)
    frame.budget-=rows
    pose.offsets[3]=packCompactVarying(frame.atlas,mesh,m.program.independentOfUV)
    frame.atlasCount+=rows
  else:
    if entry.atlasRows!=rows or entry.positions.len!=0 or
       not unchanged(entry.varying,mesh.varying) or
       (not m.program.independentOfUV and not unchanged(entry.uv,mesh.uv)):return false
    pose.offsets[3]=uint32(offset*7)
    frame.fixedCount+=n
  mat.grazing[3]=5'f32
  true

proc reuseSurface(frame:var StreamFrame,scene:Sculpture,p:Piece,inv:Affine[World,Local],
                  height:int,mat:var GpuMaterial,pose:var PoseStream):bool =
  # A changing piece uses live samples. Its atlas reservation stays in place
  # so that following pieces (including skin) retain their original offsets.
  if frame.fixed==nil:return false
  template entry:untyped=frame.fixed[][frame.poses.len]
  let mesh=p.mesh
  let n=mesh.vertices.len
  let m=p.finish
  let offset=frame.atlasCount
  if frame.cold:
    if n==0 or n*2>frame.budget or mesh.curveSegments.len!=0 or
       m.shader==nil or m.shader!=m.stationaryShader or m.sheen!=0 or
       m.glow!=default(Vec3) or m.dermis!=nil or m.pigment!=nil:return false
    entry=FixedSurface(positions:mesh.vertices,normals:mesh.normals,uv:mesh.uv,
                       varying:mesh.varying,mount:p.toWorld,finish:m,atlasRows:2*n)
    frame.budget-=2*n
    for side in [1,-1]:
      discard bakeVertices(scene,p,inv,height,mat,addr frame.atlas,side=side)
    frame.atlasCount+=2*n
    frame.callbackVertices+=2*n
  else:
    if entry.positions.len==0 or entry.finish!=m or entry.mount.cols!=p.toWorld.cols or
       not unchanged(entry.positions,mesh.vertices) or not unchanged(entry.normals,mesh.normals) or
       not unchanged(entry.uv,mesh.uv) or not unchanged(entry.varying,mesh.varying):return false
    frame.fixedCount+=n
  mat.grazing[3]=3
  mat.refractIorAbbe[3]= -1
  pose.options[3]= -n.float32
  pose.offsets[3]=offset.uint32
  true

proc streamPiece(frame:var StreamFrame,scene:Sculpture,piece:Piece,
                 inv:Affine[World,Local],height:int,mat:var GpuMaterial) =
  let mesh=piece.mesh
  let m=piece.finish
  let c=piece.toWorld.cols
  template row(i:int):Vec4=[c[0][i],c[1][i],c[2][i],c[3][i]]
  var pose=PoseStream(row0:row(0),row1:row(1),row2:row(2),
    options:[0'f32,mesh.wrapU.float32,mesh.wrapV.float32,0'f32])
  let before=frame.data.changes
  let attrBefore=frame.attributes.changes
  pose.offsets[2]=frame.attributes.cursor.uint32
  pose.offsets[3]=frame.samples.len.uint32
  if mesh.curveSegments.len>0:
    if mesh.triangles.len!=0:raise newException(ValueError,"Separate curves and triangles for GPU streaming")
    for j in 0..2:
      pose.options[0]+=length(vec3(c[j][0],c[j][1],c[j][2]))/3
    when defined(sculptGpuDeform):
      if piece.strands!=nil:
        let parent=frame.poses.high
        let binding=piece.strands
        if parent<0 or piece.support==nil or scene.pieces[parent].mesh!=piece.support or
            not activePiece(scene.pieces[parent]) or mesh!=binding.neutral or
            piece.support.normals.len!=piece.support.vertices.len or
            binding.rows.len*3!=mesh.curveVertices.len*4 or binding.rows.len mod 4!=0 or
            mesh.curveSegments.len*2!=binding.rows.len:
          raise newException(ValueError,"Resident strands need their posed support immediately before them")
        pose.updates[2]=uint32(parent+1)
        pose.offsets[0]=frame.data.stage(binding.rows)
        if frame.data.changes!=before:
          # Packed support indices are shader addresses. Validate each new
          # binding before it can reach the device, including segment order.
          for i in 0..<binding.rows.len div 4:
            if mesh.curveSegments[2*i]!=3*i or mesh.curveSegments[2*i+1]!=3*i+1:
              raise newException(ValueError,"Expected contiguous three-point strands")
            for k in 0..2:
              let v=binding.rows[4*i][k]
              if not (v>=0 and v<piece.support.vertices.len.float32 and v==float32(int(v))):
                raise newException(ValueError,"Invalid strand support vertex")
        frame.residentStrands+=binding.rows.len div 4
    if pose.updates[2]==0:pose.offsets[0]=frame.data.stage(mesh.curveVertices)
    if before!=frame.data.changes and pose.updates[2]==0:
      for v in mesh.curveVertices:
        if not (v[3]>0 and isFinite(v[3]) and isFinite(vec3(v[0],v[1],v[2]))):
          raise newException(ValueError,"Invalid GPU curve vertex on " & string(piece.id))
  else:
    pose.offsets[0]=frame.data.stage(mesh.vertices)
    pose.offsets[1]=frame.data.stage(mesh.normals)
  let steps=skinSteps(piece)
  let slot=frame.programs.hitSlot(m)
  # Reserve a previous bake even when the material has since been replaced.
  let fixedRows=if frame.fixed==nil or frame.cold:0 else:frame.fixed[][frame.poses.len].atlasRows
  if mat.refractIorAbbe[3]>0:discard # Explicit procedural GLSL binding.
  elif slot>0:
    mat.grazing[3]= -slot.float32
    mat.refractIorAbbe[3]= -1
    if mesh.curveSegments.len>0:
      if mesh.varying.len!=mesh.curveVertices.len:
        raise newException(ValueError,"Hit program requires strand attributes")
      discard frame.attributes.stage(mesh.varying)
    else:
      when defined(animWithGl):
        if piece.meter.forward.rawVec3!=default(Vec3):
          let l=unshadowedReading(scene,frame.sky[],piece.meter)
          mat.probe=[l.moment[0],l.moment[1],l.moment[2],pupilResponse(l)]
      for i in 0..<mesh.vertices.len:
        let q=if mesh.varying.len>0:mesh.varying[i] else:default(Vec3)
        frame.samples.add PrimaryMaterial(dyeRough:[q[0],q[1],q[2],mesh.uv[i][0]])
  elif steps>0:
    pose.options[3]=steps.float32
    pose.offsets[3]=frame.atlasCount.uint32
    mat.grazing[3]=2
    mat.refractIorAbbe[3]= -1
    if frame.cold:frame.bakeSkin(piece,steps,0.21'f32/height.float32)
    frame.atlasCount+=latticeSize(steps)*mesh.triangles.len
  elif m.program.glsl!=nil:
    if m.program.readsVarying and mesh.varying.len == mesh.vertices.len:
      let canPack = m.program.independentOfUV or meshUvInUnit(mesh)
      if canPack and frame.reuseVarying(piece, mat, pose):
        discard
      elif canPack and int64(frame.samples.len)*7+mesh.vertices.len<int64(high(uint32)):
        mat.grazing[3] = 4'f32
        pose.offsets[3] = packCompactVarying(frame.samples, mesh, m.program.independentOfUV)
      else:
        mat.grazing[3] = 6'f32
        for i in 0..<mesh.vertices.len:
          let q = mesh.varying[i]
          let uvv = mesh.uv[i]
          frame.samples.add PrimaryMaterial(
            dyeRough: [q[0], q[1], q[2], 0'f32],
            normalPiece: [uvv[0], uvv[1], 0'f32, 0'f32],
          )
    else:
      frame.attributes.stageUV(mesh.uv,m.program.independentOfUV)
  elif frame.reuseSurface(scene,piece,inv,height,mat,pose):discard
  elif m.shader!=nil or m.dermis!=nil or m.pigment!=nil:
    frame.callbackVertices+=mesh.vertices.len+mesh.curveVertices.len
    if mesh.curveSegments.len>0:
      var packed=newSeqOfCap[float32](2*mesh.curveVertices.len)
      for v in bakeVertices(scene,piece,inv,height,mat):
        packed.add v.color
        packed.add float32(v.roughness)/255
      discard frame.attributes.stage(packed)
    else:
      var reading:LightReading
      if piece.meter.forward.rawVec3!=default(Vec3):
        reading=unshadowedReading(scene,frame.sky[],piece.meter)
      discard bakeVertices(scene,piece,inv,height,mat,addr frame.samples,reading)
      mat.grazing[3]=1
  frame.atlasCount+=fixedRows
  # The world primitive includes sample addresses and packed attributes.
  # Live material values are independent and still evaluated every exposure.
  let pieceIdx=frame.poses.len
  template prior:untyped=frame.plan.parts[pieceIdx]
  let mode=if mesh.curveSegments.len>0:
             (if mat.grazing[3]<0:1'u32 elif mat.refractIorAbbe[3] == -1:2'u32 else:0'u32)
           elif mat.refractIorAbbe[3] <= -2:
             (if mat.grazing[3] > 5.5: 6'u32 elif mat.grazing[3] > 4.5: 5'u32 elif mat.grazing[3] > 3.5: 4'u32 else: 3'u32)
           else:0'u32
  let mapping=[pose.offsets[3],mode,pose.offsets[2],frame.attributes.cursor.uint32-pose.offsets[2]]
  let count=mesh.triangles.len+mesh.curveSegments.len
  # When pieces are added/removed at the tail (e.g. sparks/scrap), earlier unchanged
  # non-atlas pieces at the exact same primitive offset stay warm on the card.
  let keptSlot=frame.grown and pieceIdx<frame.same.len and frame.same[pieceIdx] and
    prior.first==frame.primCursor and steps==0 and mat.grazing[3]!=3'f32 and mat.grazing[3]!=5'f32
  frame.primCursor+=count
  let partCold=frame.cold and not keptSlot
  # A stationary binding must still rebuild its bounds when the support moves.
  let attached=pose.updates[2]!=0
  let moved=partCold or frame.data.changes!=before or prior.transform.cols!=c or
    prior.attached!=attached or (attached and frame.poses[^1].updates[1]!=0)
  prior.attached=attached
  pose.updates[1]=uint32(moved)
  if moved or frame.attributes.changes!=attrBefore or mapping!=prior.mapping or pose.options!=prior.options:
    pose.updates[0]=2
    frame.updated+=count
    frame.moved=frame.moved or moved
  elif pose.options[3]<0 and frame.plan.eye!=scene.camera.eye.rawVec3:
    pose.updates[0]=1
    frame.facing+=count
  prior.transform=piece.toWorld
  prior.mapping=mapping
  prior.options=pose.options
  frame.poses.add pose

from ./strand_pose import shapeStrand
from ./hit_program import hitBody

const strandDefine = when defined(sculptGpuDeform):"#define ATTACHED_STRANDS" else:""
const refitSource = """#version 430 core
""" & strandDefine & """

layout(local_size_x=128) in;
layout(location=0) uniform uvec4 batch;
struct Node { vec3 lo; int first; vec3 hi; int count; };
struct GpuTri {
""" & transportFields(GpuTri()) & """
};
struct GpuMaterial {
""" & transportFields(GpuMaterial()) & """
};
struct Pose {
""" & transportFields(PoseStream()) & """
};
// Refit and trace read the same storage. Derive eyeScale's offset from
// the host layout even when the sampling counters precede the camera.
layout(std430,binding=0) readonly buffer Camera {
""" & transportFields(GpuParams()) & """
};
layout(std430,binding=1) buffer Tree { Node nodes[]; };
layout(std430,binding=2) buffer Geometry { GpuTri tris[]; };
layout(std430,binding=3) readonly buffer Materials { GpuMaterial mats[]; };
layout(std430,binding=5) readonly buffer Poses { Pose poses[]; };
layout(std430,binding=6) readonly buffer Data { float data[]; };
layout(std430,binding=7) readonly buffer Attributes { float attr[]; };
layout(std430,binding=12) readonly buffer Work { uint work[]; };
vec3 read3(uint i) { return vec3(data[i],data[i+1],data[i+2]); }
vec3 worldPoint(Pose p,vec3 local) {
  vec4 v=vec4(local,1);
  return vec3(dot(p.row0,v),dot(p.row1,v),dot(p.row2,v));
}
vec3 world(Pose p,uint i) { return worldPoint(p,read3(i)); }
#ifdef ATTACHED_STRANDS
// The same three-point curve as stubbleMesh. The two segments can execute
// independently, reading the support directly from this frame's pose stream.
void attachedSegment(Pose p,uint a,out vec4 start,out vec4 end) {
  Pose head=poses[p.updates.z-1u];
  uint j=p.offsets.x+(a/3u)*16u;
  vec3 pos=vec3(0), normal=vec3(0);
  for(uint k=0u;k<3u;++k) {
    uint v=3u*uint(data[j+k]);
    float w=data[j+4u+k];
    pos+=read3(head.offsets.x+v)*w;
    normal+=read3(head.offsets.y+v)*w;
  }
  vec3 h_point=pos, h_normal=normal, h_flow=read3(j+8u);
  float h_lean=data[j+3u], h_size=data[j+7u], h_curl=data[j+11u], h_calibre=data[j+15u];
  vec3 h_base,h_mid,h_tip;
""" & hitBody(shapeStrand) & """
  uint s=a%3u;
  start=vec4(worldPoint(p,s==0u ? h_base : h_mid),data[j+12u+s]);
  end=vec4(worldPoint(p,s==0u ? h_mid : h_tip),data[j+13u+s]);
}
#endif
vec3 normalAt(GpuMaterial m,uint i) {
  vec3 n=mat3(m.invCol0.xyz,m.invCol1.xyz,m.invCol2.xyz)*read3(i);
  return dot(n,n)<1e-12 ? vec3(0,1,0) : normalize(n);
}
void updateTri(uint dst,uint k) {
  uint key=work[k], id=key & 0x7fffffffu;
  Pose p=poses[id];
  if (p.updates.x==0u) return;
  GpuMaterial m=mats[id];
  uint a=work[k+1], b=work[k+2], c=work[k+3];
  uint base=p.offsets.x, normals=p.offsets.y, at=p.offsets.z;
  GpuTri t;
  if (p.updates.x==1u) {
    // Camera moved past a two-sided stationary surface. Reuse the world
    // positions and normals, but choose the correct side at each vertex.
    t=tris[dst];
    vec3 eye=eyeScale.xyz-t.v0Piece.xyz;
    vec3 indices=vec3(uvec3(a,b,c)+p.offsets.w);
    tris[dst].n0U1.w=indices.x-(dot(t.n0U1.xyz,eye)<0.0 ? p.options.w : 0.0);
    tris[dst].n1V1.w=indices.y-(dot(t.n1V1.xyz,eye-t.e1U0.xyz)<0.0 ? p.options.w : 0.0);
    tris[dst].n2U2.w=indices.z-(dot(t.n2U2.xyz,eye-t.e2V0.xyz)<0.0 ? p.options.w : 0.0);
    return;
  }
  if ((key & 0x80000000u)!=0u) {
    uint i=base+a*4;
    vec4 root,tip;
#ifdef ATTACHED_STRANDS
    if (p.updates.z!=0u) attachedSegment(p,a,root,tip);
    else
#endif
    {
      root=vec4(world(p,i),data[i+3]);
      tip=vec4(world(p,i+4),data[i+7]);
    }
    t.v0Piece=vec4(root.xyz,uintBitsToFloat(key));
    t.e1U0=vec4(tip.xyz-root.xyz,root.w*p.options.x);
    t.e2V0=vec4(0,0,0,tip.w*p.options.x);
    t.n0U1=t.n1V1=t.n2U2=vec4(0);
    if (m.grazing.w<0.0) {
      uint j=at+a*3;
      t.n0U1.xyz=vec3(attr[j],attr[j+1],attr[j+2]);
      t.n1V1.xyz=vec3(attr[j+3],attr[j+4],attr[j+5]);
    } else if (m.refractIorAbbe.w==-1.0) {
      uint j=at+a*2;
      t.n0U1=vec4(attr[j+1],0,0,attr[j]);
      t.n1V1=vec4(attr[j+3],0,0,attr[j+2]);
    }
  } else {
    t.v0Piece=vec4(world(p,base+3*a),uintBitsToFloat(key));
    t.e1U0=vec4(world(p,base+3*b)-t.v0Piece.xyz,p.options.y);
    t.e2V0=vec4(world(p,base+3*c)-t.v0Piece.xyz,p.options.z);
    vec3 indices=vec3(uvec3(a,b,c)+p.offsets.w);
    if (p.options.w>0.0) {
      uint n=uint(p.options.w), stride=1u+(n+1u)*(n+2u)/2u;
      indices=vec3(float(p.offsets.w+work[k+4]*stride+1u),float(n),0);
    }
    if (m.refractIorAbbe.w<=-2.0) {
      if (m.grazing.w<3.5) indices=vec3(attr[at+a],attr[at+b],attr[at+c]);
      else if (m.grazing.w<5.5) indices=vec3(uintBitsToFloat(p.offsets.w+a),uintBitsToFloat(p.offsets.w+b),uintBitsToFloat(p.offsets.w+c));
    }
    t.n0U1=vec4(normalAt(m,normals+3*a),indices.x);
    t.n1V1=vec4(normalAt(m,normals+3*b),indices.y);
    t.n2U2=vec4(normalAt(m,normals+3*c),indices.z);
    if (p.options.w<0.0) {
      vec3 eye=eyeScale.xyz-t.v0Piece.xyz;
      if (dot(t.n0U1.xyz,eye)<0.0) t.n0U1.w-=p.options.w;
      if (dot(t.n1V1.xyz,eye-t.e1U0.xyz)<0.0) t.n1V1.w-=p.options.w;
      if (dot(t.n2U2.xyz,eye-t.e2V0.xyz)<0.0) t.n2U2.w-=p.options.w;
    }
  }
  tris[dst]=t;
}
void main() {
  uint j=gl_GlobalInvocationID.x;
  if (j>=batch.y) return;
  if (batch.z==0u) { updateTri(batch.w+j,batch.x+5*j); return; }
  uint id=work[batch.x+j];
  int child=nodes[id].first;
  vec3 lo=vec3(1e30),hi=-lo;
  if (child<0) {
    for (int i=0;i<nodes[id].count;++i) {
      GpuTri t=tris[-child-1+i];
      vec3 a=t.v0Piece.xyz,b=a+t.e1U0.xyz,c=a+t.e2V0.xyz;
      if ((floatBitsToUint(t.v0Piece.w)&0x80000000u)!=0u) {
        lo=min(lo,min(a-t.e1U0.w,b-t.e2V0.w));
        hi=max(hi,max(a+t.e1U0.w,b+t.e2V0.w));
      } else {
        lo=min(lo,min(a,min(b,c)));
        hi=max(hi,max(a,max(b,c)));
      }
    }
  } else {
    lo=min(nodes[child].lo,nodes[child+1].lo);
    hi=max(nodes[child].hi,nodes[child+1].hi);
  }
  nodes[id].lo=lo;
  nodes[id].hi=hi;
}
"""
