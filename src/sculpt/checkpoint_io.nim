## Included by dynamics.nim. The cache store owns atomicity and integrity checks.
## Only scalar data is serialized, never addresses, padding or native Nim objects.
proc appendWord(data: var seq[byte], v: uint32) =
  for shift in [0,8,16,24]: data.add byte((v shr shift) and 255)

proc appendFloat(data: var seq[byte], v: float32) =
  data.appendWord(cast[uint32](v))

proc appendVector(data: var seq[byte], v: Vec3) =
  for x in v: data.appendFloat(x)

proc checkpointKey(sim: Simulation, time: int64): string =
  digest.sha256Hex(sim.identity & "/" & $time)

proc enableCache*(sim: Simulation, directory, motionRevision: string) =
  ## Revision must cover time callbacks and captured parameters. Other values
  ## (including topology, solver settings and seed-dependent rest data) are automatic.
  if directory.len == 0 or motionRevision.len == 0:
    raise newException(ValueError, "Checkpoint directory and motion revision required")
  if sim.work.steps != 0 or sim.work.diskHits != 0:
    raise newException(ValueError, "Configure disk checkpoints before sampling")
  var data: seq[byte]
  data.appendWord(uint32(sim.model.nodes.len))
  for n in sim.model.nodes:
    data.appendVector(n.start.rawVec3)
    data.appendVector(n.velocity.rawVec3)
    data.appendFloat(n.invMass)
    data.appendFloat(n.spring)
    data.appendFloat(n.drag)
    data.appendFloat(n.stretchLimit)
    data.appendWord(uint32(n.motor))
    if n.motor!=0:
      let d=sim.model.motors[n.motor-1].drive
      data.appendFloat(d.lower)
      data.appendFloat(d.upper)
    data.add byte(n.anchor != nil)
  data.appendWord(uint32(sim.model.links.len))
  for l in sim.model.links:
    data.appendWord(uint32(l.a))
    data.appendWord(uint32(l.b))
    data.appendFloat(l.length)
    data.appendFloat(l.compliance)
    data.add byte(l.kind)
  data.appendWord(uint32(sim.model.faces.len))
  for f in sim.model.faces:
    for i in f: data.appendWord(uint32(i))
  data.appendWord(uint32(sim.model.obstacles.len))
  for o in sim.model.obstacles:
    data.appendVector(o.origin)
    data.appendVector(o.normal)
    data.appendFloat(o.radius)
    data.appendFloat(o.friction)
    data.add byte(o.center != nil)
  data.appendWord(uint32(sim.model.shells.len))
  for shell in sim.model.shells:
    data.appendWord(uint32(shell.first))
    data.appendWord(uint32(shell.count))
    data.appendFloat(shell.clearance)
    data.appendFloat(shell.travel)
    data.appendFloat(shell.friction)
    data.appendWord(uint32(shell.reaction))
    for x in shell.weights:data.appendFloat(x)
    for x in shell.limits:data.appendFloat(x)
    data.appendWord(uint32(shell.reserve.len))
    for x in shell.reserve:data.appendFloat(x)
  data.appendFloat(sim.model.spacing)
  data.appendFloat(sim.model.rub)
  data.appendWord(uint32(sim.model.guards.len))
  for o in sim.model.guards:
    for index in [o.response,o.tip,o.first,o.past]:data.appendWord(uint32(index))
    data.appendFloat(o.leverage)
    data.appendWord(if o.chain==nil:0'u32 else:uint32(o.chain.axes.len))
    if o.chain!=nil:
      for h in o.chain.axes:
        data.appendWord(uint32(h.id))
        data.appendVector(h.axis)
        data.appendVector(h.pivot)
    data.appendFloat(o.radius)
    data.appendFloat(o.friction)
  data.add byte(sim.model.wind != nil)
  data.appendVector(sim.cfg.gravity.rawVec3)
  data.appendFloat(sim.cfg.damping)
  data.appendFloat(sim.cfg.airDensity)
  const code = SolverVersion & staticRead(currentSourcePath()) & staticRead("dynamics.nim") &
    staticRead("../../cg/modeling_hinge_drive_nim/src/hinge_drive_lib.nim") &
    staticRead("../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib.nim")
  let key = storage.computeCacheKey(CacheKeyInput(schemaVersion: 1,
    generatorDigest: digest.sha256Hex(code), dependencyDigests: @[digest.sha256Hex(data)],
    compilerVersion: NimVersion, numericProfile: (when defined(release): "release" else: "debug"),
    targetFeatures: @[hostOS,hostCPU], canonicalInputs: @[
      storage.paramInt("start",sim.origin), storage.paramInt("step",sim.cfg.stepTicks),
      storage.paramInt("iterations",sim.cfg.iterations), storage.paramString("drivers",motionRevision)]))
  if key.issues.len > 0: raise newException(ValueError,key.issues[0].message)
  sim.identity = key.value
  sim.disk = storage.initCacheStore(directory)

proc storeState(sim: Simulation) =
  var data = newSeqOfCap[byte](sim.model.nodes.len*24)
  for i, p in sim.cursor.positions:
    data.appendVector(p.rawVec3)
    data.appendVector(sim.cursor.velocities[i].rawVec3)
  for torque in sim.cursor.loads:data.appendFloat(torque)
  let problems = storage.put(sim.disk,sim.checkpointKey(int64(sim.cursor.time)),data)
  if problems.len != 0: raise newException(IOError, problems[0].message)
  inc sim.work.diskWrites

proc readVector(data: seq[byte], offset: var int): Vec3 =
  for axis in 0..2:
    var bits = 0'u32
    for shift in [0,8,16,24]:
      bits = bits or (uint32(data[offset]) shl shift)
      inc offset
    result[axis] = cast[float32](bits)

proc tryRestore(sim: Simulation, base: int64) =
  let period = sim.cfg.stepTicks.int64*sim.cfg.checkpointSteps.int64
  var tick = base - (base-sim.origin) mod period
  # Bound filesystem work on long cold seeks. A miss always falls back to integration.
  for attempt in 0..3:
    if tick <= int64(sim.cursor.time): break
    let entry = storage.get(sim.disk,sim.checkpointKey(tick))
    case entry.kind
    of ckMiss: discard
    of ckCorrupt: inc sim.work.corruptions
    of ckHit:
      if entry.payload.len != 24*sim.model.nodes.len+4*sim.model.motors.len:
        inc sim.work.corruptions
      else:
        var frame = ParticleFrame(time: Tick(tick))
        var offset = 0
        var valid = true
        for i in 0..<sim.model.nodes.len:
          let p = readVector(entry.payload,offset)
          let v = readVector(entry.payload,offset)
          if not isFinite(p) or not isFinite(v):
            valid = false
            break
          frame.positions.add Point[Local](p)
          frame.velocities.add Direction[Local](v)
        if valid:
          for j in 0..<sim.model.motors.len:
            var bits=0'u32
            for shift in [0,8,16,24]:
              bits=bits or (uint32(entry.payload[offset]) shl shift)
              inc offset
            let torque=cast[float32](bits)
            if not isFinite(torque):valid=false
            frame.loads.add torque
        if valid:
          sim.cursor = move(frame)
          sim.future = default(ParticleFrame)
          inc sim.work.diskHits
          return
        inc sim.work.corruptions
    tick -= period
