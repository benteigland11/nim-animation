import actuator_cascade_lib

const slides = actuatorCascade(0, 1, 0.6, [1'f32, 2, 1])
for slide in slides:
  echo "Seat at ", slide.seat, " s. Extension at half time: ", 50 * slide.travelAt(0.5), " mm"
