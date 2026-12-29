import std/[math,unittest]
import stride_entry_lib
const feet=[[-0.11,0.1],[0.09,0.12]]
func at(t:float64):EntryFrame=strideEntry(feet,0,0.5,0.12,0.51,t,[min(t,1.0),0.0])
suite "Stride registration":
  test "pin and release independently":
    let e=at(0)
    check abs(e.origin[1]+e.rootOffset-0.12)<1e-9
    check abs(e.correction[0][1]-0.48)<1e-9
    check abs(e.correction[1][0]-0.04)<1e-9
    check at(1).correction[0]==[0.0,0.0]
    check at(1).correction[1]==e.correction[1]
    check at(1).rootOffset==0
  test "smooth velocity":
    func z(t:float64):float64=0.5*t+at(t).rootOffset
    let h=1e-5
    check abs((z(h)-z(0))/h)<1e-7
    check abs((z(1)-z(1-h))/h-0.5)<1e-7
    for n in 1..100:check z(n/100)>=z((n-1)/100)
  test "mirror, translate and reject invalid inputs":
    let b=strideEntry([[1.91,0.12],[2.11,0.1]],1,0.5,0.12,0.51,0,[0.0,0])
    check abs(b.correction[1][0]+at(0).correction[0][0])<1e-9
    check b.correction[1][1]==at(0).correction[0][1]
    expect ValueError:discard at(-1)
    expect ValueError:discard strideEntry(feet,2,0.5,0.12,0.51,0,[0.0,0])
    expect ValueError:discard strideEntry(feet,0,0.5,0.12,0.51,0,[NaN,0])
