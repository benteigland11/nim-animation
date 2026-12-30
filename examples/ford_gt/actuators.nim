## Nested lock rows on the moving automotive mounts. Each bank has its own
## drive speed, release order and seat cue on the same continuous race clock.
import sculpt/[compose,socketrail]
from ./heatshield import vents
import ./[timing,circuit,pressure]
from ../breakwater/foundry import bar,strip,dial,casework,shieldStock,cowl,
  fairing,nickel,brass,joint,alloy,carbon,rx,ry,rz
from ./coachwork import lacquer

import ./transmission
from ./forge import spur,blade,spar,mill,steel,iron,burnt,scaleMail

proc radiator*(a:var Sculpture,nose:Mount,t:float32) =
  if t<2.62:return
  let m=nose.child("ford_gt_nose",moveBy(0,0,0))
  let load=pressureAt(t)
  for s in [-1'f32,1]:
    for i in 0..7:
      let j=i.float32
      let open=gate.opening(i,seconds(t-0.096*s))
      let vent=load[i mod 6]
      let close=phase(t,5.56+0.062*j,grilleSeat+grilleStagger*j)
      let catch=phase(t,2.62+0.04*j,2.91+0.063*j)
      let blade=m.child("shutter" & $i & $s,
        moveBy(s*(0.024+0.048*j),0.26,2.26-0.046*(1-catch)+0.016*vent)*
        ry(s*(87-64*open-51*vent-55*close+43*cooling(t,0.056*j+0.08*s))))
      a.bar(blade,carbon,0,0,0,0.038,0.145,0.012)
      a.strip(blade,alloy,s*0.009,-0.012,0.007,0.005,0.094,0.004)
      a.strip(blade,alloy,-s*0.016,0,0.007,0.006,0.137,0.004)
      a.bar(blade,if i<2:lacquer else:alloy,0,0.051,0.008,0.03,0.026,0.005)

      # Opposed metering shoes run in the two sides of the shutter.
      for k in 0..1:
        let sign=2*k.float32-1
        let u=meters[i].opening(k,seconds(t-0.096*s))
        let trim=cooling(t,0.047*j+0.18*sign+0.19*s)
        let shoe=blade.child("meter" & $k,
          moveBy(0,sign*(0.021+0.034*u+0.016*trim),0.014))
        a.casework(shoe,spar,if k==0:steel else:burnt,0,0,0,0.028,0.032,0.006)
        a.strip(shoe,nickel,0,sign*0.006,0.004,0.022,0.004,0.002)
        a.dial(shoe,iron,0,-sign*0.005,0.004,0.005,0.003)

proc wingBank*(a:var Sculpture,door:Mount,s,t:float32) =
  if t<2.39:return
  let lift=phase(t,2.39,2.78)
  let root=door.child("extractor",moveBy(s*(0.795+0.129*lift),0.475,0.092)*ry(90*s))
  a.casework(root,cowl,carbon,0,0,0,1.07,0.184,0.048)
  for i in 0..6:
    let j=i.float32
    let local=seconds(t-finOffset*s)
    let v=fins.opening(i,local)
    let flare=rearm.opening(6-i,local)
    let u=phase(t,2.63+0.046*j,2.88+0.071*j)
    let fin=root.child("fin" & $i,moveBy((j-3)*0.145,0.081,0.036+0.052*flare)*
      rx(-6-33*u-58*v-37*flare))
    a.casework(fin,fairing,if i mod 3==0:joint else:lacquer,0,-0.091,0,0.131,0.242,0.05)
    a.bar(fin,nickel,0,-0.184,0.023,0.111,0.016,0.012)
    a.vents(fin,moveBy(0,-0.106,0.025),0.096,0.113,0.017,t,2.56+0.086*j+0.05*s,i+7*ord(s>0),true)
    a.dial(fin,brass,0,0,0,0.032,0.139,ry(90))

    # Three telescoping feathers per extractor. The forward stage runs
    # during the flip. The distal stage catches a second load on landing.
    for k in 0..2:
      let lane=k.float32-1
      let run=quills[i].opening(k,local)
      let kick=wingTips[6-i].opening(k,local)
      let feather=fin.child("quill" & $k,moveBy(0.041*lane,
        -0.123-(0.096-0.018*abs(lane))*run-0.041*kick,-0.033))
      a.casework(feather,spar,steel,0,0,0,0.038,0.167,0.014)
      a.strip(feather,carbon,0,0,-0.008,0.021,0.132,0.003)
      a.dial(feather,mill,0,0,-0.011,0.004,0.108,rx(90))
      let point=feather.child("flightTip" & $k,moveBy(0,
        -0.041-0.065*kick-0.028*run,-0.021)*rx(19*kick))
      a.casework(point,blade,if k==1:scaleMail else:iron,0,0,0,0.036,0.111,0.012)
      a.strip(point,mill,0,-0.012,-0.007,0.012,0.052,0.003)
      a.dial(point,burnt,0,0.031,-0.008,0.009,0.006)

proc hubLocks*(a:var Sculpture,hub:Mount,s,width,t:float32,rear:bool) =
  if t<2.39:return
  let start=if rear:2.76'f32 else:2.61'f32
  let time=t-start-0.052*s
  let index=phase(time,0,0.87)
  let lock=phase(time,1.12,1.68)
  let clock=hub.child("indexer",moveBy(s*(width/2+0.028-0.083*(1-phase(t,2.39,2.69))),0,0)*ry(90*s)*
    rz(s*(138*index-79*lock+27*squat(t))))
  a.dial(clock,carbon,0,0,0,0.095,0.033)
  a.dial(clock,brass,0,0,0.018,0.069,0.018)
  a.dial(clock,joint,0,0,0.031,0.045,0.019)
  let load=pressureAt(t)
  for i in 0..9:
    let rank=(i*3) mod 10
    let rise=collets.outward[rank]
    let fall=collets.inward[rank]
    let shoe=phase(time,rise.release,rise.seat)
    let snap=phase(time,fall.release,fall.seat)
    let recoil=load[i mod 6]
    let radius=0.103+0.082*shoe-0.027*snap+0.033*recoil
    let petal=clock.child("petal" & $i,rz(36*i.float32)*moveBy(0,radius,0.002)*
      rz(s*(7+22*shoe-17*snap+15*recoil)))
    a.casework(petal,shieldStock,if i mod 2==0:lacquer else:joint,0,0,0,0.054,0.112,0.034)
    a.strip(petal,nickel,0,0.036,0.017,0.044,0.018,0.006)
    a.dial(petal,brass,0,-0.027,0.018,0.011,0.01)
    a.vents(petal,moveBy(0,0,-0.017)*ry(180),0.042,0.082,0.012,t,start+0.043*rank.float32+0.064*s,rank+10*ord(rear)+20*ord(s>0))

    # A sliding keeper on the shoe with a pair of opposed travel dogs.
    # Separate runs in local Y keep the slot inside the stamped petal.
    let slide=jaws[rank].opening(0,seconds(time))
    let keeper=petal.child("keeper0",moveBy(0,-0.009+0.026*slide,0.023))
    a.casework(keeper,spur,burnt,0,0,0,0.017,0.043,0.012)
    a.dial(keeper,mill,0,0,0.008,0.005,0.007)
    for k in 0..1:
      let sign=k.float32*2-1
      let u=jaws[rank].opening(k+1,seconds(time))
      let dog=petal.child("pawl" & $k,moveBy(sign*0.017,
        -0.009+0.031*u+0.008*recoil,0.022))
      a.casework(dog,spar,steel,0,0,0,0.013,0.048,0.01)
      a.strip(dog,carbon,0,-0.003,0.006,0.005,0.024,0.003)
      a.dial(dog,nickel,0,0.014,0.006,0.004,0.004)

proc spine*(a:var Sculpture,tub:Mount,t:float32) =
  if t<2.83:return
  let m=tub.child("ford_gt_cockpit",moveBy(0,0.515,-0.553)*ry(180))
  a.dial(m,joint,0,0,0,0.213,0.064)
  a.dial(m,brass,0,0,0.035,0.176,0.023)
  a.dial(m,carbon,0,0,0.049,0.148,0.024)
  for i in 0..11:
    let u=phase(t,clutch[i].release,clutch[i].seat)
    let key=m.child("clutch" & $i,rz(30*i.float32+125*phase(t,2.88,4.34))*
      moveBy(0,0.083+0.043*u,0.074)*rz(22+26*u))
    a.bar(key,alloy,0,0,0,0.031,0.078,0.021)
  for s in [-1'f32,1]:
    for i in 0..5:
      let j=i.float32
      let u=fins.opening(i,seconds(t-0.46-s*0.059))
      let key=m.child("spine" & $i & $s,moveBy(s*0.39,0.197-0.08*j,0.042+0.086*u)*
        rx(12+53*u))
      a.casework(key,fairing,if i mod 2==0:lacquer else:joint,0,0,0,0.339,0.064,0.053)
      a.strip(key,nickel,0,0.019,0.027,0.24,0.008,0.009)
      a.vents(key,moveBy(0,0,-0.027)*ry(180),0.269,0.049,0.012,t,3.11+0.085*j+0.08*s,19+i+6*ord(s>0),true)

      # A second row of smaller fins exhausts along the back as the
      # larger doors turn. The rails remain on the rotating panel.
      for k in 0..2:
        let u=quills[i].opening(k,seconds(t-0.46-s*0.059))
        let vane=key.child("scute" & $k,moveBy(s*(k.float32-1)*0.099,
          -0.008,0.034+0.023*u)*rx(29*u))
        a.casework(vane,spur,if k==1:burnt else:steel,0,0,0,0.092,0.031,0.012)
        a.strip(vane,mill,0,0,0.007,0.054,0.005,0.002)
