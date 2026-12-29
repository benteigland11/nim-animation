## Cylindrical coordinates about +Y. Origin at the centre of the foot.
## Positive turns run from +X toward -Z. All linear units must agree.
import std/math

type
  Band* = enum stake, course, binding
  Loom* = object
    base, lip, tall, rise, depth, post, clearance, looseness:float64
    n, m, wraps:int
  Sample* = array[3,float64]

func loom*(base=130.0, lip=170.0, height=165.0, stakes=48, rows=22,
           thickness=2.1, postRadius=2.0, clearance=0.2, irregularity=0.12,
           lashings=128):Loom =
  ## Positive radii, height and strip thickness in mm by default.
  ## stakes must be even, rows and lashings positive. irregularity in [0,1].
  ## clearance is extra radial space between the post and the woven strip.
  for v in [base,lip,height,thickness,postRadius]:
    if not (v>0 and v<Inf): raise newException(ValueError,"Expected positive dimensions")
  let gap = thickness*0.5+postRadius+clearance
  if stakes notin 4..65536 or stakes mod 2!=0 or rows notin 1..65536 or
     lashings notin 1..65536 or not (clearance>=0 and gap<min(base,lip)/4 and
     irregularity>=0 and irregularity<=1) or thickness>=height/float64(rows) or
     postRadius*2>=min(base,lip)*sin(PI/stakes.float64):
    raise newException(ValueError,"Invalid basket spacing")
  Loom(base:base,lip:lip,tall:height,n:stakes,m:rows,rise:height/rows.float64,
       depth:thickness,post:postRadius,clearance:clearance,looseness:irregularity,wraps:lashings)

func count*(l:Loom,b:Band):int =
  case b
  of stake:l.n
  of course:l.m
  of binding:1

func centre*(l:Loom,b:Band,index:int,t:float64):Sample =
  ## Normalized distance up a stake or around a closed course or rim.
  if index<0 or index>=l.count(b) or not (t>=0 and t<=1):
    raise newException(ValueError,"Invalid strand coordinate")
  let k = index.float64
  let a = 2*PI*(if b==stake:k/l.n.float64 else:t)
  var h = case b
          of stake:t
          of course:(k+0.5)/l.m.float64
          of binding:1.0
  let wave = sin(3*a+4*h)+0.42*sin(11*a-2*h)
  var radius = l.base+(l.lip-l.base)*h*(1.46-0.46*h)
  radius += l.looseness*l.rise*(sin(5*a-3*h)+wave)
  var y = h*l.tall + l.looseness*l.rise*h*wave
  case b
  of course:
    let over = cos(0.5*l.n.float64*a + k*PI)
    radius += (l.post+0.5*l.depth+l.clearance)*over
    y += l.looseness*l.rise*0.62*sin(17*a+2*k)
  of binding:
    let winding = a*l.wraps.float64
    radius += (l.post+l.depth)*cos(winding)
    y += (l.post+l.depth)*sin(winding)
  of stake: discard
  [radius*cos(a),y,-radius*sin(a)]
