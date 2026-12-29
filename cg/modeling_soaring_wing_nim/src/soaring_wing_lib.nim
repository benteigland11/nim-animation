## A shoulder, elbow, wrist and hand in body space. +Y up, -Z forward.
## All angles in radians. Each bone gets absolute elevation, sweep and twist.
import std/math

type
  Triple* = array[3,float32]
  WingPose* = object
    joints: array[4,Triple]
    span, up, aft: array[3,Triple]

func wingPose*(side:int, shoulder:Triple, lengths,elevations,sweeps,twists:Triple):WingPose =
  ## Shoulder coordinates are unsigned lateral distance, height and aft offset.
  if abs(float64(side)) != 1 or shoulder[0]<0:
    raise newException(ValueError,"Expected left (-1) or right (1) and nonnegative shoulder width")
  for values in [shoulder,lengths,elevations,sweeps,twists]:
    for x in values:
      if not (abs(x)<Inf): raise newException(ValueError,"Nonfinite wing parameter")
  result.joints[0] = [side.float32*shoulder[0],shoulder[1],shoulder[2]]
  for i in 0..2:
    if lengths[i] <= 0: raise newException(ValueError,"Nonpositive bone length")
    let (e,s,t) = (elevations[i],sweeps[i],twists[i])
    let span = [cos(e)*cos(s),sin(e),cos(e)*sin(s)]
    let up = [-sin(e)*cos(s),cos(e),-sin(e)*sin(s)]
    let aft = [-sin(s),0'f32,cos(s)]
    for k in 0..2:
      let sign = if k==0: side.float32 else: 1'f32
      result.span[i][k] = sign*span[k]
      result.up[i][k] = sign*(up[k]*cos(t)-aft[k]*sin(t))
      result.aft[i][k] = sign*(aft[k]*cos(t)+up[k]*sin(t))
      result.joints[i+1][k] = result.joints[i][k]+lengths[i]*result.span[i][k]

func joint*(pose:WingPose,index:range[0..3]):Triple = pose.joints[index]

func attach*(pose:WingPose,section:range[0..2],u:float32,offset:Triple):Triple =
  ## u in [0,1] along this bone. Offset in outward, up, aft coordinates.
  if not (u>=0 and u<=1): raise newException(ValueError,"Invalid attachment fraction")
  for i in 0..2:
    if not (abs(offset[i]) < Inf): raise newException(ValueError,"Invalid offset")
  for k in 0..2:
    result[k] = (1-u)*pose.joints[section][k]+u*pose.joints[section+1][k]+
      pose.span[section][k]*offset[0]+pose.up[section][k]*offset[1]+pose.aft[section][k]*offset[2]
