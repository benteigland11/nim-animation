## Screen-space history for named pieces. Motion follows the camera and each
## piece's mount. Guide and colour changes limit reuse on deforming surfaces.
import std/[math, tables]
import ./api, ./studio, ./rows
import ../../cg/modeling_visibility_footprint_nim/src/visibility_footprint_lib

type
  PrevSceneState* = object
    valid*: bool
    camera*: Camera
    basis*: CameraBasis
    scale*, ratio*: float32
    invPoses*: Table[string, Affine[World, Local]]
    toWorlds*: Table[string, Affine[Local, World]]
    names: seq[string] # Index zero is reserved for misses.

  TemporalHistory* = object
    width*, height*: int
    rgba*: seq[Vec4]
    albedo*, normal*: seq[Vec3]
    depthM*: seq[float32]
    labels*: seq[uint32]
    labelToName*: seq[string]
    historyLen*: seq[uint16]
    prevScene*: PrevSceneState

  HistoryOwner* = ref object
  Stabilizer* = ref object
    ## One owner per sequential render. Never share across concurrent takes.
    history: TemporalHistory
    owner: HistoryOwner
    frame: int
    cut: Tick
    limit: int
    gamma: float32

  PieceMatch* = object
    previousLabel*: uint32
    transform*: Affine[World,World]
  Projection = tuple[x, y, depth: float32]

func validate(limit:int, gamma:float32) =
  if limit notin 1..65535 or not (isFinite(gamma) and gamma > 0):
    raise newException(ValueError, "Expected 1..65535 history samples and a positive variance bound")

