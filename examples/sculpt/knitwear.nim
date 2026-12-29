## Fitted shirt and pullover for the cast hand in wrist coordinates.
import std/math
import sculpt/forms
from sculpt/api import ease

let
  linenCuff* = patch(84,30,proc(u,v:float32):Point[Local] =
    let a = u*Turn
    let along = ease(0,0.18,v)
    let folded = (1-ease(0.14,0.21,v))*ease(0,0.13,v)
    let r = 0.018+0.009*along+0.006*v+0.0019*folded+
      0.0015*cos(a*5+v*2)+0.00065*sin(a*11+v*3)+0.0013*sin(23*v+2*cos(3*a))*v
    localPoint(r*sin(a),-0.021-0.065*v-0.0028*cos(3*a)+0.006*folded,r*cos(a)*0.79),true)
  # Carry the turned edge into the sweater on one continuous surface.
  sweater* = patch(116,62,proc(u,v:float32):Point[Local] =
    let a = u*Turn
    let d = v*0.176
    let lip = ease(0,0.012,d)
    let sleeve = ease(0.031,0.059,d)
    let r = 0.021+0.016*lip+0.011*sleeve+0.007*v+
      0.00147*sin(5*a+2*v)+0.00086*sin(47*a+3*v)*(1-sleeve)+
      0.0012*cos(212*d+sin(4*a))+sleeve*0.0024*sin(11*a+2.5*v)
    localPoint(r*sin(a),-0.053-d+0.003*sin(4*a+v)+0.003*lip,r*cos(a)*(0.83+0.12*sleeve)),true)
