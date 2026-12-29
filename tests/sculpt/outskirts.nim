## Act 1 insert acceptance checks, independently runnable in the source kit.
import std/math
import sculpt/[cinema,letterpress,trace]
import ../../examples/outskirts/[essay,bulletin,burn,ridge,basin]

func at(s:float32):Tick = Tick(round(s*48000).int64)
template rejects(expr:untyped) =
  block:
    var failed = false
    try: expr
    except ValueError: failed = true
    doAssert failed

block lettering:
  var sheet:Plate[160,64]
  sheet.typeset([Line(text:"Vale",family:"Liberation Serif",size:32,centre:80,baseline:46)])
  doAssert sheet.coverage(-1,5)==0 and sheet.coverage(160,64)==0
  var area = 0'f32
  for y in 0..63:
    for x in 0..159:
      let ink = sheet.coverage(x.float32+0.3,y.float32+0.5)
      doAssert ink>=0 and ink<=1.001
      area+=ink
  doAssert area>80
  rejects: sheet.typeset([Line(text:"Test",size:0)])
  echo "PASS type mask and sampling bounds"

block contact:
  var previous = 0'f32
  for i in 0..<96:
    let t = Tick(2000*i)
    let f = stroke(t)
    doAssert f >= previous and f <= 1
    previous = f
    let shot = macroLens(t)
    var count = 0
    for piece in shot.art.pieces:
      if string(piece.id)=="/correction":
        inc count
        let endPoint = apply(piece.toWorld,piece.mesh.vertices[^2]).rawVec3
        let tip = touch(t)
        if secs(t)<release:
          doAssert length(endPoint-tip)<0.000017
        else:
          doAssert length(endPoint-touch(at(release)))<0.000017
    doAssert count==ord(secs(t)>landing)
  doAssert previous==1 and touch(at(3.2))[1]>0.02
  echo "PASS 96 frames of contact, stroke growth, persistence and lift"

block interval:
  doAssert broadcast(0.5,0.067,1.1)==default(Vec3)
  doAssert broadcast(0.5,0.067,0.52)!=default(Vec3)
  var rising = 0
  var above = false
  for j in 0..2000:
    let x = j.float32/2000
    let strength = pulse(x,verified)
    if strength>0.5 and not above: inc rising
    above = strength>0.5
    doAssert abs(pulse(x,verified+3.5)-strength)<0.0001
  doAssert rising==4
  doAssert powerAt(at(ignition))==0 and powerAt(at(ignition+duration))==0
  doAssert powerAt(at(ignition+0.3))>0.9 and powerAt(at(ignition+4.7))>0.9
  doAssert duration==5
  echo "PASS interruption, four pulses per period and five-second test"

block vapor:
  let lo = worldPoint(-1,-1,-1)
  let hi = worldPoint(1,1,1)
  var empty:WorldMesh
  var air = mist(lo,hi,0.12,default(Vec3),[5,5,5],metres(0.1))
  air.puff(worldPoint(0,0,0),metres(0.9),2.0,vec3(1,0.1,0))
  proc segment():Transfer =
    let grid = air.bake(addr empty,Tick(0))
    grid.integrate(vec3(0,0,2),vec3(0,0,-1),0,4)
  let lit = segment()
  air.puffField = proc(p:Point[World], t:Tick):float32 = 0
  air.regrid(lo,hi,[8,8,8],metres(0.1))
  let clear = segment()
  doAssert lit.radiance[0]>0.1 and lit.transmission<clear.transmission
  doAssert clear.radiance==default(Vec3) and abs(clear.transmission-exp(-0.24))<0.00001
  air.puffField = proc(p:Point[World], t:Tick):float32 = -1
  rejects: discard segment()
  echo "PASS remapped vapor attenuates extinction and glow together, preserves background"

block continuity:
  for j in 1..<144:
    let delta = approach(Tick(j*2000))-approach(Tick((j-1)*2000))
    let earlier = approach(Tick((j-1)*2000))-approach(Tick((j-2)*2000))
    doAssert delta<0 and (j==1 or delta>earlier)
  for shot in [Composition(ridgeShot),Composition(macroLens),Composition(signalShot),Composition(staticFire)]:
    let a = expose(shot,54,take(144,3,1,height=60),true)
    let b = expose(shot,54,take(144,3,6,height=60),true)
    doAssert a.image.rgba==b.image.rgba and a.image.depthM==b.image.depthM
    doAssert a.image.labels==b.image.labels and a.names.len>0
  echo "PASS train slows and four exposures replay identically with 1 and 6 workers"
