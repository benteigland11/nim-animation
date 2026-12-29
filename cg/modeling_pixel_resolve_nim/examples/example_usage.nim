import pixel_resolve_lib

var pixels = newSeq[array[4,float32]](4)
pixels[0] = [4'f32, 2, 1, 1]
var ids = @[0'u32, 1, 0, 1]
var z = @[0'f32, 4, 0, 2]
resolve2x(2, 2, pixels, ids, z)
echo pixels[0], " label ", ids[0], " depth ", z[0]
