## Shared garment for the display rail, free flight and animal contact.
import std/math
import sculpt/[dynamics,textile,groom,motion,foley]

const longSide* = 1.14'f32
const shortSide* = 0.194'f32

const cloth=textile(metres(longSide),metres(shortSide),metres(0.00138),metres(0.00163),0.83,0.76)
proc dye(p:ShadingPoint,s:var SurfaceResponse,solid:bool) {.raises:[].} =
  let u=p.u
  let v=p.v
  let thread=fbm3(vec3(u*249,v*32,18),3,14)
  let x=(min(u,1-u)*longSide/shortSide)+0.008*thread
  let y=v-0.5+0.006*thread
  let edge=min(x,0.5-abs(y))
  let a=abs(x-0.55)
  let b=abs(y)
  let phi=arctan2(y,x-0.55)
  let rad=sqrt(a*a+b*b)
  let petal=abs(rad-0.165-0.072*cos(6*phi))<0.017 or rad<0.062
  let gilt=edge<0.019 or abs(edge-0.051)<0.007 or
    (edge>0.068 and (abs(x-0.141)<0.009 or abs(x-0.937)<0.012 or abs(x-0.993)<0.006 or
    abs(a+b-0.327)<0.013 or petal or abs(x-1.096-0.038*sin(v*Turn*9))<0.011))
  let uneven=fbm3(vec3(97*u,18*v,13),3,154)
  let warp=valueNoise3(vec3(u*11,v*104,1),27)
  let weft=valueNoise3(vec3(u*660,v*5,2),45)
  let red=vec3(0.242,0.003,0.008)*(0.74+0.31*uneven+0.11*weft+0.16*thread)
  let base=if gilt:vec3(0.86,0.48,0.177) elif edge<0.048:vec3(0.23,0.008,0.013) else:red
  s.dye=base
  let slub=valueNoise3(vec3(u*23,v*35,17),25)*0.37+valueNoise3(vec3(u*153,v*7,15),56)*0.36
  s.sunScatter=if gilt:0.22'f32 else:0.67'f32
  s.sunScatter*=1+0.41*slub
  s.dye=s.dye*(1+0.25*slub+0.12*thread)
  if solid:return
  cloth.weave(p,s,s.dye*(1.12+0.38*weft),s.dye*(0.74+0.34*warp),[0.16'f32*warp,0.21'f32*weft])
proc woven(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].}=dye(p,s,false)
proc plain(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].}=dye(p,s,true)

proc silkFinish*(solid=false):Finish =
  enamel(vec3(0.32,0.016,0.024),0,0.74,sheen=0.17).backlit(0.71).coated(shader=if solid:plain else:woven)

let binding=enamel(vec3(0.49,0.021,0.013),0,0.69,sheen=0.22)
let braid=enamel(vec3(0.89,0.42,0.074),0.08,0.58,sheen=0.31)
proc selvedge*(art:var Sculpture,f:ParticleFrame,sheet:Sheet,wind:WindFn) =
  var loops,tassels:seq[groom.Strand]
  for edge in [0'f32,1'f32]:
    for j in 0..2:
      var stitch=groom.Strand(rRoot:0.00048,rTip:0.00048)
      for i in 0..480:
        let u=i.float32/480
        let offset=0.004+0.004*j.float32+0.002*sin(Turn*u*117+2*j.float32)
        stitch.points.add sheet.pointAt(f,u,abs(edge-offset)).rawVec3
      loops.add stitch
    for j in 0..<22:
      let r=variation(215,j)
      let mid=(0.5+j.float32)/22
      let width=r.draw(1,0.025,0.044)
      let flick=sin(mid*48+(int64(f.time).float32/48000)*18)
      for k in 0..9:
        let jitter=variation(140+j.uint32,k)
        let v=mid+jitter.draw(1,-0.018,0.018)
        let root=sheet.pointAt(f,edge,v).rawVec3
        let axial=unit(root-sheet.pointAt(f,abs(edge-0.016),v).rawVec3)
        let across=unit(sheet.pointAt(f,edge,v+0.004).rawVec3-root)
        let normal=cross(axial,across)
        let flow=wind(Point[Local](root),f.time).rawVec3*0.27+vec3(0,-0.62,0)
        let sway=jitter.draw(2,-0.36,0.36)
        let size=width*jitter.draw(3,0.79,1.17)
        var strand=groom.Strand(rRoot:0.00042,rTip:0.00016)
        strand.points.add root
        for step in 1..9:
          let t=step.float32/9
          let twist=sin(11*t+j.float32+k.float32*0.62)
          let tangent=axial+flow*(t*0.84)+across*(sway*t+0.22*flick-0.19*twist)+
            normal*(0.24*twist+0.27*flick*t)
          strand.points.add strand.points[^1]+unit(tangent)*(size/9)
        tassels.add strand
  art.put(root(),"bound",buildCurveMesh(loops),braid)
  art.put(root(),"fringe",buildCurveMesh(tassels),binding)

