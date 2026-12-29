import std/[math,unittest]
import crimped_tuft_lib

suite "Crimped tuft":
  test "straight, normalized root position, repeats":
    let t=tuft(96,10,0,0,0,12)
    let f=t.fibre(0.5)
    check f.len==13
    check f[0]==[5.0,0,0] and f[^1]==[5.0,96,0]
    check t.fibre(0.5)==f
  test "circular cantilever and rotated plane":
    let t=tuft(100,0,0,0,0,128)
    let x=t.fibre(bendXDeg=90)[^1]
    let z=t.fibre(bendZDeg= -90)[^1]
    check abs(x[0]-200/PI)<0.001
    check abs(x[1]-x[0])<1e-10 and abs(x[0]+z[2])<1e-10
    check x[2]==0 and z[0]==0
  test "crimp, rotation and flare preserve arc length":
    let t=tuft()
    for angle in [-156.0,0,64]:
      let f=t.fibre(0.82,81,70,1.2,angle,31)
      check abs(hypot(f[0][0],f[0][2])-9.84)<1e-9
      for i in 1..<f.len:
        var d=0.0
        for j in 0..2:d+=(f[i][j]-f[i-1][j])^2
        check abs(sqrt(d)-4.5)<1e-9
  test "reject invalid inputs and underresolved ripples":
    expect ValueError:discard tuft(length=NaN)
    expect ValueError:discard tuft(rootRadius= -1)
    expect ValueError:discard tuft(crimpCycles=7)
    expect ValueError:discard tuft().fibre(bendZDeg=Inf)
    expect ValueError:discard tuft().fibre(diskRadius=1.1)
    expect ValueError:discard tuft(crimpCycles=5).fibre(lengthScale=1.5)
    expect ValueError:discard default(Tuft).fibre()
