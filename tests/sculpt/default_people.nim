## Default people: skin with detail, believable eye colours, a face each.
import std/[math,sets]
import sculpt/[stagecast,casting]

func lab(c:Vec3):Vec3 =
  ## CIELAB under D65, from linear sRGB.
  let x=(0.4124'f32*c[0]+0.3576'f32*c[1]+0.1805'f32*c[2])/0.9505'f32
  let y=0.2126'f32*c[0]+0.7152'f32*c[1]+0.0722'f32*c[2]
  let z=(0.0193'f32*c[0]+0.1192'f32*c[1]+0.9505'f32*c[2])/1.089'f32
  func f(v:float32):float32 = (if v>0.008856:pow(v,1/3'f32) else:7.787'f32*v+16'f32/116)
  vec3(116*f(y)-16,500*(f(x)-f(y)),200*(f(y)-f(z)))

# Xiao et al. 2017, 960 faces: a* 10.5 to 11.8, b* 14.2 to 17.7, within 2 SD.
for tone in [0.4'f32,0.5,0.6,0.8,1]:
  let c=defaultSkinAlbedo(tone).lab
  doAssert c[1] in 8'f32..14'f32 and c[2] in 12'f32..20'f32,"tone " & $tone & " is " & $c
doAssert defaultSkinAlbedo(0)[1]<defaultSkinAlbedo(0.5)[1] and defaultSkinAlbedo(0.5)[1]<defaultSkinAlbedo(1)[1]
echo "PASS skin colour stays inside the measured range"

func isBrown(c:Vec3):bool = c[0]>c[1]*1.35'f32 and c[1]>c[2]*1.5'f32
var pale,dark:int
for seed in 1'u32..400:
  if not defaultIris(seed,0.95).isBrown:inc pale
  if not defaultIris(seed,0.45).isBrown:inc dark
echo "eyes that are not brown: ",pale div 4,"% of fair people, ",dark div 4,"% of others"
doAssert dark==0 and pale in 140..320
echo "PASS light eyes only come with fair skin"

var faces:HashSet[uint32]
for name in ["maya","theo","ana","lee"]:
  let person=defaultCastFace(name,hairCount=400)
  faces.incl person.role.identityKey
  doAssert defaultCastFace(name,hairCount=400).role.identityKey==person.role.identityKey
doAssert faces.len==4
let a=defaultCastFace("sam",hairCount=400,face=woman)
let b=defaultCastFace("sam",hairCount=400,face=man)
doAssert a.role.identityKey!=b.role.identityKey
for person in [a,b]:
  var art=Sculpture()
  art.addCastHead(root(),person,expression(),worldPoint(0,0,3))
  var layered=false
  for piece in art.pieces:
    if piece.finish.shader!=nil and piece.finish.dermis!=nil:layered=true
  doAssert layered,"the face is one flat colour"
echo "PASS every name has its own face, and you can choose whose"
