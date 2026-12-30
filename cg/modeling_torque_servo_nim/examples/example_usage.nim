## A 600 kg arm lifted by a servo that is too weak, then by one that is not.
import std/[math, strformat]
import ../src/torque_servo_lib

for torque in [6_000.0, 30_000.0]:
  let servo = Servo(torque: torque, speed: 4, rate: 10)
  const inertia = 800.0
  var angle, speed = 0.0
  for i in 0..<960*2:
    let push = servo.hingeImpulse(PI/2-angle, 0, speed, 1/inertia, 1, 1/960)
    speed += (push-600*9.81*1.1*cos(angle-PI/2+PI/2)/960)/inertia
    angle = max(0, angle+speed/960)
    if angle == 0: speed = max(speed, 0)
  echo &"{torque/1000:.0f} kNm raises the arm to {radToDeg(angle):.0f} degrees"
