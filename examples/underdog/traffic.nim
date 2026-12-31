## Everybody else on the avenue. `-d:busy` fills it: drivers who see him in the road and
## brake, swerve, hit each other and get caught up in it. Without that it is the first cut,
## eight cars standing where the traffic left them.
## Traffic keeps right: heading 0 is up the avenue at x under 0, heading 180 comes down it.
import std/[math,os,strutils]
import sculpt/[compose,brawl,ragdoll,motorist]
export motorist
const busy* = defined(busy)

const stood=[(9.0'f32,-23.5'f32,184'f32,0),(-7.6,-19.0,-14,1),(6.4,-31.5,171,2),(-9.2,1.0,3,3),
  (9.0,46.0,182,4),(-6.4,-34.5,9,1),(-8.8,17.0,-4,0),(8.8,54.0,176,4)]
# Kerbs run along both sides beyond z 46 and -46, and along the west side of the junction from
# z 13.5 to 42.5 either way. Cars park against those and nowhere else, clear of the crossings
# at 48.5 and 70.5. The east side of the junction is open road. Lanes are centred on 1.9 and 5.5.
const kerb=11.08'f32
const pavements* = [(-28.98'f32,28'f32,35.54'f32,29'f32),(-28.98,-28,35.54,29),(42,59.5,61.8,26),(-42,59.5,61.8,26),(42,-59.5,61.8,26),(-42,-59.5,61.8,26)] ## x, z, width, length. 0.2 m high.
const parkZ=27.4'f32 ## The first one round the corner. The cab comes down on the pavement short of it.
const parkedUp=[(-1'f32,55.9'f32,Body.suv,2),(-1,114.7,Body.sedan,1),(1,55.6,Body.sedan,3),(1,62.0,Body.suv,1),
  (-1,-56.0,Body.sedan,3),(-1,-62.6,Body.suv,0),(1,-55.8,Body.sedan,2),(1,-62.4,Body.van,1),
  (-1,parkZ,Body.sedan,3),(-1,parkZ+6.6,Body.suv,1),
  (-1,102,Body.sedan,2),(-1,108.3,Body.sedan,0),(-1,121,Body.suv,3),(1,104,Body.sedan,1),(1,116,Body.suv,2),
  (-1,-102,Body.sedan,1),(-1,-114.5,Body.suv,2),(1,-103,Body.sedan,3),(1,-109.4,Body.sedan,4),(1,-122,Body.van,1)]
# Held at the lights on the cross street, two deep, with the best view in town, and parked
# along its kerbs. The opening camera comes down through x -30, z 12.
const waiting=[(-18.4'f32,3.4'f32,90'f32,Body.taxi,0),(-18.6,7.2,90,Body.suv,1),(-24.8,3.5,90,Body.sedan,2),(-25.6,7.1,90,Body.van,1),
  (-23.5,12.35,90,Body.sedan,1),(-24.6,-12.35,270,Body.sedan,0),(-31.0,-12.35,270,Body.sedan,2),
  (18.5,-3.4,270,Body.sedan,3),(18.7,-7.1,270,Body.taxi,0)]

let runs=getEnv("RUNS","5.4").parseFloat.float32 ## When the van goes for the gap, and how fast.
let vanSpeed=getEnv("VAN","12").parseFloat.float32
let vanTo=getEnv("VANTO","-5.8").parseFloat.float32
let suvAt=(let q=getEnv("SUV","4.0,35.9").split(',');[q[0].parseFloat.float32,q[1].parseFloat.float32])

# Who leans on the horn, from when to when. The last one is jammed on by what lands on it.
const horns* = [("runaway",0.75'f32,1.45'f32,false),("third",2.7,3.25,false),("third",3.4,3.6,false),("fourth",4.15,5.7,false),("fifth",5.2,5.45,false),
  ("cab",4.35,5.95,false),("van",7.2,7.5,false),("van",14.95,15.98,false),("carrier",13.7,15.05,false),("latecomer",16.7,17.9,false),("carrier",21.9,25.6,true)]

when not busy:
  const stoodCars*:array[stood.len,tuple[name:string,paint:int]] = block:
    ## What the finishing passes draw.
    var q:array[stood.len,tuple[name:string,paint:int]]
    for i,c in stood:q[i]=("car." & $i,c[3])
    q

proc avenueTraffic*(dir:string,keep=false):Street =
  when not busy:
    for i,q in stood:
      var c=stands("car." & $i,Body.sedan,q[0],q[1],q[2],q[3])
      result.cars.add c
  else:
    for i,q in parkedUp: # Square to the kerb, a hand's breadth off it.
      result.cars.add stands("parked." & $i,q[2],q[0]*(kerb-0.25'f32-q[2].outside[0]/2),q[1],(if q[0]<0:0'f32 else:180),q[3])
    for i,q in waiting:result.cars.add stands("waiting." & $i,q[3],q[0],q[1],q[2],q[4])
    # One stops for him. The one behind is looking at him and not at the brake lights.
    var first=pullsUp("silver",Body.sedan,dir,0,vec3(-4.6,0,-48),0,17,vec3(-4.8,0,-19.5),4,sees=0.2,paint=1,keep=keep)
    var second=pullsUp("follower",Body.suv,dir,0,vec3(-4.5,0,-63),0,18.5,vec3(-4.2,0,-14.5),-6,sees=0.5,paint=2,keep=keep)
    let hit=second.meet(first,0.3,5)
    if hit>=5:raise newException(ValueError,"They never touch")
    var p=ragdollPlan(4)
    for c in [first,second]:p.enters(c,c.at(hit),c.speed(hit))
    let crash=p.bake(dir/"bump",keep=keep)
    echo "  the follower hits the silver one at ",hit," doing ",length(second.speed(hit))," against ",length(first.speed(hit))
    first.given(crash,hit)
    second.given(crash,hit)
    result.cars.add first
    result.cars.add second
    # Everybody behind them, stuck.
    result.cars.add pullsUp("third",Body.taxi,dir,1.2,vec3(-1.9,0,-66),0,14,vec3(-1.9,0,-24.5),1,sees=0.5,paint=0,keep=keep)
    result.cars.add pullsUp("fourth",Body.sedan,dir,2.6,vec3(-5.5,0,-78),0,14,vec3(-5.4,0,-29.5),0,sees=0.7,hard=0.7,paint=0,keep=keep)
    result.cars.add pullsUp("fifth",Body.van,dir,3.6,vec3(-1.9,0,-84),0,12.5,vec3(-1.9,0,-33.5),0,sees=0.7,hard=0.6,paint=1,keep=keep)
    # These two got by.
    result.cars.add drivesOn("runaway",Body.sedan,dir,0,vec3(-7.6,0,-21),0,15,[(0'f32,vec3(-7.8,0,20)),(1.0,vec3(-5.5,0,70)),(3.0,vec3(-5.5,0,190))],seconds=7,paint=3,throttle=0.5,keep=keep)
    result.cars.add drivesOn("leaving",Body.sedan,dir,0,vec3(5.4,0,-14),180,11,[(0'f32,vec3(5.5,0,-60)),(2.0,vec3(5.5,0,-200))],seconds=7,paint=0,throttle=0.6,keep=keep)
    # The cab comes round the small one and finds the big one coming the other way.
    result.cars.add pullsUp("cab",Body.taxi,dir,1.85,vec3(5.2,0,63),180,13.5,vec3(-0.4,0,19.9),182,sees=1.5,past=3,hard=0.6,paint=0,keep=keep)
    # Stops for the hammering, and has eighteen tonnes go over the roof.
    result.cars.add pullsUp("carrier",Body.suv,dir,11.2,vec3(2.1,0,72),180,16,vec3(suvAt[0],0,suvAt[1]),(if suvAt[0]>3.5:174 else:180),sees=0.9,hard=0.85,paint=4,keep=keep)
    # Makes a run for it past the two of them, and has the small one come down on its tail.
    result.cars.add drivesOn("van",Body.van,dir,runs,vec3(-5.5,0,-76),0,vanSpeed,[(0'f32,vec3(-5.5,0,-40)),(1.8,vec3(-13.0,0,-33)),(3.6,vec3(-9.8,0,-4)),(5.2,vec3(-7.6,0,24)),(7.7,vec3(vanTo,0,54)),(10.2,vec3(-4.6,0,90))],seconds=14,paint=1,throttle=0.05,keep=keep)
    # Follows him through, and there it is in front of him.
    result.cars.add pullsUp("latecomer",Body.sedan,dir,9.6,vec3(-5.5,0,-76),0,17,vec3(-6.4,0,39.5),-6,sees=6.0,seconds=12,paint=2,keep=keep,
      by=[(0'f32,vec3(-5.5,0,-40)),(1.25,vec3(-13.0,0,-33)),(2.55,vec3(-9.8,0,-4)),(3.8,vec3(-7.0,0,24))])
