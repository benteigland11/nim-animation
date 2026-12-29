import std/[macros,unittest]
import named_directives_lib

func compute(base,width:int,extra=1):int = base*width+extra
macro measure(base,body:untyped):untyped =
  directiveCall(bindSym"compute",body,["width"],["extra"],base)

suite "Typed command blocks":
  test "source order and default arguments":
    let x=measure 4:
      extra 2
      width 1+2
    let y=measure 4:
      width 3
    check x==14 and y==13
  test "missing, repeated, unknown and ill-typed arguments":
    check not compiles(block:
      discard measure 2:
        extra 3)
    check not compiles(block:
      discard measure 2:
        width 4
        wi_dth 5)
    check not compiles(block:
      discard measure 2:
        width 4
        typo 1)
    check not compiles(block:
      discard measure 2:
        width "wide")
    check not compiles(block:
      discard measure 2:
        width 4,5)
