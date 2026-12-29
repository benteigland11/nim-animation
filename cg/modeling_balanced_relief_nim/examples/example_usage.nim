import balanced_relief_lib
let heights = balancedRelief([1'f32,2,1],[0'f32,1,0],[1'f32,0,1],0.25)
for i,z in heights: echo "vertex ",i," normal offset ",z
