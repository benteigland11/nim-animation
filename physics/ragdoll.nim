## Two jointed machines, their muscles and everything they hit.
## Build with physics/build.sh. The renderer never links nim_physics.
import std/[os, json, jsonutils, times, math, strformat, tables, sequtils]
import nim_physics
import ./ragdoll_protocol
import ../cg/modeling_torque_servo_nim/src/torque_servo_lib as muscle

const sourceRevision {.strdefine.} = ""
static: doAssert sourceRevision.len == 40, "Use physics/build.sh to pin a git revision"
type
  F = float64
  V = Vec3[F]
  Q = Quat[F]

func v(p: XYZ): V = vec3(p[0].F, p[1].F, p[2].F)
func q(t: Turnf): Q = normalize(Q(x: t[0].F, y: t[1].F, z: t[2].F, w: t[3].F))
func xyz(p: V): XYZ = [p.x.float32, p.y.float32, p.z.float32]
func a3(p: V): V3 = [p.x, p.y, p.z]
func a4(r: Q): Q4 = [r.x, r.y, r.z, r.w]
func back(p: V3): V = vec3(p[0], p[1], p[2])
func smoothstep(a, b, x: F): F =
  let u = clamp((x-a)/(b-a), 0.0, 1.0)
  u*u*(3-2*u)
func unitOr(p, other: V): V = (if length(p) > 1e-6: normalize(p) else: other)

