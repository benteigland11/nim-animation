import stopped_pendulum_lib
let body = Pendulum(arm:0.25,mass:0.05,limit:0.24,restitution:0.32,gravity:9.81)
func force(t:float64,s:Swing):float64 = (if t < 0.2: 0.3 else: 0.0)
let motion = body.integrateStops(48000,48000,force)
doAssert motion.strikes.len > 0
echo motion.strikes[0]
