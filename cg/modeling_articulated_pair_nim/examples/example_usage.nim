import articulated_pair_lib
let linkage=rods([0.32,0.25],[1.7,1.2])
let angles=[0.2,0.5]
let system=linkage.equations(angles,[0.0,0.0])
echo linkage.tip(angles),system.acceleration(linkage.tipMoment(angles,[1.0,0.0]))
