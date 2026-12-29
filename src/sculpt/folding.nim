## Folding banks mounted on a local backing plane (+Z out, hinge along +X).

import ./forms
import ../../cg/modeling_folding_clearance_nim/src/folding_clearance_lib
export forms

type
  FoldBank* = object
    count*:int
    size*:Vec3
    startAngle,endAngle,lag,gap,travel,offset,radius:float32
  FoldLeaf* = object
    pose*:Pose
    progress*,centre*,halfSpan*,halfDepth*,relief*:float32

func foldBank*(count:int,size:Vec3,startAngle,endAngle:float32,
               lag=0.5'f32,gap=0.005'f32,travel=0'f32,offset=0'f32,radius=0'f32):FoldBank =
  ## Metres and degrees. Zero radius packs a row from the origin along +Y.
  ## A positive radius sets the initial ring centreline. Travel is per hinge.
  ## Lag is the fraction of total time separating the first and last starts.
  if count<1 or not isFinite(size) or min(size)<=0 or
     not (lag>=0 and lag<1 and gap>=0 and offset>=0 and radius>=0 and
          (radius==0 or count>=3) and isFinite(abs(startAngle)+abs(endAngle)+
          gap+radius+abs(travel)+abs(offset))):
    raise newException(ValueError,"Invalid folding geometry or timing")
  FoldBank(count:count,size:size,startAngle:startAngle,endAngle:endAngle,
           lag:lag,gap:gap,travel:travel,offset:offset,radius:radius)

func foldAt*(bank:FoldBank,phase:float32):seq[FoldLeaf] =
  ## Solve independently at any shutter time. Each envelope includes all trim.
  ## Project onto the rail, lift clear of the backing sheet and enforce spacing.
  if bank.count<1 or not isFinite(phase):raise newException(ValueError,"Invalid fold sample")
  var edge=0.0
  for i in 0..<bank.count:
    let delay=bank.lag*i.float32/max(1,bank.count-1).float32
    let u=clamp((phase-delay)/(if bank.count==1:1'f32 else:1-bank.lag),0'f32,1'f32)
    let k=u*u*(3-2*u)
    let angle=bank.startAngle+(bank.endAngle-bank.startAngle)*k
    let box=foldEnvelope(bank.size[0],bank.size[1],bank.size[2],angle)
    let target=bank.radius+bank.travel*k
    let centre=if bank.radius==0:box.railCentre(target,edge,bank.gap)
               else:box.ringCentre(bank.count,max(0'f32,target),bank.gap)
    let z=box.halfZ.float32+bank.gap+bank.offset*k
    if z<box.halfZ.float32:raise newException(ValueError,"Fold through backing plane")
    let spin=if bank.radius==0:0'f32 else:Turn*i.float32/bank.count.float32
    let pose=roll(radians(spin))*moveBy(0,centre.float32,z)*pitch(radians(angle*Turn/360))
    result.add FoldLeaf(pose:pose,progress:k,centre:centre.float32,halfSpan:box.halfY.float32,
                        halfDepth:box.halfZ.float32,relief:centre.float32-target)
    edge=centre+box.halfY
