import coiled_filament_lib
var tip: array[3,float32]
for step in coilSteps(40,0.5,3,0,36):
  for i in 0..2: tip[i] += step[i]
echo "Endpoint of a 40 mm filament in mm ", tip
doAssert abs(tip[2]-20) < 0.0001
