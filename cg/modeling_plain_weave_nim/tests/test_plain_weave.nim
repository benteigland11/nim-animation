import std/[unittest,math]
import plain_weave_lib

suite "Plain weave":
  let w=plainWeave(0.7,0.55)
  test "alternating crossings wrap at negative coordinates":
    check w.coverage(0,0,0,0).warp==1
    check w.coverage(0,1,0,0).weft==1
    check w.coverage(-1,0,0,0,true).warp==1
    check w.coverage(-0.5,1.5,0,0).gap==1
    check w.coverage(1.9,2,0,0).warp==1
  test "unresolved repeats preserve dye and open area":
    for n in [2'f32,8,10000]:
      let c=w.coverage(-0.8,0.16,n,2*n)
      check abs(c.gap-0.135)<1e-6
      check abs(c.overlap-0.385)<1e-6
      check abs(c.warp-0.5075)<1e-6
      check abs(c.warp+c.weft+c.gap-1)<1e-6
  test "compare partial boxes to independent midpoint counts":
    for (x,y,dx,dy) in [(-1.558,1.97,1.381,0.63),(0.21,-0.98,4.78,1.35),(0.296,0.214,0.21,0.38)]:
      for back in [false,true]:
        let c=w.coverage(x.float32,y.float32,dx.float32,dy.float32,back)
        const n=500
        var counts:array[4,int]
        for i in 0..<n:
          for j in 0..<n:
            let u=x+dx*((i.float64+0.5)/n-0.5)
            let v=y+dy*((j.float64+0.5)/n-0.5)
            let a=abs(u-round(u))<0.35
            let b=abs(v-round(v))<0.275
            if a and b:inc counts[3]
            if a and (not b or (((int(round(u))+int(round(v))) mod 2==0) xor back)):inc counts[0]
            elif b:inc counts[1]
            else:inc counts[2]
        for i,v in [c.warp,c.weft,c.gap,c.overlap]:
          check abs(v-counts[i].float64/(n*n))<0.005
  test "empty, solid, and invalid":
    check plainWeave(0,0).coverage(0,0,1,1).gap==1
    check plainWeave(1,1).coverage(0,0,1,1).overlap==1
    expect ValueError:discard plainWeave(NaN,0.4)
    expect ValueError:discard w.coverage(0,1,0,-1)