proc stabilizer*(maxHistory=5, varianceGamma=1.5'f32): Stabilizer =
  ## Construct once outside the frame loop. The first frame is always untouched.
  validate(maxHistory,varianceGamma)
  Stabilizer(limit:maxHistory, gamma:varianceGamma)

proc reset*(stream:Stabilizer) =
  ## Start a different shot with the same settings and release retained images.
  if stream != nil:
    stream.history = default(TemporalHistory)
    stream.owner=nil

when defined(animWithGl):
  proc deviceHistory*(stream:Stabilizer,owner:HistoryOwner,frame:int,cut:Tick):
      tuple[reuse:bool,limit:int,gamma:float32] =
    ## Validate continuity on the host. A seek, reset, CPU pass or renderer
    ## change invalidates device history even when image sizes match.
    if stream==nil:return (false,1,1'f32)
    result=(owner!=nil and stream.owner==owner and frame>0 and stream.frame==frame-1 and
            int64(stream.cut)==int64(cut),stream.limit,stream.gamma)
  proc commitHistory*(stream:Stabilizer,owner:HistoryOwner,frame:int,cut:Tick) =
    if stream==nil:return
    stream.history=default(TemporalHistory)
    stream.owner=owner
    stream.frame=frame
    stream.cut=cut

proc captureSceneState*(scene:Sculpture, width,height:int): PrevSceneState =
  ## Copy only transforms and stable names, never the live meshes or shaders.
  let b = cameraBasis(scene.camera)
  if b.issues.len > 0 or width <= 0 or height <= 0: return
  result.valid = true
  result.camera = scene.camera
  result.basis = b.value
  result.scale = tan(scene.camera.vfovRad * 0.5'f32)
  result.ratio = width.float32 / height.float32
  result.names = @[""]
  for p in scene.pieces:
    let name = string(p.id)
    result.names.add name
    let inv = inverse(p.toWorld)
    if inv.issues.len == 0:
      result.invPoses[name] = inv.value
      result.toWorlds[name] = p.toWorld

proc matchPieces*(cur, prev: PrevSceneState): seq[PieceMatch] =
  var ids: Table[string,uint32]
  for i,name in prev.names: ids[name] = uint32(i)
  result.setLen(cur.names.len)
  for i,name in cur.names:
    if name in cur.invPoses and name in prev.toWorlds:
      result[i] = PieceMatch(previousLabel:ids[name],transform:compose(prev.toWorlds[name],cur.invPoses[name]))

func project(cur, prev: PrevSceneState, mapping: PieceMatch, x,y,w,h:int, z:float32): Projection {.inline.} =
  ## The depth pass stores axial distance. Use the previous camera's axial
  ## depth for the visibility test, even during a dolly or a moving close-up.
  if mapping.previousLabel == 0 or z <= 0: return
  let u = ((2*x+1).float32/w.float32-1)*cur.ratio*cur.scale
  let v = (1-(2*y+1).float32/h.float32)*cur.scale
  let ray = cur.basis.forward.rawVec3 + cur.basis.right.rawVec3*u + cur.basis.correctedUp.rawVec3*v
  let hit = Point[World](cur.camera.eye.rawVec3+ray*z)
  let delta = apply(mapping.transform,hit).rawVec3-prev.camera.eye.rawVec3
  let depth = dot(delta,prev.basis.forward.rawVec3)
  if depth <= prev.camera.nearM or depth >= prev.camera.farM: return
  let s = h.float32/(2*depth*prev.scale)
  ((w-1).float32*0.5'f32 + dot(delta,prev.basis.right.rawVec3)*s,
   (h-1).float32*0.5'f32 - dot(delta,prev.basis.correctedUp.rawVec3)*s, depth)

proc computeMotionVectors*(curScene:Sculpture, curImg:Image,
                           prev:PrevSceneState): seq[array[2,float32]] =
  ## Current minus previous pixel centres. Unmatched pieces return zero.
  let w = curImg.width.int
  let h = curImg.height.int
  if w <= 0 or h <= 0: return
  if curImg.labels.len != w*h or curImg.depthM.len != w*h:
    raise newException(ValueError,"Motion requires matching depth and ID buffers")
  result.setLen(w*h)
  let cur = captureSceneState(curScene,w,h)
  if not prev.valid or not cur.valid: return
  let matches = matchPieces(cur,prev)
  for i,label in curImg.labels:
    if label.int >= matches.len: continue
    let x = i mod w
    let y = i div w
    let p = project(cur,prev,matches[label],x,y,w,h,curImg.depthM[i])
    if p.depth > 0: result[i] = [x.float32-p.x,y.float32-p.y]

func compatible(a,b:Vec3):bool {.inline.} =
  # Guide normals integrate many fibre directions and can be short even on
  # exactly the same lock. Compare directions independently of vector length.
  let ab = dot(a,b)
  let aa = dot(a,a)
  let bb = dot(b,b)
  ab > 0 and min(aa,bb) > 0.01'f32 and ab*ab > 0.36'f32*aa*bb

proc restoreRows(image:var Image, resolved:seq[Vec4], age:seq[uint16], first,past:int) =
  ## Bilinear resampling attenuates contrast. Restore a bounded fraction
  ## of the integrated high frequencies only in the delivered copy. Never
  ## feed this correction back into the next frame or across an ID boundary.
  let w = image.width.int
  let h = image.height.int
  for y in first..<past:
    for x in 0..<w:
      let i = y*w+x
      let original = image.rgba[i]
      let centre = resolved[i]
      image.rgba[i] = centre
      if age[i] <= 1 or x == 0 or y == 0 or x == w-1 or y == h-1: continue
      var sum, low, high: Vec3
      for k in 0..2: low[k] = centre[k]; high[k] = centre[k]
      var count = 0
      for dy in -1..1:
        for dx in -1..1:
          let j = i+dy*w+dx
          if image.labels[j] != image.labels[i]: continue
          inc count
          for k in 0..2:
            let c = resolved[j][k]
            sum[k] += c
            low[k] = min(low[k],c)
            high[k] = max(high[k],c)
      if count < 5: continue
      for k in 0..2:
        let band = centre[k]-sum[k]/count.float32
        # No adjustment on an unchanged pixel, or beyond its local range.
        let bound = min(abs(centre[k]-original[k]),0.12'f32*centre[k]+0.0008'f32)
        image.rgba[i][k] = clamp(centre[k]+clamp(0.75'f32*band,-bound,bound),low[k],high[k])

proc restoreDetail(image:var Image, resolved:seq[Vec4], age:seq[uint16]) =
  # Neighbours are read from `resolved`, never from the picture being written.
  let (im,src,years) = (addr image,unsafeAddr resolved,unsafeAddr age)
  acrossRows(image.height.int, proc(first,past:int) {.gcsafe,raises:[ValueError].} =
    im[].restoreRows(src[],years[],first,past))

proc integrate(hist:var TemporalHistory, cur:PrevSceneState, img:var Image,
               guides:Guides, limit:int, gamma:float32, filtered:static bool) =
  let w = img.width.int
  let h = img.height.int
  let n = w*h
  if w <= 0 or h <= 0 or img.rgba.len != n or img.depthM.len != n or img.labels.len != n or
     guides.normal.len notin [0,n] or guides.albedo.len notin [0,n]:
    raise newException(ValueError,"Temporal input needs matching colour, depth, IDs and optional guides")
  let reuse = limit > 1 and cur.valid and hist.prevScene.valid and hist.width == w and
              hist.height == h and hist.rgba.len == n and hist.historyLen.len == n and
              hist.depthM.len == n and hist.labels.len == n
  var age = newSeq[uint16](n)
  for v in age.mitems: v = 1
  if reuse:
    let matches = matchPieces(cur,hist.prevScene)
    let normals = guides.normal.len == n and hist.normal.len == n
    let albedos = guides.albedo.len == n and hist.albedo.len == n
    var next = img.rgba
    # Each pixel reads the last frame and writes only itself.
    let (pic,past0,now0,was0,made,years,pairs) = (addr img,addr hist,unsafeAddr cur,unsafeAddr guides,addr next,addr age,unsafeAddr matches)
    acrossRows(h, proc(first,past:int) {.gcsafe,raises:[ValueError].} =
      template img:untyped = pic[]
      template hist:untyped = past0[]
      template cur:untyped = now0[]
      template guides:untyped = was0[]
      template next:untyped = made[]
      template age:untyped = years[]
      template matches:untyped = pairs[]
      for i in first*w..<past*w:
        let label = img.labels[i]
        let x = i mod w
        let y = i div w
        var prior: Vec3
        var support, speed: float32
        var count = 1
        if label == 0:
          # A miss has no surface transform. Moving camera plates must stay live.
          when filtered:
            continue
          else:
            if hist.labels[i] != 0: continue
            for k in 0..2: prior[k] = hist.rgba[i][k]
            support = 1
            count = hist.historyLen[i].int
        else:
          if label.int >= matches.len: continue
          let m = matches[label]
          let p = project(cur,hist.prevScene,m,x,y,w,h,img.depthM[i])
          if p.depth <= 0: continue
          let taps = visibleFootprint(w,h,hist.labels,hist.depthM,p.x,p.y,
            m.previousLabel,p.depth,max(0.001'f32,0.012'f32*p.depth))
          if taps.coverage < 0.35'f32: continue
          for t in 0..<taps.count:
            let (j,weight) = taps.taps[t]
            if normals and not compatible(guides.normal[i],hist.normal[j]): continue
            if albedos:
              let change = guides.albedo[i]-hist.albedo[j]
              if dot(change,change) > 0.04'f32: continue
            for k in 0..2: prior[k] += weight*hist.rgba[j][k]
            support += weight
            count = max(count,hist.historyLen[j].int)
          if support < 0.35'f32: continue
          prior = prior*(1/support)
          let dx = p.x-x.float32
          let dy = p.y-y.float32
          speed = sqrt(dx*dx+dy*dy)

        # Restrict history to the current 3x3 neighbourhood, before film or grain.
        var sum, squares: Vec3
        for dy in -1..1:
          let row = clamp(y+dy,0,h-1)*w
          for dx in -1..1:
            let c = img.rgba[row+clamp(x+dx,0,w-1)]
            for k in 0..2:
              sum[k] += c[k]
              squares[k] += c[k]*c[k]
        let current = img.rgba[i]
        let samples = min(limit,count+1)
        var trust = min(1'f32,support)*(1-1/samples.float32)
        when filtered:
          # A blinking lid, glint or swaying tip can move relative to its mount.
          # Reject strong changes rather than dragging them along with the pose.
          var delta, scale: float32
          for k in 0..2:
            delta += abs(prior[k]-current[k])
            scale += prior[k]+current[k]
          let contrast = delta/(scale+0.035'f32)
          trust *= clamp((0.45'f32-contrast)*3.5'f32,0'f32,1'f32)
          trust /= 1+speed*0.055'f32
        else:
          trust *= 1-min(0.5'f32,speed*0.03'f32)
        if trust <= 0: continue
        for k in 0..2:
          let mean = sum[k]/9
          let radius = gamma*sqrt(max(0'f32,squares[k]/9-mean*mean))
          when filtered:
            # A one-pixel strand can itself sit at the variance bound. Allow
            # small changes on both sides of its value to avoid darkening it
            # with a one-sided clamp as the sampling noise alternates.
            let reach = radius/3
            let target = clamp(prior[k],min(current[k]-reach,mean-radius),
                                        max(current[k]+reach,mean+radius))
            next[i][k] = current[k]+trust*(target-current[k])
          else:
            let clamped = clamp(prior[k],max(0'f32,mean-radius),mean+radius)
            next[i][k] = current[k]+trust*(clamped-current[k])
        age[i] = samples.uint16)
    hist.rgba = move(next)
    when filtered: restoreDetail(img,hist.rgba,age)
    else: img.rgba = hist.rgba
  else:
    hist.rgba = img.rgba

  hist.width = w
  hist.height = h
  hist.albedo = guides.albedo
  hist.normal = guides.normal
  hist.depthM = img.depthM
  hist.labels = img.labels
  hist.labelToName = cur.names
  hist.historyLen = move(age)
  hist.prevScene = cur

proc accumulateTemporal*(hist:var TemporalHistory, curScene:Sculpture, curImg:var Image,
                         curGuides:Guides, maxHistory=8, varianceGamma=1.35'f32) =
  ## Low-level pre-denoising path for noisy radiance. The caller owns continuity.
  validate(maxHistory,varianceGamma)
  let cur = captureSceneState(curScene,curImg.width.int,curImg.height.int)
  integrate(hist,cur,curImg,curGuides,maxHistory,varianceGamma,false)

proc stabilize*(stream:Stabilizer, frame:int, state:PrevSceneState, image:var Image,
                guides:Guides, cut=Tick(0)) =
  ## Filter a finished linear capture. A seek, repeated frame or cut resets history.
  if stream == nil: return
  validate(stream.limit,stream.gamma)
  if frame < 0: raise newException(ValueError,"Expected a nonnegative frame")
  if stream.owner!=nil or frame == 0 or stream.frame != frame-1 or int64(stream.cut) != int64(cut):
    stream.reset()
  integrate(stream.history,state,image,guides,stream.limit,stream.gamma,true)
  stream.frame = frame
  stream.cut = cut
