## Fixed stock for telescoping links. Pin separation is measured in metres.
## Each outer barrel has a through bore. A short stroke retreats into the
## mounting socket by at most the declared recess; no tip changes length.
import std/math
import ./forms

type SleeveTravelError* = object of ValueError

type SleeveBank* = object
  count*:int
  length*,radius*,recess*,engagement*:float32

func sleeveBank*(count:int,radius,length:float32,recess=0'f32,
                 engagement=0.012'f32):SleeveBank =
  if count notin 2..12 or not (radius>0 and length>engagement and
      engagement>0 and recess>=0 and recess<length):
    raise newException(ValueError,"Invalid nested sleeve stock")
  SleeveBank(count:count,length:length,radius:radius,recess:recess,engagement:engagement)

func maxReach*(bank:SleeveBank):float32 =
  bank.length+(bank.count-1).float32*(bank.length-bank.engagement)

func sleeveFeed*(bank:SleeveBank,reach:float32):tuple[base,step:float32] =
  if not (reach>=bank.length-bank.recess and reach<=bank.maxReach):
    raise newException(SleeveTravelError,"Pin separation " & $reach & " outside sleeve travel " &
        $(bank.length-bank.recess) & ".." & $bank.maxReach)
  result.base=min(0'f32,reach-bank.length)
  result.step=(reach-bank.length-result.base)/(bank.count-1).float32

func sleeveRadius*(bank:SleeveBank,i:int):float32 =
  bank.radius*(1-0.56'f32*i.float32/(bank.count-1).float32)

const boreRatio* = 0.962'f32
proc sleeveStock*(sides=16):Mesh =
  ## Closed annular wall with no solid end disc. +Y runs from 0 to 1.
  patch(sides,4,proc(u,v:float32):Point[Local] =
    let j=int(round(4*v))
    let r=if j in [0,1]:1'f32 else:boreRatio
    localPoint(r*cos(Turn*u),float32(ord(j in [1,2])),-r*sin(Turn*u)),true,true)
