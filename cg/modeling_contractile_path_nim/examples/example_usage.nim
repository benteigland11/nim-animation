import contractile_path_lib
let curve=[[0'f32,0,0],[0'f32,0.12,0.03],[0'f32,0.28,0]]
let fibre=contract(curve,pathLength(curve),0.022,0.65)
echo fibre
