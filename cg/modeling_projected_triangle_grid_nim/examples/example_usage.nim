import projected_triangle_grid_lib
let vertices = [[0'f32,0,0],[2'f32,0,0],[0'f32,2,1]]
var grid = projectedGrid[int,8,8]([0'f32,0],0.5)
grid.insert(vertices[0],vertices[1],vertices[2],0)
doAssert grid.candidates(0.25,0.25) == @[0]
doAssert grid.candidates(3,3).len == 0
