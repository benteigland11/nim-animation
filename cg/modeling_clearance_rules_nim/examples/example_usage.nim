import clearance_rules_lib
const motion = [guardPairs(["shutter*"], joints = ["shaft"]),
                guardPairs(["shaft"], ["stop"], fromSec = 0.3)]
motion.validateRoster(["shutter1", "shaft", "stop"])
doAssert motion.needsCheck("shutter1", "stop", 0)
doAssert not motion.needsCheck("shutter1", "shaft", 0)
doAssert motion.needsCheck("stop", "shaft", 0.3)
for window in motion.activeWindows("shaft","stop",0,1):
  doAssert window.first==0.3'f32 and window.last==1
