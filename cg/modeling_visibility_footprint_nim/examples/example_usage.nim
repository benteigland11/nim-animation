import visibility_footprint_lib

let samples = visibleFootprint(2,2,[1'u32,1,2,2],[2'f32,2,1,1],0.5,0.25,1,2,0.01)
echo samples.count, " visible taps, coverage ", samples.coverage
