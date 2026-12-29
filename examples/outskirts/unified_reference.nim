## Sample post-motor joint positions on the 120 Hz tissue clock.
import std/[math,strutils]
import sculpt/recovery
import ./arm_pass, ./principals, ./regain, ./steady, ./passage

func pitchOf(v:Vec3):float32=radToDeg(arctan2(v[2],-v[1]))
func turnOf(v:Vec3):float32=radToDeg(arctan2(-v[2],v[0]))

when isMainModule:
  let take=armPass(edrinVale)
  let actor=steadyActor(edrinVale,take,frameCount=durationFrames).free
  echo "time,phase,side,upper,elbow,spread,wrist,thigh,knee,shoulders,pelvis,sy,sz,ey,ez,wy,wz,hy,hz,ky,kz,ay,az"
  for k in 0..durationFrames*5:
    let t=Tick(k*400)
    let pose=actor.sampleHuman(t)
    let f=take.balanceAt(t)
    let arms=pose.bones.arm
    let legs=pose.beat.gait.legs
    for i,leg in legs:
      let u=arms[i][1]-arms[i][0]
      let v=arms[i][2]-arms[i][1]
      let thigh=pitchOf(leg.knee-leg.hip)
      let measures=[pitchOf(u),pitchOf(v)-pitchOf(u),radToDeg(arcsin((2*i-1).float32*unit(u)[0])),
        100*(u[2]+v[2])/(length(u)+length(v)),thigh,thigh-pitchOf(leg.ankle-leg.knee),
        turnOf(arms[1][0]-arms[0][0]),turnOf(legs[1].hip-legs[0].hip)]
      var row= @[$(k/120),$f.stridePhase,$i]
      for value in measures:row.add $value
      for joint in [arms[i][0],arms[i][1],arms[i][2],leg.hip,leg.knee,leg.ankle]:
        row.add $(joint[1]*1000)
        row.add $(joint[2]*1000)
      echo row.join(",")
