## Single-wrap roll-up shutters. Distance along the guide is conserved
## through the tangent, so each rigid slat starts bending at the header.
import std/math
import ./forms
export forms

type Tambour* = object
  count*:int
  height*,radius*,spacing*,slatHeight*,gauge*:float32

func tambour*(count:int,height,radius,gauge,gap:float32):Tambour =
  if count<2 or not (min(height,min(radius,gauge))>0 and gap>0 and
      isFinite(height+radius+gauge+gap) and height<=Turn*radius):
    raise newException(ValueError,"Expected positive stock and at most one wrap")
  let spacing=height/count.float32
  # Even at the inside of the tightest bend, neighbouring ends must clear.
  if not (spacing>gap and gauge<radius and spacing<radius and
          spacing-gap < 2*(radius-gauge/2)*tan(spacing/(2*radius))):
    raise newException(ValueError,"Shutter blades cannot turn at this radius")
  Tambour(count:count,height:height,radius:radius,spacing:spacing,
          gauge:gauge,slatHeight:spacing-gap)

func slatAt*(bank:Tambour,index:int,opening:float32):Pose =
  ## Origin at sill, +Y up, +Z outside. Drum axis runs along local X.
  if index<0 or index>=bank.count or not (opening in 0'f32..1'f32):
    raise newException(ValueError,"Bad shutter index or travel")
  let d=(index.float32+0.5)*bank.spacing+opening*bank.height
  if d<=bank.height:return moveBy(0,d,0)
  let a=(d-bank.height)/bank.radius
  moveBy(0,bank.height+bank.radius*sin(a),bank.radius*(cos(a)-1))*pitch(radians(-a))

type StackGuide* = object
  ## Flush rigid leaves separate along +Z before rising to a common header.
  count*:int
  spacing*,slatHeight*,gauge*,pitch*:float32

func stackGuide*(count:int,height,gauge,gap:float32):StackGuide =
  if count<2 or not (gap>0 and gauge>0 and height/count.float32>gap and
      isFinite(height+(gauge+gap)*count.float32)):
    raise newException(ValueError,"Expected positive stock and room for each leaf")
  let spacing=height/count.float32
  StackGuide(count:count,spacing:spacing,slatHeight:spacing-gap,
             gauge:gauge,pitch:gauge+gap)

func stackAt*(bank:StackGuide,index:int,separate,lift:float32):Pose =
  ## Origin at the header. Include any projecting trim in the stock gauge.
  if index<0 or index>=bank.count or not (separate in 0'f32..1'f32 and
      lift in 0'f32..1'f32 and (separate==1 or lift==0)):
    raise newException(ValueError,"Separate all lanes before lifting the leaves")
  let i=index.float32
  moveBy(0,-(0.5+i*(1-lift))*bank.spacing,i*bank.pitch*separate)

func cascadeAt*(bank:StackGuide,index:int,separate:float32,slides:openArray[float32]):Pose =
  ## A telescoping bed has one stroke between each pair of adjacent trays.
  ## The first tray is fixed. Distances accumulate, so a fast follower
  ## cannot overtake a slower preceding tray. Include payload in the gauge.
  if slides.len!=bank.count-1:
    raise newException(ValueError,"Expected one slide per gap between trays")
  result=bank.stackAt(index,separate,0)
  var travel=0'f32
  for i,u in slides:
    if u notin 0'f32..1'f32 or (u>0 and separate<1):
      raise newException(ValueError,"Separate payloads before retracting slides")
    if i<index:travel+=bank.spacing*u
  result=moveBy(0,travel,0)*result

func fanAt*(bank:StackGuide,index:int,separate:float32,
            slides:openArray[float32],offset:float32,angle:Radians):Pose =
  ## Spread a telescoping leaf across its own lane, turning about its normal.
  ## Offset is measured along the header, before the turn. Like a real
  ## slotted guide, each leaf can retain a different amount of overlap.
  if not isFinite(offset) or not isFinite(float32(angle)) or
      (separate!=1 and (offset!=0 or float32(angle)!=0)):
    raise newException(ValueError,"Separate leaves before fanning the guides")
  bank.cascadeAt(index,separate,slides)*moveBy(offset,0,0)*roll(angle)

func fanAt*(bank:StackGuide,index:int,separations,slides:openArray[float32],
            offset:float32,angle:Radians):Pose =
  ## Independent lift per gap. A pair can slide as soon as its own guide
  ## clears. Later trays ride that pair until their guides separate too.
  ## Keep the entire bank in plane until all gaps are clear for fanning.
  if separations.len!=bank.count-1 or slides.len!=separations.len:
    raise newException(ValueError,"Expected one lift and slide per gap")
  var depth=0'f32
  for i,lift in separations:
    if lift notin 0'f32..1'f32 or
        (lift<1 and (slides[i]!=0 or offset!=0 or float32(angle)!=0)):
      raise newException(ValueError,"Clear each gap before sliding, all before fanning")
    if i<index:depth+=bank.pitch*(lift-1)
  moveBy(0,0,depth)*bank.fanAt(index,1,slides,offset,angle)
