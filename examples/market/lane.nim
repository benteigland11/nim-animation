## A mountain market on a cliff terrace.
import std/[math,strutils]
import sculpt/[cinema,wicker,groom]
import ./produce
from sculpt/contacts import surfaceGap
from ../bell/bell import temple

let
  stand=root().child("stall",moveBy(-0.93,-0.65,0.509)*yaw(radians(-0.15)))
  wood=enamel(vec3(0.145,0.071,0.023),0,0.68).coated(shader=oak)
  beam=blockMesh(vec3(1,1,1),metres(0.026),1)
  shale=blockMesh(vec3(1,1,1),metres(0.052),2)
proc crag(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let q=p.position.rawVec3
  let fleck=fbm3(q*12,4,91)
  let grain=valueNoise3(q*293,53)
  r.dye=r.dye*max(0.09'f32,0.84+fleck*0.72+grain*0.43)
  r.normal=Normal[World](normalize(p.normal.rawVec3+vec3(0.1*grain,0.12*fleck,-0.14*grain)).value)

proc stone*(c:float32):Finish =
  enamel(vec3(0.234,0.207,0.163)*c,0,0.86).coated(shader=crag)

proc sheaf*(s:var Sculpture,m:Mount) =
  s.basket(m,metres(0.136),metres(0.17),metres(0.241),21,36)
  var stems,heads,awns:seq[groom.Strand]
  for b in scatter(320,44):
    let a=b.draw(0,0,Turn)
    let h=b.draw(1,0.315,0.625)
    let spread=sqrt(b.draw(2,0,1))
    let ray=vec3(cos(a),0,sin(a))*spread
    func point(t:float32):Vec3 =
      ray*(0.081+0.026*t+0.165*t*t*t)+vec3(0,h*t,0)
    var stalk=groom.Strand(rRoot:0.0014,rTip:0.0007)
    for i in 0..7:stalk.points.add point(i.float32/7)
    stems.add stalk
    var ear=groom.Strand(rRoot:0.0045,rTip:0.0013)
    for i in 0..8:
      let t=1+0.019*i.float32
      ear.points.add point(t)+vec3(0.0012*cos(3*i.float32),0,0)
      for sign in [-1'f32,1'f32]:
        let vane=vec3(0.008*sign,0,sign*0.0035)
        awns.add groom.Strand(rRoot:0.00047,rTip:0.00008,points: @[point(t),point(t+0.052)+vane])
    heads.add ear
  s.put(m,"stalk",buildCurveMesh(stems),enamel(vec3(0.381,0.235,0.085),0,0.83))
  s.put(m,"ear",buildCurveMesh(heads),enamel(vec3(0.63,0.399,0.176),0,0.78,sheen=0.32))
  s.put(m,"tips",buildCurveMesh(awns),enamel(vec3(0.85,0.634,0.324),0,0.78))

proc clay*(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let turn=q[1]+0.002*valueNoise3(q*47,45)
  let salt=fbm3(q*72,4,53)
  let glaze=fbm3(q*18,4,22)
  let ridge=sin(turn*755)
  let ring=abs(turn-0.151)
  let tea=lerp(vec3(0.116,0.043,0.015),vec3(0.293,0.107,0.032),0.6+0.51*glaze)
  let band=if ring<0.006 or abs(ring-0.014)<0.0013:vec3(0.59,0.384,0.151) else:tea
  r.dye=band*max(0.23'f32,0.79+0.43*salt+0.12*ridge)
  r.normal=Normal[World](normalize(p.normal.rawVec3+vec3(salt*0.034,ridge*0.051,0.023*glaze)).value)
  r.roughness=0.43+0.119*glaze

var stall:Sculpture
proc prepareLane*() =
  stall=dress(stand)
  for i in 0..3:
    stall.put(stand,"leg" & $i,beam,wood,moveBy(1.41*(i mod 2).float32-0.72,-0.55,0.74*(i div 2).float32-0.43)*stretch(0.081,1.1,0.081))
  stall.sheaf(stand.child("grain",moveBy(-0.583,0,-0.016)))
  stall.put(stand,"rail",beam,wood,moveBy(-0.81,0.845,-0.411)*stretch(1.22,0.054,0.057))
  # Wooden trays, a second basket and an earthenware jar.
  let jar=revolve(@[(0'f32,0'f32),(0.062,0.001),(0.099,0.104),(0.101,0.143),
    (0.081,0.196),(0.042,0.219),(0.049,0.241),(0.041,0.241),(0.039,0.22),
    (0.072,0.191),(0.093,0.133),(0.056,0.04),(0,0.028)],44)
  let glaze=enamel(vec3(0.214,0.056,0.016),0,0.38,coat=0.18).coated(shader=clay)
  for i in 0..2:
    let size=1.28-0.286*i.float32
    stall.put(stand,"clay" & $i,jar,glaze,moveBy(0.475+0.105*i.float32,0,-0.407+0.204*i.float32)*stretch(size,size,size))
  stall.basket(stand.child("spare",moveBy(0.305,0,0.149)),metres(0.076),metres(0.108),metres(0.094),11,26)
  let m=root().child("stair",moveBy(0,0,0))
  # The back edge of the pavement is hidden behind a split-stone parapet.
  for i in 0..5:
    let tread=m.child("tread" & $i,moveBy(0.485*i.float32-1.92,-1.74,0))
    stall.put(tread,"under",beam,stone(0.39),moveBy(0,-1.18,-0.38)*stretch(0.485,2.3,4.68))
    for j in 0..6:
      let seed=variation(87,10*i+j)
      stall.put(tread,"tile" & $j,shale,stone(seed.draw(0,0.55,1.45)),
        moveBy(0,0,0.667*j.float32-2.38)*stretch(0.484,0.196,0.663))
  for k in 0..20:
    var x=0.777'f32
    while x > -3:
      let b=variation(499+k.uint32,int((1-x)*10000))
      let width=b.draw(0,0.204,0.523)
      let h=0.147'f32
      let pose=moveBy(x-width*0.5,-0.892-k.float32*h,-2.385+b.draw(1,-0.018,0.018))*
        yaw(radians(b.draw(2,-0.038,0.038)))*roll(radians(b.draw(3,-0.024,0.024)))
      stall.put(m,"slab" & $k & "_" & $x,shale,stone(b.draw(4,0.42,1.45)),
        pose*stretch(width-0.003,h+0.002,b.draw(5,0.478,0.57)))
      x-=width
  stall.temple(root().child("beyond",moveBy(28,-7.9,0)*stretch(6,6,6)))
  for part in stall.pieces.mitems:
    if string(part.id).startsWith("/beyond/"):
      part.finish.glow=vec3(0.126,0.137,0.152)+part.finish.glow*0.04

proc placeLane*(scene:var Sculpture,t:Tick) =
  let cam=scene.camera
  scene=stall
  scene.camera=cam
  scene.tick=t
  scene.sprigs(0.037*sin(int64(t).float32/8600),stand)

# Conservative clearance for this set. One box per rigid part, with an
# extra 20 mm around the flowers for their +/-0.037 radian bend.
type Envelope=object
  lo,hi:Vec3
type MarketSurvey* = object
  obstacles:seq[Envelope]
  site:Sculpture
  bend:float32
var laneSurvey:MarketSurvey

func emptyBox():Envelope =
  Envelope(lo:vec3(1e6,1e6,1e6),hi:vec3(-1e6,-1e6,-1e6))

proc expand(box:var Envelope,q:Vec3,pad=0'f32) =
  for k in 0..2:
    box.lo[k]=min(box.lo[k],q[k]-pad)
    box.hi[k]=max(box.hi[k],q[k]+pad)

func separation(a,b:Envelope):float32 =
  for k in 0..2:
    result=max(result,max(a.lo[k]-b.hi[k],b.lo[k]-a.hi[k]))

proc survey*(site:Sculpture,bend=0'f32):MarketSurvey =
  ## Use zero padding for an exact pose, or a motion bound for the flowers.
  result.site=site
  result.bend=bend
  for part in site.pieces:
    let pad=if "/flowers/" in string(part.id):bend else:0'f32
    var box=emptyBox()
    for p in part.mesh.vertices:box.expand(apply(part.toWorld,p).rawVec3,pad)
    for p in part.mesh.curveVertices:
      box.expand(apply(part.toWorld,localPoint(p[0],p[1],p[2])).rawVec3,pad+p[3])
    result.obstacles.add box

proc gaps*(survey:MarketSurvey,cloth:Mesh,eye:Point[World],contact="",padding=0.052'f32):array[2,float32] =
  # The longest possible tassel is 44 mm times 1.17.
  if not (padding>=0 and isFinite(padding)):raise newException(ValueError,"Invalid fabric padding")
  var camera=emptyBox()
  camera.expand(eye.rawVec3)
  var fabric=emptyBox()
  for p in cloth.vertices:fabric.expand(p.rawVec3,padding)
  result=[Inf.float32,Inf.float32]
  var pair:Sculpture
  pair.put(root(),"flight",cloth,enamel(vec3(1,1,1)))
  for i,b in survey.obstacles:
    result[0]=min(result[0],camera.separation(b))
    if contact.len>0 and string(survey.site.pieces[i].id)==contact:continue
    var gap=fabric.separation(b)
    if gap<0.01:
      # Resolve ambiguous box overlap against the actual tabletop and jars.
      let item=survey.site.pieces[i]
      if item.mesh.curveSegments.len==0:
        pair.pieces.add item
        let path=string(item.id)
        gap=pair.surfaceGap("/flight",path).toFloat32-padding
        if "/flowers/" in path:gap-=survey.bend
        pair.pieces.setLen(1)
    result[1]=min(result[1],gap)

proc surveyLane*() =
  prepareLane()
  var art:Sculpture
  art.placeLane(Tick(0))
  laneSurvey=survey(art,0.02)

proc laneGaps*(cloth:Mesh,eye:Point[World]):array[2,float32] =
  laneSurvey.gaps(cloth,eye)