proc simulate(plan: FightPlan, print: string): FightTake =
  var cfg = defaultSolverConfig[F]()
  cfg.substeps = 2
  cfg.hitEventThreshold = 0.6
  cfg.restitutionThreshold = 1e9 # Steel that crumples gives nothing back.
  cfg.contactHertz = 60
  var w = initWorld[F](cfg = cfg)
  let dt = 1/plan.hz.F
  var handles: seq[BodyHandle]
  var layers: Table[string, uint32]
  for m in plan.masses:
    if m.actor.len > 0 and m.actor notin layers: layers[m.actor] = 1'u32 shl (layers.len+1)
  for m in plan.masses:
    let kind = if m.mass == 0: btStatic else: btDynamic
    let kg = if m.mass == 0: 1.0 else: m.mass.F
    let layer = if m.actor.len > 0: layers[m.actor] else: 1'u32
    let mask = if m.actor.len > 0: not layer else: high(uint32)
    let id = case m.shape
      of block3: w.createBoxBody(v(m.size)*0.5, v(m.at.p), kg, kind, q(m.at.q), v(m.velocity), v(m.spin),
        m.friction.F, 0, ccdEnabled = false, collisionLayer = layer, collisionMask = mask)
      of ball3: w.createSphereBody(m.size[0].F*0.5, v(m.at.p), kg, kind, q(m.at.q), v(m.velocity), v(m.spin),
        m.friction.F, 0, collisionLayer = layer, collisionMask = mask)
    doAssert id.index.int == handles.len
    handles.add id
  let bodies = handles.len
  let ground =
    if plan.ground.heights.len == 0:
      w.createBoxBody(vec3(400.0, 2, 400), vec3(0.0, -2, 0), 1, btStatic, friction = plan.friction.F)
    else:
      let g = plan.ground
      var h = newSeq[F](g.heights.len)
      for i, y in g.heights: h[i] = y.F
      var field = initHeightField[F](g.nx, g.nz, g.cell.F, g.cell.F, h, vec3(g.x.F, 0, g.z.F))
      # Leave room below for ground that will give way.
      field.minH = min(field.minH, -g.deepest.F-0.05)
      field.bounds.min.y = field.minH
      w.createHeightFieldBody(field, friction = plan.friction.F)

  type Live = object
    a, b: int
    aim: int                 ## Actor whose muscles drive it, or -1.
    ia, ib: int              ## Slots in Aim.pose.
    link: Link
    joint: JointHandle
    pinA, refA, refB: V      ## Hinge pin and zero marks, local.
    whole: bool
  var live: seq[Live]
  var slot: seq[Table[string, int]]
  for a in plan.actors:
    var t: Table[string, int]
    for i, b in a.bodies: t[b] = i
    slot.add t
  for l in plan.links:
    let a = plan.massIndex(l.support)
    let b = plan.massIndex(l.load)
    let (ha, hb) = (plan.masses[a].home, plan.masses[b].home)
    let (qa, qb) = (q(ha.q), q(hb.q))
    let la = rotate(conj(qa), v(l.point)-v(ha.p))
    let lb = rotate(conj(qb), v(l.point)-v(hb.p))
    let axis = unitOr(v(l.axis), vec3(1.0, 0, 0))
    var n = Live(a: a, b: b, link: l, aim: -1, whole: true)
    var def: JointDef[F]
    case l.kind
    of hinge:
      def = hingeJointDef(handles[a], handles[b], la, lb, rotate(conj(qa), axis), rotate(conj(qb), axis),
        hertz = 120, enableLimit = true, lowerAngle = degToRad(l.lower.F), upperAngle = degToRad(l.upper.F))
      def.localRefB = rotate(conj(qb), rotate(qa, def.localRefA))
      n.pinA = def.localAxisA
      n.refA = def.localRefA
      n.refB = def.localRefB
    of socket:
      let frame = quatFromTwistAxis(axis)
      def = swingTwistJointDef(handles[a], handles[b], la, lb, conj(qa)*frame, conj(qb)*frame, hertz = 120,
        swingLimitY = degToRad(l.swing.F), swingLimitZ = degToRad(l.swing.F),
        twistMin = -degToRad(l.twist.F), twistMax = degToRad(l.twist.F))
    of bolt:
      def = weldJointDef(handles[a], handles[b], la, lb, hertz = 120, breakForce = l.hold.F)
      def.autoRefRot = false
      def.refRot = conj(qa)*qb
    n.joint = w.addJoint(def)
    if l.torque > 0:
      for i in 0..plan.actors.high:
        if l.support in slot[i] and l.load in slot[i]:
          n.aim = i
          n.ia = slot[i][l.support]
          n.ib = slot[i][l.load]
    live.add n

  type Mind = object
    ids: seq[int]
    root: int
    rootSlot: int
    feet: seq[int]
    mass, loss: F
    k, tone: int
  var minds: seq[Mind]
  for i, a in plan.actors:
    var m = Mind(root: plan.massIndex(a.root), rootSlot: slot[i][a.root])
    for b in a.bodies:
      m.ids.add plan.massIndex(b)
      m.mass += plan.masses[m.ids[^1]].mass.F
    for f in a.feet: m.feet.add plan.massIndex(f)
    minds.add m
  var grips = newSeq[tuple[on, done: bool]](plan.reaches.len)
  var jolts = newSeq[F](plan.actors.len) # Speed each machine was robbed of this step.
  var feetDown = newSeq[F](bodies) # Seconds since each body last pressed on the ground.
  for f in feetDown.mitems: f = 1
  var press = newSeq[F](bodies)    # Newtons on the ground, smoothed over a few steps.
  var pressed = newSeq[tuple[p, slip: V, j: F]](bodies)
  var gouge: Table[int, int]

  template pos(i: int): V = w.bodyPos(handles[i])
  template rot(i: int): Q = w.bodyRot(handles[i])
  template vel(i: int): V = w.bodyLinVel(handles[i])
  template spin(i: int): V = w.bodyAngVel(handles[i])
  proc give(i: int): Mat3[F] = w.arena.sims[int(w.arena.denseIndex(handles[i]))].invInertiaWorld
  proc rows(a, b: Mat3[F]): M3 =
    for c in 0..2:
      let k = a.cols[c]+b.cols[c]
      result[0][c] = k.x
      result[1][c] = k.y
      result[2][c] = k.z
  func angle(l: Live, qa, qb: Q): F =
    let r = rotate(conj(qa), rotate(qb, l.refB))
    let r2 = r-l.pinA*dot(r, l.pinA)
    arctan2(dot(cross(l.refA, r2), l.pinA), dot(l.refA, r2))
  proc spotAt(i: int, standing: XYZ): V =
    pos(i)+rotate(rot(i), rotate(conj(q(plan.masses[i].home.q)), v(standing)-v(plan.masses[i].home.p)))
  proc velocityAt(i: int, p: V): V = vel(i)+cross(spin(i), p-pos(i))
  proc shove(i: int, j, p: V) = w.applyImpulse(handles[i], j, p)

  func between(a: Actor, k: int, t: F): F =
    if k >= a.aims.high: 0.0 else: clamp((t-a.aims[k].t.F)/(a.aims[k+1].t-a.aims[k].t).F, 0, 1)
  func poseOf(a: Actor, k, s: int, u: F): tuple[p: V, q: Q] =
    let x = a.aims[k].pose[s]
    if k >= a.aims.high or u <= 0: return (v(x.p), q(x.q))
    let y = a.aims[k+1].pose[s]
    (v(x.p)+(v(y.p)-v(x.p))*u, slerp(q(x.q), q(y.q), u))
  func rateOf(a: Actor, k, s: int): tuple[v, w: V] =
    if k >= a.aims.high: return
    let h = (a.aims[k+1].t-a.aims[k].t).F
    let x = a.aims[k].pose[s]
    let y = a.aims[k+1].pose[s]
    ((v(y.p)-v(x.p))/h, back(rotationVector(a4(q(y.q)*conj(q(x.q)))))/h)

  let steps = (plan.rowsOf-1)*plan.every
  var take = FightTake(version: ragdollVersion, revision: sourceRevision, plan: print)
  for m in plan.masses: take.names.add m.name
  take.rows = newSeqOfCap[float32](bodies*7*plan.rowsOf)
  var pair: Table[tuple[a, b: int], int] # Open touch per pair in this row.
  let began = cpuTime()
  for s in 0..steps:
    if s mod plan.every == 0:
      for i in 0..<bodies:
        let p = pos(i)
        let r = rot(i)
        for x in [p.x, p.y, p.z, r.x, r.y, r.z, r.w]: take.rows.add x.float32
      if not isFinite(take.rows[^1]): quit &"The take blew up at {s.F*dt:.3f} s"
      pair.clear
      gouge.clear
    if s == steps: break
    let t = s.F*dt
    let row = s div plan.every

    for i, a in plan.actors:
      while minds[i].k < a.aims.high and t >= a.aims[minds[i].k+1].t.F: inc minds[i].k
      while minds[i].tone < a.tones.high and t >= a.tones[minds[i].tone+1].t.F: inc minds[i].tone
      let n = minds[i].tone
      var tone = a.tones[n]
      if n < a.tones.high:
        let b = a.tones[n+1]
        let u = clamp((t-tone.t.F)/(b.t-tone.t).F, 0, 1).float32
        tone.tension += (b.tension-tone.tension)*u
        tone.stance += (b.stance-tone.stance)*u
      let reflex = Reflex(slack: a.reflex.slack.F, floor: a.reflex.floor.F, recover: a.reflex.recover.F)
      let tension = tone.tension.F*(1-minds[i].loss)
      let k = minds[i].k
      let u = a.between(k, t)

      # Muscles. Two sweeps carry a hip's effort down to the foot in the same step.
      for sweep in 0..1:
        for l in live:
          if l.aim != i or not l.whole: continue
          let (_, qa) = a.poseOf(k, l.ia, u)
          let (_, qb) = a.poseOf(k, l.ib, u)
          let (_, wa) = a.rateOf(k, l.ia)
          let (_, wb) = a.rateOf(k, l.ib)
          let servo = Servo(torque: l.link.torque.F, speed: degToRad(l.link.speed.F), rate: l.link.rate.F)
          var j: V
          if l.link.kind == hinge:
            let pin = rotate(rot(l.a), l.pinA)
            let hub = give(l.a)
            let arm = give(l.b)
            j = pin*servo.hingeImpulse(
              clamp(l.angle(qa, qb), degToRad(l.link.lower.F), degToRad(l.link.upper.F))-l.angle(rot(l.a), rot(l.b)),
              dot(wb-wa, rotate(qa, l.pinA)), dot(spin(l.b)-spin(l.a), pin), dot(pin, hub*pin+arm*pin), tension, dt)
          else:
            j = back(servo.ballImpulse(a4(rot(l.a)), a4(rot(l.b)), a4(conj(qa)*qb),
              a3(rotate(rot(l.a), rotate(conj(qa), wb-wa))), a3(spin(l.a)), a3(spin(l.b)),
              rows(give(l.a), give(l.b)), tension, dt))
          w.applyAngularImpulse(handles[l.b], j)
          w.applyAngularImpulse(handles[l.a], -j)

      # Planted feet steer the body, no harder than soles that grip its own weight can.
      var planted = 0.0
      for f in minds[i].feet:
        # A stride leaves the ground for a moment and still carries the body.
        planted = max(planted, 1-smoothstep(0.08, 0.3, feetDown[f]))
      let hold = tone.stance.F*planted*(1-minds[i].loss)
      if hold > 0:
        let r = minds[i].root
        let (p, face) = a.poseOf(k, minds[i].rootSlot, u)
        let (go, roll) = a.rateOf(k, minds[i].rootSlot)
        let weight = minds[i].mass*9.81
        var f = ((p-pos(r))*30.0+(go-vel(r))*9.0)*minds[i].mass
        f.y = clamp(f.y, -0.2*weight, 1.1*weight)
        let flat = vec3(f.x, 0.0, f.z)
        if length(flat) > weight*0.85: f = flat*(weight*0.85/length(flat))+vec3(0.0, f.y, 0)
        for b in minds[i].ids:
          w.applyImpulse(handles[b], f*(hold*dt*plan.masses[b].mass.F/minds[i].mass))
        let upright = Servo(torque: weight*2.4*hold, speed: 5, rate: 9)
        w.applyAngularImpulse(handles[r], back(upright.ballImpulse([0.0, 0, 0, 1], a4(rot(r)), a4(face), a3(roll),
          [0.0, 0, 0], a3(spin(r)), rows(give(r)*0.1, Mat3[F]()), 1, dt)))
      minds[i].loss = reflex.recovered(minds[i].loss, dt)

    for z in plan.thrusts:
      if t < z.start.F or t >= z.stop.F: continue
      for i, a in plan.actors:
        if a.name != z.actor: continue
        var down = not z.feet
        for f in minds[i].feet: down = down or feetDown[f] < 0.05
        if down:
          for b in minds[i].ids:
            w.applyImpulse(handles[b], v(z.dv)*(plan.masses[b].mass.F*dt/(z.stop-z.start).F))

    for g, r in plan.reaches:
      if grips[g].done or t < r.start.F or (t >= r.stop.F and not grips[g].on): continue
      let h = plan.massIndex(r.hand)
      let c = plan.massIndex(r.brace)
      let palm = spotAt(h, r.palm)
      var goal = v(r.spot)
      var going = zeroVec3[F]()
      var b = -1
      if r.target.len > 0:
        b = plan.massIndex(r.target)
        goal = spotAt(b, r.spot)
        going = velocityAt(b, goal)
      let gap = goal-palm
      let d = length(gap)
      if grips[g].on:
        # A closed hand is a clutch. It drags on a load it cannot stop at once.
        if t >= r.release.F or d > max(2.2, r.grip.F*2):
          take.snaps.add Snap(t: t.float32, what: (if t >= r.release.F: "release " else: "slip ") & r.hand)
          grips[g] = (false, true)
          continue
        var j = (going-velocityAt(h, palm)+gap*12.0)*(plan.masses[h].mass.F*0.7)
        let most = r.hold.F*dt
        if length(j) > most: j = j*(most/length(j))
        shove(h, j, palm)
        shove(b, -j, goal)
        continue
      if r.grip > 0 and d < r.grip.F and b >= 0:
        grips[g].on = true
        take.snaps.add Snap(t: t.float32, what: "grip " & r.hand & " " & r.target)
        continue
      # Wind up over the first third, then go flat out.
      let ramp = clamp((t-r.start.F)/max(0.05, (r.stop-r.start).F*0.33), 0.1, 1)
      let speed = if r.grip > 0: min(r.speed.F, d*10) else: r.speed.F
      let need = going+gap*(ramp*speed/max(d, 1e-3))-velocityAt(h, palm)
      var j = need*(plan.masses[h].mass.F*0.6)
      let most = r.force.F*dt
      if length(j) > most: j = j*(most/length(j))
      shove(h, j, palm)
      shove(c, -j, palm)

    w.step(dt)

    for f in feetDown.mitems: f += dt
    for g in pressed.mitems: g.j = 0
    for g in jolts.mitems: g = 0
    template index(h: BodyHandle): int = (if h == ground: -1 else: h.index.int)
    proc touched(ha, hb: BodyHandle, p, n: V, impulse, speed: F) =
      if impulse <= 0: return
      var a = index(ha)
      var b = index(hb)
      var normal = -n # Towards a.
      if a < 0 or (b >= 0 and plan.masses[a].mass == 0):
        swap a, b
        normal = n
      if a < 0: return
      if b < 0 or plan.masses[b].mass == 0:
        if normal.y > 0.5: feetDown[a] = 0
      for i, m in minds:
        # Its own footfalls never surprise a machine.
        if a in m.ids and (b >= 0 or a notin m.feet) or b in m.ids: jolts[i] += impulse/m.mass
      if (a, b) notin pair:
        pair[(a, b)] = take.touches.len
        take.touches.add Touch(row: row, a: a, b: b)
      let slip = velocityAt(a, p)-(if b < 0: zeroVec3[F]() else: velocityAt(b, p))
      let e = addr take.touches[pair[(a, b)]]
      e.impulse += impulse.float32
      if speed.float32 >= e.speed or speed == 0:
        e.p = xyz(p)
        e.n = xyz(normal)
        e.slip = xyz(slip-normal*dot(slip, normal))
      e.speed = max(e.speed, speed.float32)
      if b < 0:
        let j = pressed[a].j+impulse
        pressed[a].p = pressed[a].p*(pressed[a].j/j)+p*(impulse/j)
        pressed[a].slip = xyz(slip).v
        pressed[a].j = j
    for e in w.contactEvents.beginEvents: touched(e.bodyA, e.bodyB, e.point, e.normal, e.totalNormalImpulse, 0)
    for e in w.contactEvents.persistEvents: touched(e.bodyA, e.bodyB, e.point, e.normal, e.totalNormalImpulse, 0)
    for e in w.contactEvents.hitEvents:
      # Impulse was already counted by the begin or persist record.
      touched(e.bodyA, e.bodyB, e.point, e.normal, 1e-6, e.approachSpeed)
    if plan.ground.yields > 0:
      # Pavement is no spring. It sinks under the load, keeps the energy and stays down.
      let g = plan.ground
      for i in 0..<bodies:
        press[i] += (pressed[i].j/dt-press[i])*min(1, dt*70)
        if pressed[i].j <= 0 or plan.masses[i].mass < 700: continue
        let speed = length(pressed[i].slip)
        let depth = min(g.deepest.F, g.yields.F*pow(press[i]/200e3, 0.8)*(1+speed*0.22))
        if depth < 0.015: continue
        # A sliding body shears what stands in front of it.
        let s = plan.masses[i].size
        let radius = clamp(sqrt(s[0].F*s[2].F)*0.42, 0.45, 1.5)
        let lead = pressed[i].slip*(min(speed*0.09, radius)/max(speed, 1e-6))
        let c = pressed[i].p+lead
        let reach = radius+length(lead)*0.5+g.cell.F
        var sank = 0.0
        for z in max(1, int((c.z-reach-g.z.F)/g.cell.F))..min(g.nz-2, int((c.z+reach-g.z.F)/g.cell.F)+1):
          for x in max(1, int((c.x-reach-g.x.F)/g.cell.F))..min(g.nx-2, int((c.x+reach-g.x.F)/g.cell.F)+1):
            let away = hypot(g.x.F+x.F*g.cell.F-c.x, g.z.F+z.F*g.cell.F-c.z)
            let bowl = -depth*(1-smoothstep(radius*0.75, reach, away))
            let k = z*g.nx+x
            let had = w.heightFields[^1].heights[k]
            if bowl < had:
              let now = max(bowl, had-7*dt)
              w.heightFields[^1].heights[k] = now
              sank = max(sank, had-now)
        if sank > 1e-5:
          if i notin gouge:
            gouge[i] = take.gouges.len
            take.gouges.add Gouge(row: row, a: i)
          let e = addr take.gouges[gouge[i]]
          e.p = xyz(pressed[i].p)
          e.slip = xyz(pressed[i].slip)
          e.depth = max(e.depth, depth.float32)
          e.radius = radius.float32
          e.force = max(e.force, press[i].float32)
    if s == plan.hz div 25:
      # Taken over in mid stride, joints need a moment to settle before they can tear.
      for l in live:
        if l.link.kind != bolt and l.link.hold > 0: discard w.setJointBreakThresholds(l.joint, l.link.hold.F, 0)
    var lost = false
    for l in live.mitems:
      if l.whole and l.link.hold > 0 and w.isJointBroken(l.joint):
        l.whole = false
        take.snaps.add Snap(t: t.float32, what: "shear " & l.link.load)
        lost = lost or l.link.kind != bolt
    if lost:
      # A torn-off limb has no muscles, carries no weight and does not balance anyone.
      for i in 0..minds.high:
        var kept = @[minds[i].root]
        var k = 0
        while k < kept.len:
          for l in live:
            if l.whole and l.a == kept[k] and l.b in minds[i].ids and l.b notin kept: kept.add l.b
          inc k
        for l in live.mitems:
          if l.aim == i and l.b notin kept: l.aim = -1
        minds[i].ids.keepItIf(it in kept)
        minds[i].feet.keepItIf(it in kept)
        minds[i].mass = 0
        for b in minds[i].ids: minds[i].mass += plan.masses[b].mass.F
    for i, a in plan.actors:
      let jolt = jolts[i]-2*9.81*dt
      if jolt > 0:
        minds[i].loss = Reflex(slack: a.reflex.slack.F, floor: a.reflex.floor.F, recover: a.reflex.recover.F).shaken(minds[i].loss, jolt)
  echo &"{plan.seconds:.2f} s, {bodies} bodies, {take.touches.len} touches, {take.snaps.len} snaps, {take.gouges.len} gouges, CPU {cpuTime()-began:.1f} s"
  take

if paramCount() != 2: quit "ragdoll PLAN.json TAKE.json"
let text = readFile(paramStr(1))
var plan: FightPlan
plan.fromJson(parseJson(text))
plan.check
writeFile(paramStr(2), $toJson(plan.simulate(fingerprint(text))))
