import std/unittest
import hinge_drive_lib
suite "Angular drive":
  let h=hingeDrive(0.01,2,0.1,-1,1)
  test "static deflection and torque balance":
    var s:HingeState
    for i in 1..2000:s=h.advanceHinge(s,0.4,0.002,-0.5)
    check abs(s.angle-0.15)<0.00001
    check abs(h.motorTorque(s,0.4)-0.5)<0.00001
  test "both hard stops arrest motion and release":
    for sign in [-1'f32,1]:
      let s=h.advanceHinge(HingeState(speed:sign*400),0,0.01)
      check s.angle==sign and s.speed==0
      check h.advanceHinge(s,0,0.01).speed*sign<0
  test "free constant torque":
    let free=hingeDrive(2,0,0,-1,1)
    check free.advanceHinge(HingeState(),0,0.1,5).speed==0.25
  test "invalid dimensions and step":
    expect ValueError:discard hingeDrive(0,1,1,0,1)
    expect ValueError:discard hingeDrive(1,1,-1,0,1)
    expect ValueError:discard hingeDrive(1,1,0,1,1)
    expect ValueError:discard h.advanceHinge(HingeState(),0,0)
    expect ValueError:discard h.advanceHinge(HingeState(),NaN,1)
