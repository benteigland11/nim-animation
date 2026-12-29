import sculpt/wicker
proc weave(seed:uint32):Sculpture =
  result.basket(root(),metres(0.1),metres(0.13),metres(0.15),18,40,seed)
let a = weave(7)
let b = weave(7)
let c = weave(15)
doAssert a.pieces.len==1+18+40+1+2
var different = false
for i,p in a.pieces:
  p.mesh.validate()
  doAssert p.mesh.vertices == b.pieces[i].mesh.vertices
  doAssert p.finish.base == b.pieces[i].finish.base
  if p.finish.base != c.pieces[i].finish.base:different = true
  if string(p.id)=="/weft0":
    doAssert p.mesh.wrapU and p.mesh.wrapV
    doAssert p.mesh.triangles.len==40*8*8*2
doAssert different
var art:Sculpture
var caught = false
try: art.basket(root(),metres(0.1),metres(0.15),metres(0.1),stakes=43)
except ValueError:caught=true
doAssert caught and art.pieces.len==0
echo "PASS closed basket courses, deterministic finish variation and odd stake rejection"
