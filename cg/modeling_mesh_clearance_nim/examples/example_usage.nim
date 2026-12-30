import mesh_clearance_lib

let plate = [[0'f32,0,0],[4'f32,0,0],[0'f32,0,4]]
let flap = [[1'f32,0.5,1],[2'f32,2,1],[1'f32,2,2]]
let faces = [[0'i32,1,2]]
let gap = meshClearance(plate,faces,flap,faces)
doAssert gap.distance == 0.5
echo gap
echo nearestWeights(flap[0],plate[0],plate[1],plate[2])
echo closePairs(@plate & @flap, [[0'i32,1,2],[3'i32,4,5]], 0.5)
let stock = contactSurface(plate,faces)
let panel = contactSurface(flap,faces)
var witness: Clearance
doAssert not stock.firstContact(panel,0.1,witness)
doAssert stock.firstContact(panel,0.5,witness)
# A thin sheet traverses a fixed plate between two clear poses.
var above,below=plate
for v in above.mitems:v[1]=1
for v in below.mitems:v[1]= -1
var hit:SweepHit
doAssert sweepContact(sweptSurface(above,below,faces),sweptSurface(plate,plate,faces),0,hit)
doAssert hit.witnessed and hit.sample==0.5
