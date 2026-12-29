import tetra_elasticity_lib
var nodes:array[4,Position]=[[0'f32,0,0],[0.01'f32,0,0],[0'f32,0.01,0],[0'f32,0,0.01]]
var solid=elasticSolid(nodes,[[0,1,2,3]],[true,true,true,false],1000,1200,50000)
nodes[3][2]=0.009
echo solid.project(nodes,1'f32/120,8)
let tip=solid.addParticle(0.0002)
solid.stitch(tip,3,2,0.25,35)
var predicted= @nodes
predicted.add [0.002'f32,0.0025,0.0075]
echo solid.project(predicted,1'f32/240,8)
echo predicted[tip], "  ", predicted[3]
