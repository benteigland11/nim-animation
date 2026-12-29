## Character-local landmarks in metres. Curves run from centre to outer
## corner. The fit owns no mesh and is immutable after casting.
import std/math
import ./forms
export forms

type
  FaceAnchors* = object
    landmarks*:array[2,array[33,int]]
    upper*,lower*:array[2,array[9,int]]
    maturity*:float32
  FaceSide* = object
    eye*,cheek*,highCheek*,lowCheek*,temple*,jaw*,wing*,fold*:Vec3
    upper*,lower*:array[9,Vec3]
    seam*,top*,bottom*:array[6,Vec3]
    fullness*,mobility*:float32
  FaceAnatomy* = object
    side*:array[2,FaceSide]  ## Negative X first.
    nose*,chin*,mouth*:Vec3
    maturity*:float32
  LipSection* = object
    centre*,top*,bottom*,depth*,extent*:float32

func fitAnatomy*[T:Vec3|Point[Local]](points:openArray[T],eyes:array[2,Vec3],
                 anchors:FaceAnchors):ref FaceAnatomy =
  ## Called once for each new rest shape, never on an animated mesh.
  if not (anchors.maturity>=0 and anchors.maturity<=1):
    raise newException(ValueError,"Expected maturity in 0..1")
  new result
  result.maturity=anchors.maturity
  template read(k:int):Vec3 =
    block:
      let index=k
      if index notin 0..<points.len:
        raise newException(ValueError,"Invalid facial landmark")
      let v=when T is Vec3:points[index] else:points[index].rawVec3
      if not isFinite(v):raise newException(ValueError,"Non-finite facial landmark")
      v
  for i,s in result.side.mpairs:
    let row=anchors.landmarks[i]
    if not isFinite(eyes[i]):raise newException(ValueError,"Invalid eye pivot")
    s.eye=eyes[i]
    for j in 0..8:
      s.upper[j]=read(anchors.upper[i][j])
      s.lower[j]=read(anchors.lower[i][j])
    for j in 0..5:
      s.seam[j]=(read(row[j])+read(row[j+6]))*0.5
      s.top[j]=read(row[j+12])
      s.bottom[j]=read(row[j+18])
    let sign=2*i.float32-1
    if sign*(s.seam[5][0]-s.seam[0][0])<0.005 or
        sign*(s.upper[8][0]-s.upper[0][0])<0.004:
      raise newException(ValueError,"Missing or reversed facial contours")
    s.cheek=read(row[24])
    s.highCheek=read(row[25])
    s.lowCheek=read(row[26])
    s.temple=read(row[27])
    s.jaw=read(row[28])
    s.wing=read(row[29])
    s.fold=read(row[30])
    # Local projection relative to the cheekbone, outer plane and lower
    # pad is a sculpting proxy for fullness, not measured fat thickness.
    # A hollow-cheek morph can act entirely in X. Include the taper
    # between the outer cheekbone and the lower facial plane.
    let taper=abs(s.jaw[0])-0.94*abs(s.temple[0])
    let relief=s.cheek[2]-(s.highCheek[2]+s.lowCheek[2]+s.temple[2])/3+0.28*taper
    s.fullness=clamp((relief+0.001)/0.011,0'f32,1'f32)
    s.mobility=0.78+0.35*s.fullness+0.18*anchors.maturity
  result.mouth=result.side[0].seam[0]
  result.nose=read(anchors.landmarks[0][31])
  result.chin=read(anchors.landmarks[0][32])

func section[N:static int](line:array[N,Vec3],x:float32):Vec3 =
  let sign=if line[^1][0]<line[0][0]: -1'f32 else:1'f32
  for k in 1..<N:
    let b=line[k]
    if (b[0]-x)*sign>=0:
      let a=line[k-1]
      return a+(b-a)*clamp((x-a[0])*sign/max(0.00001'f32,(b[0]-a[0])*sign),0'f32,1'f32)
  line[^1]

func lipSection*(s:FaceSide,x:float32):LipSection =
  let p=s.seam.section(x)
  LipSection(centre:p[1],depth:p[2],top:s.top.section(x)[1],
    bottom:s.bottom.section(x)[1],extent:abs(x-s.seam[0][0])/max(0.005'f32,abs(s.seam[5][0]-s.seam[0][0])))

func lidSection*(s:FaceSide,x:float32):tuple[upper,lower:float32] =
  (s.upper.section(x)[1],s.lower.section(x)[1])

func lipSpace*(fit:FaceAnatomy,q:Vec3):Vec3 =
  ## Map the existing motion kernel to this mouth. Both contact surfaces
  ## use the same vertical translation, even on a sloping lip seam.
  let s=fit.side[ord(q[0]>fit.mouth[0])]
  let line=s.lipSection(q[0])
  let x=(if q[0]>fit.mouth[0]:1'f32 else: -1'f32)*line.extent
  vec3(0.022*x,q[1]-line.centre,q[2]-line.depth)

func smileFold*(side:FaceSide,y:float32):tuple[x,extent:float32] =
  ## From the nasal wing through the cheek to just outside the lip corner.
  ## Return unsigned lateral distance and unclamped progress along the arc.
  result.extent=(side.wing[1]-y)/max(0.008'f32,side.wing[1]-side.seam[5][1]+0.006)
  let u=clamp(result.extent,0'f32,1'f32)
  result.x=abs(side.wing[0])*(1-u)^2+2*u*(1-u)*(abs(side.fold[0])+0.002)+
    u*u*(abs(side.seam[5][0])+0.005)
