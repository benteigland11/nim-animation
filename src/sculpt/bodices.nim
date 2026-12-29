## Neckline and closure plans for the fitted cast. Coordinates are measured
## on the untrimmed eleven-course pattern, independent of the waist cut.
import std/[math,macros,strutils,tables]
import ./[skirts,human,anatomyview,collars,subtext]
from ./garment_algebra import clipGarmentMesh, drapeClothOverSkin
import ../../cg/modeling_garment_pattern_nim/src/garment_pattern_lib as pattern
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export skirts

type
  BodiceNeck* {.pure.}=enum round, scoop, square, boat, vee
  Fastening* {.pure.}=enum plain, buttons, wrap
  BodicePattern* = object
    active,sleeveless:bool
    shape:BodiceNeck
    closure:Fastening
    depth:float32
  CutLook* = object
    clothes:Outfit
    lower:SkirtPattern
    cut:BodicePattern

func bodicePattern*(neck:BodiceNeck,sleeveless=false,front=Fastening.plain,
                    depth=0'f32):BodicePattern =
  ## Depth is additional centre-front drop in pattern courses.
  if depth notin -0.35'f32..0.9'f32 or (front==Fastening.wrap and neck!=BodiceNeck.vee):
    raise newException(ValueError,"Expected a supported neck depth and a V for a crossed front")
  BodicePattern(active:true,shape:neck,closure:front,sleeveless:sleeveless,depth:depth)

macro bodice*(body:untyped):untyped =
  let recipe=directiveCall(bindSym"bodicePattern",body,["neck"],["front","sleeveless","depth"])
  result=quote do:
    block:
      const plan=`recipe`
      plan

func cutTop*(look:Outfit,p:BodicePattern):CutLook =
  if not p.active or look.outerGarment.cut!=pullover or look.details!=GarmentDetail.standard:
    raise newException(ValueError,"Choose a plain closed top and a neckline")
  # The torso-only solver expects a full block and builds no sleeve panels.
  let upper=if p.sleeveless:look.changePieces(sleeves=SleeveLength.full) else:look
  CutLook(clothes:upper,cut:p)

func cutTop*(look:DayLook,p:BodicePattern):CutLook =
  result=look.top.cutTop(p)
  result.lower=look.bottom

func topOutfit*(look:CutLook):Outfit=look.clothes
func lowerPattern*(look:CutLook):SkirtPattern=look.lower
func upperPattern*(look:CutLook):BodicePattern=look.cut
func bareShoulders*(p:BodicePattern):bool=p.sleeveless

func edge(p:BodicePattern,u,v:float32):float32 =
  if v>0.70:return 1
  let kind=case p.shape
    of BodiceNeck.round:nkCrew
    of BodiceNeck.vee:nkVNeck
    of BodiceNeck.boat:nkBoat
    of BodiceNeck.scoop,BodiceNeck.square:nkScoop
  let spec=GarmentCutSpec(neckline:kind,sleeves:if p.sleeveless:slNone else:slFull,
    hem:hmHip,neckDepth:p.depth/11,armholeDepth:0.075)
  let d=min(u,1-u)
  if p.shape==BodiceNeck.square and d<0.19:
    let bottom=0.315+p.depth/11
    let neckline=max(v-bottom,d-0.118)
    let guard=GarmentCutSpec(neckline:nkCrew,sleeves:spec.sleeves,hem:hmHip,
      neckDepth: -0.05,armholeDepth:spec.armholeDepth)
    return min(neckline,evaluateTorsoCutout(guard,u,v).edgeDist)
  let shoulder=if p.sleeveless:0.085'f32 elif p.shape==BodiceNeck.boat:0.142'f32 else:0.104'f32
  min(v-shoulder,evaluateTorsoCutout(spec,u,v).edgeDist)

type Panel=object
  mesh:Mesh
  cols,rows:int

func panel(mesh:Mesh):Panel =
  let n=round(1/mesh.uv[1][0]).int
  Panel(mesh:mesh,cols:n,rows:mesh.vertices.len div n-1)

func at(g:Panel,u,v,lift:float32):Point[Local] =
  # Follow the same triangle diagonal as forms.patch, including the
  # centre-front seam. Buttons, ties and facings ride the solved garment.
  let x=(u-floor(u))*g.cols.float32
  let y=clamp(v,0'f32,1'f32)*g.rows.float32
  let j=min(g.rows-1,y.int)
  let i=x.int mod g.cols
  let a=j*g.cols+i
  let b=j*g.cols+(i+1) mod g.cols
  let s=x-x.int.float32
  let t=y-j.float32
  template sample(k:int):Vec3=g.mesh.vertices[k].rawVec3+g.mesh.normals[k].rawVec3*lift
  let middle=if s>t:sample(b)*(s-t) else:sample(a+g.cols)*(t-s)
  Point[Local](sample(a)*(1-max(s,t))+middle+sample(b+g.cols)*min(s,t))

proc buttonFront(art:var Sculpture,site:Mount,g:Panel,p:BodicePattern,finish:Finish,scale:float32) =
  var lo,hi:float32
  hi=0.55
  for i in 0..<16:
    let v=(lo+hi)*0.5
    if p.edge(0,v*scale)<0:lo=v else:hi=v
  let start=hi+0.005
  art.put(site,"placket",patch(8,86,proc(u,v:float32):Point[Local]=
    g.at((u-0.5)*0.031,start+v*(1-start),0.002+0.001*sin(u*PI.float32))),finish)
  let pearl=enamel(vec3(0.92,0.77,0.55),0.1,0.28)
  let button=ball(0.0068,16,10)
  let count=if scale<1:5 else:7
  for i in 0..<count:
    let q=g.at(0,start+(0.04+0.90*i.float32/(count-1).float32)*(1-start),0.005).rawVec3
    art.put(site,"pearl" & $i,button,pearl,moveBy(q[0],q[1],q[2])*stretch(1,1,0.5))

proc crossedFront(art:var Sculpture,site:Mount,g:Panel,skirt:Mesh,collar:Pose,
                  finish,binding:Finish,p:BodicePattern,scale:float32) =
  # Cross the right front over the left from the V to the side waist.
  let v0=((if p.sleeveless:0.085'f32 else:0.055'f32)+0.265+p.depth/11)/scale
  let waist=(9'f32/11)/scale
  let bust=site.child("cross",collar)
  let endU=0.151'f32
  proc fold(u,v:float32):Point[Local]=
    let edge=endU*v*(1.18-0.18*v)
    let across= -0.144+(edge+0.144)*u
    let ridge=0.004*sin(PI.float32*ease(0.85,1,u))
    g.at(across,v0+v*(waist-v0),0.0012+ridge+0.0015*u)
  art.put(bust,"overlap",patch(64,72,fold),finish)
  art.put(bust,"fold",sweep(proc(t:float32):Point[Local]=fold(1,t),0.0027,80,8),binding)
  if skirt==nil:return
  let lower=panel(skirt)
  proc apron(u,v:float32):Point[Local]=
    let edge=endU-0.115*v*v
    let y=v*(1-0.115*pow(u,5))
    lower.at(-0.16+(edge+0.16)*u,y,0.0020+0.0025*u)
  art.put(site,"wrapPanel",patch(88,96,apron),finish)
  art.put(site,"wrapEdge",sweep(proc(t:float32):Point[Local]=apron(1,t),0.002,64,8),binding)
  let knot=lower.at(endU,0.018,0.014).rawVec3
  art.put(site,"knot",ball(0.022),binding,moveBy(knot[0],knot[1],knot[2])*stretch(1.23,0.75,1))
  for side in [-1,1]:
    let s=side.float32
    art.put(site,"tie" & $side,patch(8,36,proc(u,v:float32):Point[Local]=
      let x=endU+0.036*(u-0.5)+v*(s*0.041-0.036)
      let y=0.018+(0.29-0.056*s+0.023*u)*v
      lower.at(x,y,0.009+0.005*sin(PI.float32*u)+0.002*s)),binding)

proc settleEdges(shell,skin:Mesh,collar:Pose,scale:float32):Mesh =
  # Close gaps in face-normal projection at triangle edges. Use a short
  # range on the opposite wall of the armhole where cloth is trapped
  # between two facing patches. Work entirely in collar space.
  let inv=inverse(collar).value
  type Sample=tuple[q,n:Vec3]
  var cells=initTable[array[3,int],seq[Sample]]()
  func key(q:Vec3):array[3,int] =
    for i in 0..2:result[i]=floor(q[i]/0.032).int
  for i,p in skin.vertices:
    let q=apply(inv,p).rawVec3
    let n=apply(inv,Direction[Local](skin.normals[i].rawVec3)).rawVec3
    cells.mgetOrPut(key(q),@[]).add (q,n)
  var offsets=newSeq[Vec3](shell.vertices.len)
  for i,p in shell.vertices:
    let uv=shell.uv[i]
    if uv[1]*scale>0.72:continue
    let a=p.rawVec3
    let k=key(a)
    var direct,opposed:Vec3
    var outside,inside:float32
    for x in k[0]-1..k[0]+1:
      for y in k[1]-1..k[1]+1:
        for z in k[2]-1..k[2]+1:
          cells.withValue([x,y,z],points):
            for sample in points[]:
              let d=a-sample.q
              let r=dot(d,d)
              if r>0.032*0.032:continue
              let depth=dot(d,sample.n)
              let across=max(0'f32,r-depth*depth)
              let gap=depth+across*60
              if dot(shell.normals[i].rawVec3,sample.n)>0.25:
                let deficit=0.0055-gap
                if deficit>outside:
                  outside=deficit
                  direct=sample.n*deficit
              elif r<0.0004 and depth > -0.012 and gap<0.0028 and 0.0028-gap>inside:
                inside=0.0028-gap
                opposed=sample.n*inside
    offsets[i]=(direct+opposed)*(if inside>0 and outside>0:0.5'f32 else:1'f32)
  var index=0
  shell.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
    result=Point[Local](p.rawVec3+offsets[index])
    inc index)

proc finishBodice*(art:var Sculpture,site:Mount,first:int,p:BodicePattern,
                   h:HumanTake,t:Tick,note:ActingPose,role:Performer,skin:Finish,skirt:Mesh) =
  if not p.active:return
  let beat=h.motion(t)
  let collar=note.body.collar
  let throat=role.throatSections(note,beat.stance.neckSeat)
  let area=if p.sleeveless:SkinArea.shoulders else:SkinArea.neckline
  let body=h.body.bodySurface(h.legs,t,beat,throat=throat,area=area)
  var shell= -1
  for i in countdown(art.pieces.high,first):
    let name=art.pieces[i].id.string
    if name.endsWith("/cast/face"):
      art.pieces[i].mesh=art.pieces[i].mesh.studyHead(note.body.head,throat)
    elif name.endsWith("/tailoring/neckband"):art.pieces.delete(i)
    elif name.endsWith("/coat"):shell=i
  if shell<0:raise newException(ValueError,"Missing closed bodice panel")
  let cloth=art.pieces[shell].finish
  let scale=if skirt==nil:1'f32 else:9'f32/11
  let wrapped=drapeClothOverSkin(art.pieces[shell].mesh,collar,body,0.006,0.034).settleEdges(body,collar,scale)
  let opening=clipGarmentMesh(wrapped,
    proc(u,v:float32):float32=p.edge(u,v*scale),0.0012)
  art.pieces[shell].mesh=opening.mesh
  let trim=enamel(cloth.base*0.60,0,0.76)
  let top=site.child("bodice",collar)
  art.put(site,"shoulders",body,skin)
  art.put(top,"binding",opening.piping,trim)
  case p.closure
  of Fastening.plain:discard
  of Fastening.buttons:art.buttonFront(top,panel(wrapped),p,trim,scale)
  of Fastening.wrap:art.crossedFront(site,panel(wrapped),skirt,collar,cloth,trim,p,scale)
