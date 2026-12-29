import drainage_incision_lib
let basin = incise([4'f32,3,4,3,2,3,2,1,2],3,0.15)
echo basin.cells[7], " cells drain into the outlet"
echo basin.elevation
