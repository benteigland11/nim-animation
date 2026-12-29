import sphere_contact_lib
let triangle=[[8'f32,0,0],[0'f32,11,0],[0'f32,0,9]]
for v in triangle:
  echo sphereContact(v,[0'f32,0,0],10).point
