## The same pump stock serves wheel hubs, louvres and rescue hydraulics.
## Select a tooling density at compile time. The relative clocks run on
## the performance, so inverse playback also withdraws the equipment.
import sculpt/[powerpack,tambour]
import ./foundry
from ./banks import drawSeat
export powerpack

const
  rescueTools* = when defined(breakwaterMacro): powerSpec(13,44,16,12)
                 else: powerSpec(8,21,10,7)
let service* = buildPowerPack(rescueTools,powerFinishes(carbon,alloy,brass,dark,wine))

proc circuit*(a:var Sculpture,m:Mount,width,angle:float32) =
  a.valveBank(m,service,width,angle)
  # Straps support the cam at the ends of the distribution block.
  for s in [-1'f32,1]:
    let endAt=m.child("saddle" & $s,moveBy(0.451*s*width,0,0)*stretch(width,width,width))
    a.casework(endAt,shieldStock,joint,0,0.206,0.042,0.069,0.197,0.103,rx(14))
    a.dial(endAt,alloy,0,0.279,0.082,0.044,0.042,ry(90))
    a.stud(endAt,carbon,0,0.279,0.12,0.016)

proc panelPump*(a:var Sculpture,m:Mount,s,f,open:float32) =
  ## Four face plates rise on two guide rods to uncover the booster pump.
  let travel=phase(f-3*s,99,117)
  let drive=m.child("booster",moveBy(-s*0.178,0.14,0.136))
  a.pumpRotor(drive,service,0.511,s*(open*96+f*6.6))
  a.circuit(m.child("distributor",moveBy(s*0.278,0.132,0.137)*rz(-s*90)),0.54,s*(f*13+108*open))
  for q in [-1'f32,1]:
    a.beam(m,alloy,vec3(q*0.539,-0.17,0.239),vec3(q*0.539,0.497,0.239),0.021)
  for i in 0..3:
    let j=i.float32
    let lift=phase(f-2*s,88+3*j,96+3*j)
    let y=0.39-0.166*j+0.125*j*lift
    let seat=m.child("petal" & $i,moveBy(0,y+0.067*travel,0.26+j*0.042*lift)*rx(-13*lift))
    a.casework(seat,cowl,red,0,0,0,1.177,0.166,0.038)
    a.coolerCore(seat.child("inlet",moveBy(0,0,0.022)),service,0.803,0.092,0.019,
      pulse(f-3*j-2*s,92,109,163))
    for q in [-1'f32,1]:
      a.stud(seat,nickel,0.491*q,0,0.023,0.016)
      a.beam(m,joint,vec3(q*0.539,y+0.067*travel,0.239),vec3(q*0.539,y+0.067*travel,0.267+j*0.042*lift),0.026)

proc booster*(a:var Sculpture,chest:Mount,f,screen:float32) =
  # Twin high pressure intakes exposed behind the separating front windows.
  let rise=phase(f,92,131)
  for s in [-1'f32,1]:
    let intake=chest.child("intake" & $s,moveBy(0.251*s,0.555,0.86)*rz(18*s*rise))
    let load=pulse(f+3*s,119,151,190)
    a.casework(intake,shieldStock,carbon,0,0,0,0.475,0.476,0.165)
    a.pumpRotor(intake.child("flow",moveBy(0,0,0.096)),service,0.368,s*(screen*6+88*rise+26*load))
    for j in [-1'f32,1]:
      let rail=intake.child("coupling" & $j,moveBy(j*0.207,0,0.074))
      a.beam(rail,brass,vec3(0,-0.198,0),vec3(0,0.192,0),0.024)
      for y in [-0.165'f32,0.163]:
        a.dial(rail,alloy,0,y,0.018,0.038,0.041)
        a.stud(rail,carbon,0,y,0.039,0.019)
    for j in 0..2:
      let k=j.float32
      let open=phase(f+2*s,93+4*k,104+5*k)
      let gate=intake.child("gate" & $j,moveBy(0,0.136-0.126*k+open*0.065*k,0.19+k*0.03*open)*
        rx(64*open+13*load))
      a.casework(gate,cowl,if j==0:red else:joint,0,0,0,0.359,0.121,0.032)
      a.strip(gate,alloy,0,0.034,0.018,0.293,0.012,0.006)
      for q in [-1'f32,1]:
        a.beam(intake,joint,vec3(q*0.181,0.136-0.126*k+open*0.065*k,0.068),
          vec3(q*0.181,0.136-0.126*k+open*0.065*k,0.19+k*0.03*open),0.017)


const inletCover=stackGuide(6,0.828,0.006,0.002)

proc drawIntake*(a:var Sculpture,shell:Mount,f,s:float32) =
  ## The outer road glazing travels separately. Beneath the armored
  ## shutter, six smoked dust shields stack under the brow. Their lanes
  ## stay between the pump lip and the stationary wiper.
  a.panel(shell,dark,0,0,-0.053,0.764,1.009,0.102)
  for q in [-1'f32,1]:
    a.bar(shell,rubber,q*0.353,0,0.075,0.026,0.896,0.155)
    a.bar(shell,rubber,0,q*0.431,0.075,0.685,0.032,0.155)
  let local=f-3*s
  # Keep the impeller visible until the corresponding armor returns.
  let seat=drawSeat(s)
  let split=phase(local,188,194)-phase(f,seat,seat+2)
  let lift=phase(local,195,209)-phase(f,seat-9,seat-1)
  let header=shell.child("dustShield",moveBy(0,0.414,0.13))
  for i in 0..<inletCover.count:
    let pane=header.child("blade" & $i,inletCover.stackAt(i,split,lift))
    a.strip(pane,glass,0,0,0,0.676,inletCover.slatHeight,inletCover.gauge)
  # Integrate a ramp into the angle, avoiding a speed jump at release.
  let ramp=clamp(local-195,0'f32,18'f32)
  let spin=3.4*f+6.8*(ramp*ramp/36+max(0'f32,local-213))
  a.pumpRotor(shell.child("blower",moveBy(0,-0.058,0.011)),service,0.605,s*spin)
