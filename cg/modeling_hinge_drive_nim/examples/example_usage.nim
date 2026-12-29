import hinge_drive_lib
let gate=hingeDrive(0.14,3,1,-0.8,0.8)
var state:HingeState
for i in 1..600:state=gate.advanceHinge(state,0.45,0.01,-0.3)
doAssert abs(state.angle-0.35)<0.0001
echo state
