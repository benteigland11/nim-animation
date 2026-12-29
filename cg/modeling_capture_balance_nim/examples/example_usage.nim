import capture_balance_lib
let model=pendulum(0.9)
let pushed=PendulumState(velocity:[0.38,-0.04])
let pivot=pressure(model.capture(pushed),[-0.1,0.0],[0.1,0.0],[0.04,0.06])
echo model.evolve(pushed,pivot.point,0.1)
