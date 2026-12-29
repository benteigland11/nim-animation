import rolling_spheres_lib
var bodies = [sphereBody([0.0,0.24,0.0],0.05,0.13,[0.4,0.0,0.0])]
let surface = Response(gravity:9.81,friction:0.4,rebound:0.35,rollDrag:0.18,sleepSpeed:0.02)
for i in 1..2400:
  for c in advance(bodies,1/2400,surface):
    echo i," ",c.point," impulse ",c.impulse
