import surface_roots_lib
for root in surfaceRoots([0.5'f32,1,0.25],6,42):
  echo root.triangle," ",root.weight