proc flutter*(stage:var SoundStage,t:Tick,mic:Listener,sheet:Sheet,nx,ny:int,
              f,prior:ParticleFrame,diag:Diagnostics,wind:WindFn) =
  ## Evaluate once per 600 Hz simulation step, played at half speed.
  let mid=sheet.node(nx div 2,ny div 2)
  let centre=f.position(mid)
  stage.control("gust",t,length(wind(centre,f.time)),mic,Point[World](centre.rawVec3))
  stage.control("pull",t,diag.stretchByKind[structural],mic,Point[World](centre.rawVec3))
  for side in 0..1:
    let col=side*nx
    let id=sheet.node(col,ny div 2)
    let source=f.position(id)
    let axis=source-f.position(sheet.node(if side==0:1 else:nx-1,ny div 2))
    let crosswise=f.position(sheet.node(col,ny))-f.position(sheet.node(col,0))
    let normal=unit(cross(axis.rawVec3,crosswise.rawVec3))
    let flow=wind(source,f.time)-f.velocities[int(id)]
    let load=abs(dot(normal,flow.rawVec3))
    let twist=length(f.velocities[int(sheet.node(col,ny))]-f.velocities[int(sheet.node(col,0))])
    let kick=length(f.velocities[int(id)]-prior.velocities[int(id)])*150
    stage.control("lift" & $side,t,load,mic,Point[World](source.rawVec3))
    stage.control("turn" & $side,t,twist*0.5,mic,Point[World](source.rawVec3))
    stage.control("snap" & $side,t,kick,mic,Point[World](source.rawVec3))

proc dressWeft*(mesh:Mesh,sheet:Sheet,f:ParticleFrame) =
  ## Root-mounted cloth. Transport the crosswise axis with the actual weave.
  ## Keep the simulation's vertex positions, UVs and triangle index order.
  mesh.varying.setLen(mesh.vertices.len)
  for i,uv in mesh.uv:
    let j=int(round(uv[1]*sheet.rows.float32))
    let k=int(round(uv[0]*sheet.cols.float32))
    let a=f.position(sheet.node(k,max(j-1,0)))
    let b=f.position(sheet.node(k,min(j+1,sheet.rows)))
    mesh.varying[i]=(b-a).rawVec3*(sheet.rows.float32/shortSide / float32(min(j+1,sheet.rows)-max(j-1,0)))

proc worn(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Low, uneven gathers along the warp. Let short fibres catch the sun
  # across a crease, with less relief where the cloth is pulled taut.
  let u=p.u
  let v=p.v
  let wash=fbm3(vec3(9*u,4*v,7),4,127)
  let ridge=fbm3(vec3(16*u,24*v,63),4,75)
  let fuzz=valueNoise3(vec3(294*u,72*v,18),19)
  var q=p
  q.u=clamp(u+0.009*wash+0.0015*ridge,0'f32,1'f32)
  q.v=clamp(v+0.028*wash+0.016*ridge,0'f32,1'f32)
  dye(q,s,false)
  let crease=Turn*(7.03*v+0.54*wash+0.246*ridge+0.16*sin(u*35+v*6))
  let crimp=Turn*(19.2*v+0.63*wash+0.38*ridge)
  let span=p.pixelSpan/sqrt(max(0.02'f32,p.facing))
  let detail=ease(0.009,0.001,span)
  let fine=ease(0.0035,0.0004,span)
  let relief=detail*ease(1.13,0.96,length(p.varying))
  let slope=relief*(0.34*sin(crease)+0.24*sin(crimp)+0.28*ridge)+0.23*fine*fuzz
  let n=p.normal.rawVec3
  let axis=p.varying-n*dot(p.varying,n)
  s.normal=Normal[World](n+axis*(if p.backFace: -slope else:slope))
  let gilt=s.dye[1]>0.08
  let density=clamp(0.85+0.42*wash+0.31*ridge+0.22*fine*fuzz+
    relief*(0.166*cos(crease)+0.125*cos(crimp)),0.34'f32,1.5'f32)
  let tint=(if gilt:vec3(0.95,0.67,0.58) else:vec3(0.88,1.12,0.87))
  for i in 0..2:s.dye[i]*=density*tint[i]
  s.sheen=0.09+0.11*fine*abs(fuzz)
  s.sunScatter=clamp(s.sunScatter*(0.79+0.42*density),0'f32,1'f32)

proc wornFinish*():Finish =
  result=silkFinish()
  result.shader=worn

proc sheer(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  worn(p,s)
  if s.dye[1]<0.08:
    s.dye[0]=min(0.92'f32,s.dye[0]*1.24)
    s.sunScatter=min(1'f32,s.sunScatter*1.19)
    s.sheen*=0.57

proc sheerFinish*():Finish =
  ## Lighter, more translucent red yarn for a close pass against the sun.
  result=silkFinish()
  result.shader=sheer
