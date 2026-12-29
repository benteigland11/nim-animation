import sliding_loads_lib

var lane = slideLane([Slider(x: -0.15,mass:1,radius:0.06,speed:1),
                      Slider(x:0.1,mass:2,radius:0.08)],0.5)
for i in 1..1000:
  for contact in lane.advanceSlide(0.001,0):
    echo i, " ms ", contact
