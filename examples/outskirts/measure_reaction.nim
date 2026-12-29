## Compare identical vertex IDs in the two takes. Exclude global head motion.
import std/algorithm
import sculpt/cinema
from ./portlight import portlight
from ./recognition import recognition

proc face(s:Exposure):Mesh =
  for p in s.art.pieces:
    if string(p.id)=="/cast/face":return p.mesh
  raise newException(ValueError,"Missing cast face")

proc peaks(live:bool):seq[float32] =
  let base = if live:recognition(Tick(0)).face else:portlight(Tick(0)).face
  result.setLen(base.vertices.len)
  for frame in 1..47:
    let t = Tick(frame*2000)
    let pose = if live:recognition(t).face else:portlight(t).face
    doAssert base.varying==pose.varying
    for i,p in pose.vertices:
      result[i]=max(result[i],1000*length(p.rawVec3-base.vertices[i].rawVec3))

when isMainModule:
  let first = portlight(Tick(0)).face
  doAssert first.varying==recognition(Tick(0)).face.varying
  let before = peaks(false)
  let after = peaks(true)
  echo "region,vertices,original_median_peak_mm,reaction_median_peak_mm"
  for region in ["cheek","lips","chin","brow"]:
    var a,b:seq[float32]
    for i,v in first.vertices:
      let x=abs(v.x)*1000
      let y=v.y * -1000
      let z=v.z*1000
      let inside = case region
        of "cheek":x in 31.0..51.0 and y in 125.0..151.0 and z>58
        of "lips":x<21 and y in 162.0..180.0 and z>84
        of "chin":x<23 and y in 189.0..208.0 and z>60
        else:x in 12.0..44.0 and y in 77.0..92.0 and z>65
      if inside:
        a.add before[i]
        b.add after[i]
    a.sort()
    b.sort()
    proc median(x:seq[float32]):float32=(x[x.high div 2]+x[x.len div 2])*0.5
    echo region,",",a.len,",",a.median,",",b.median
