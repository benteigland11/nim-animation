import surface_wave_lib

var basin = waveGrid(81,61,-4,-3,0.1,1,0.01)
for frame in 0..99:
  basin.press(-2+0.04*frame.float32,0,0.75,0.32,0,0.11,3)
  basin.step()
echo basin.sample(0,0)
