## Cartesian frame. Origin at the first socket, +X points to the second
## socket, +Y toward the chosen bow, +Z out of the bend plane. Units mm
## by default, or one consistent unit. Tangents point from inlet to outlet.
import std/math

type
  ServiceArc* = object
    chord, length, halfAngle: float64

func serviceArc*(span, stock: float64, minRadius=0.0): ServiceArc =
  ## Positive socket span and cut length. Minimum permitted bend radius
  ## in the same units (zero disables that constraint).
  if not (span > 0 and stock >= span and minRadius >= 0 and
          stock < Inf and minRadius < Inf):
    raise newException(ValueError, "Hose cannot reach both sockets")
  var lo=0.0
  var hi=PI
  if stock > span:
    for i in 1..55:
      let a=(lo+hi)/2
      if sin(a)/a > span/stock: lo=a
      else: hi=a
  if 2*lo*minRadius>stock:
    raise newException(ValueError, "Bend radius below fitting limit")
  ServiceArc(chord:span,length:stock,halfAngle:lo)

func pointAt*(arc: ServiceArc, fraction: float64): array[2,float64] =
  ## Position at fraction of cut length, inclusive range 0..1.
  if not (arc.chord>0 and fraction>=0 and fraction<=1):
    raise newException(ValueError,"Invalid distance along hose")
  let a=arc.halfAngle
  if a==0 or fraction==0 or fraction==1:return [fraction*arc.chord,0.0]
  let d=arc.length*sin(fraction*a)/a
  [d*cos((1-fraction)*a),d*sin((1-fraction)*a)]

func directionAt*(arc: ServiceArc, fraction: float64): array[2,float64] =
  ## Unit tangent at fraction of cut length, inclusive range 0..1.
  if not (arc.chord>0 and fraction>=0 and fraction<=1):
    raise newException(ValueError,"Invalid distance along hose")
  let angle=(1-2*fraction)*arc.halfAngle
  [cos(angle),sin(angle)]
