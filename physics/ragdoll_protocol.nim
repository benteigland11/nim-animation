## Private file contract between Sculpt and the muscle simulator.
## SI, Y up, xyzw rotations, degrees for joint stops. Bodies are described twice:
## `home` in the standing machine, where joints are measured, and `at` when the take starts.
import std/sets
import ./protocol
export protocol.XYZ, protocol.valid, protocol.requireRigid, protocol.revision

const ragdollVersion* = 1
type
  Turnf* = array[4,float32]
  Placement* = object
    p*: XYZ
    q*: Turnf
  Shape* = enum block3, ball3
  Mass* = object
    name*, actor*: string     ## Bodies of one actor never collide with each other.
    shape*: Shape
    home*, at*: Placement
    size*, velocity*, spin*: XYZ
    mass*, friction*: float32 ## Zero mass is fixed scenery.
  LinkKind* = enum socket, hinge, bolt
  Link* = object
    kind*: LinkKind
    support*, load*: string
    point*, axis*: XYZ        ## In the standing machine. Axis runs along the bone, or the hinge pin.
    lower*, upper*: float32   ## Hinge stops, degrees from standing.
    swing*, twist*: float32   ## Socket stops, degrees either way.
    torque*, speed*, rate*: float32
    hold*: float32            ## Newtons before it shears. 0 never does.
  Aim* = object
    ## Authored pose of one actor at one instant: where each body wants to be.
    t*: float32
    pose*: seq[Placement]
  Tone* = object
    t*, tension*, stance*: float32 ## Muscle tension, and how much the planted feet steer the body.
  Reflexes* = object
    slack*, floor*, recover*: float32
  Actor* = object
    name*, root*: string
    bodies*: seq[string]      ## Order of Aim.pose.
    feet*: seq[string]
    aims*: seq[Aim]
    tones*: seq[Tone]
    reflex*: Reflexes
  Reach* = object
    ## A hand driven at a point by the actor's own arm. The chest takes the recoil.
    hand*, brace*, target*: string ## An empty target is a world point.
    palm*, spot*: XYZ         ## Standing-space points on the hand and on the target.
    start*, stop*, force*, speed*: float32
    grip*: float32            ## Close within this many metres. 0 is a strike.
    hold*, release*: float32  ## Newtons before the grip slips, and when it lets go.
  Thrust* = object
    actor*: string
    start*, stop*: float32
    dv*: XYZ                  ## Speed added to the whole actor, over the window.
    feet*: bool               ## Only while a foot is on the ground.
  Terrain* = object
    x*, z*, cell*: float32
    nx*, nz*: int
    heights*: seq[float32]    ## Rows of x. Empty is flat rigid ground at zero.
    yields*: float32          ## Metres a sole sinks under 200 kN. 0 is rigid.
    deepest*: float32         ## Bedrock, metres down.
  FightPlan* = object
    hz*, every*: int          ## Solver steps per second, and steps per saved row.
    seconds*, friction*: float32
    ground*: Terrain
    masses*: seq[Mass]
    links*: seq[Link]
    actors*: seq[Actor]
    reaches*: seq[Reach]
    thrusts*: seq[Thrust]
  Touch* = object
    ## One pair's contact over one saved row. b= -1 is the ground.
    row*, a*, b*: int
    p*, n*, slip*: XYZ        ## Point, normal towards a, and sliding velocity of a.
    impulse*, speed*: float32 ## N s over the row, and closing speed if it just hit.
  Gouge* = object
    ## Ground that gave way under one body during one saved row.
    row*, a*: int
    p*, slip*: XYZ
    depth*, radius*, force*: float32
  Snap* = object
    t*: float32
    what*: string
  FightTake* = object
    version*: int
    revision*: string
    plan*: string             ## Fingerprint of the plan.
    names*: seq[string]
    rows*: seq[float32]       ## 7 per body per saved instant.
    touches*: seq[Touch]
    snaps*: seq[Snap]
    gouges*: seq[Gouge]

func massIndex*(p: FightPlan, name: string): int =
  for i, m in p.masses:
    if m.name == name: return i
  raise newException(ValueError, "Unknown body " & name)

func rowsOf*(p: FightPlan): int = int(p.seconds*p.hz.float32/p.every.float32+0.5)+1

func fingerprint*(text: string): string =
  var h = 1469598103934665603'u64
  for c in text: h = (h xor uint64(ord(c)))*1099511628211'u64
  $h

func check*(p: FightPlan) =
  requireRigid(p.hz in 120..4800 and p.every > 0 and p.hz mod p.every == 0 and p.seconds > 0 and
    p.seconds < 60 and p.masses.len > 0, "invalid clock or empty plan")
  var names: HashSet[string]
  for m in p.masses:
    requireRigid(m.name.len > 0 and not names.containsOrIncl(m.name), "missing or duplicate name " & m.name)
    requireRigid(m.size.valid and min(m.size) > 0 and m.home.p.valid and m.at.p.valid and
      m.velocity.valid and m.spin.valid and m.mass.valid and m.mass >= 0, "invalid body " & m.name)
  for l in p.links:
    requireRigid(p.masses[p.massIndex(l.load)].mass > 0 and l.support != l.load, "invalid joint to " & l.load)
    discard p.massIndex(l.support)
    if l.kind == hinge: requireRigid(l.lower <= l.upper, "hinge stops are reversed on " & l.load)
  for a in p.actors:
    for b in a.bodies: discard p.massIndex(b)
    requireRigid(a.root in a.bodies and a.aims.len > 0 and a.tones.len > 0, "actor needs a root, a pose and a tone")
    for i, k in a.aims:
      requireRigid(k.pose.len == a.bodies.len and (i == 0 or k.t > a.aims[i-1].t), "invalid pose track for " & a.name)
  for r in p.reaches:
    requireRigid(r.start < r.stop and r.force > 0 and r.speed > 0, "invalid reach of " & r.hand)
    discard p.massIndex(r.hand)
    discard p.massIndex(r.brace)
    if r.target.len > 0: discard p.massIndex(r.target)
