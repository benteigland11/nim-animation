## One More. The button, the lens and the person just outside the booth.
import std/math
import sculpt/[laughter,tailoring,cinema]
from ./ensemble import carry

const
  frames* = 240
  photos* = [30,112,198]
  chuckles* = chuckle([(6.46'f32,0.225'f32,0.89'f32),(6.75'f32,0.17'f32,0.62'f32),
    (6.972'f32,0.148'f32,0.44'f32),(7.88'f32,0.203'f32,0.70'f32),
    (8.157'f32,0.197'f32,0.59'f32),(8.418'f32,0.17'f32,0.42'f32),
    (9.27'f32,0.19'f32,0.29'f32)])
  surprise = recognize(Tick(photos[0]*2000+3800),0.86).holdBreath(0.30).suppressFear(0.43)
  build* = TorsoBuild.longWaisted

type Mark = enum button,lensMark,friend,counter
const looks=sightTrack(button,[(0.38'f32,counter),(1.34'f32,lensMark),(2.22'f32,friend),
  (3.24'f32,lensMark),(5.20'f32,friend),(6.88'f32,button),(7.53'f32,lensMark),
  (8.97'f32,friend)],turn=0.385,lag=0.072)
const marks=[worldPoint(-0.335,-0.355,0.72),worldPoint(0,0.002,1.02),
  worldPoint(0.762,0.058,0.90),worldPoint(-0.121,0.14,0.93)]
template cue(a,b,c,d:float32):float32=beat(a,b,c,d,s)

func posture*(t:Tick):Stance =
  let s=int64(t).float32/48000
  let reach=1-ease(0.16,1.20,s)
  let pull=cue(1.34,1.65,1.74,2.54)
  let prepare=cue(3.22,3.89,4.53,5.25)
  let flinch=cue(4.43,4.69,4.81,5.46)
  let turn=cue(2.32,2.82,2.93,3.71)+cue(5.34,6.06,6.71,7.56)+ease(9.03,9.93,s)
  let fold=cue(6.70,7.27,7.32,8.24)
  let lift=cue(7.64,8.23,8.48,9.43)
  let tip=cue(0.23,1.10,1.34,1.66)+cue(2.38,2.99,3.05,3.7)
  let pulse=cue(5.73,6.28,6.34,6.79)
  result=Stance(turn: -0.23*reach+0.304*turn-0.119*prepare+0.14*fold+0.068*lift,
    bank:0.125*reach+0.051*tip-0.108*turn+0.024*prepare-0.059*flinch+0.071*fold-0.042*lift,
    incline:0.151*reach+0.170*tip-0.185*pull-0.048*prepare+0.021*turn+
      0.214*fold-0.087*lift+0.011*sin(s*2.34),
    arms:[ArmPose(swing:0.09+0.53*reach,bend:0.21+0.36*reach,outward:0.06),
      ArmPose(swing:0.156+0.07*fold,bend:0.29,outward:0.04)])
  result=result.bodyAccent(pull+flinch,Stance(shoulders:[shoulderPose(0.16,0.09),shoulderPose(0.22,0.12)]))
  result=result.bodyAccent(prepare,Stance(shoulders:[shoulderPose(0.098,-0.11),shoulderPose(0.056,-0.08)]))
  result=result.bodyAccent(pulse,Stance(shoulders:[shoulderPose(0.11,0.07),shoulderPose(0.15,0.04)]))
  result=result.laughing(chuckles.laughAt(t))

func performance*(role:Performer,t:Tick):ActingPose =
  let s=int64(t).float32/48000
  let search=1-ease(1.30,1.54,s)
  let startle=cue(1.38,1.67,1.89,2.56)
  let doubt=cue(2.20,2.67,2.93,3.62)
  let prim=cue(3.31,3.95,4.45,4.79)
  let brace=cue(4.31,4.607,4.77,5.22)
  let peek=cue(4.67,4.88,5.20,5.58)
  let hold=cue(5.10,5.68,6.00,6.54)
  let grin=cue(5.60,6.46,8.58,11.86)
  let dip=cue(6.78,7.27,7.33,7.94)
  let up=cue(7.75,8.26,8.38,9.10)
  let l=chuckles.laughAt(t)
  let blink=max([blinkAt(s,0.307),blinkAt(s,1.317,0.153),blinkAt(s,2.224),
    blinkAt(s,3.259,0.19),brace,blinkAt(s,6.606,0.23),blinkAt(s,7.445),blinkAt(s,8.882,0.201)])
  var r=surprise.respond(t)
  r.breath=max(r.breath,0.12+0.08*sin(s*2.36)+0.57*prim+0.69*cue(5.59,6.27,6.32,7.02)+0.63*cue(7.10,7.67,7.81,8.62))
  r.release=max(r.release,l.air)
  r.brace=max(r.brace,0.56*brace+0.27*hold)
  r.voicing=l.air
  var f=expression(blink=blink,narrow=0.13*search+0.16*doubt+0.124*grin,
    concern=0.30*startle+0.18*hold,frown=0.45*search+0.27*doubt,
    jaw=0.144*search+0.21*startle+0.058*grin+0.042*peek,press=0.56*doubt+0.71*hold,
    purse=0.41*startle+0.37*brace,smile=0.38*prim+0.77*grin)
  f=f.accent(startle,(wideL,0.71'f32),(wideR,0.65'f32),(outerL,0.75'f32),(outerR,0.76'f32))
  f=f.accent(doubt,(outerL,0.88'f32),(browL,0.56'f32),(downR,0.48'f32),(narrowR,0.18'f32))
  f=f.accent(prim,(browR,0.32'f32),(browL,0.30'f32),(wideL,0.35'f32),(wideR,0.37'f32))
  f=f.accent(brace,(wrinkleL,0.73'f32),(wrinkleR,0.81'f32),(pinchNose,0.58'f32),(downR,0.7'f32),(downL,0.62'f32))
  f=f.accent(peek,(closeR,0.93'f32),(outerL,0.72'f32),(wideL,0.55'f32))
  f=f.accent(grin,(upperLipUp,0.09'f32),(outerL,0.12'f32),(narrowR,0.029'f32),(wideL,0.098'f32),(wideR,0.098'f32)).laughing(l)
  let focus=looks.sightAt(root(),marks,t,follow=0.67)
  result=focus.directLook(role,t,f,r,
    bank=0.034*sin(2.42*s)-0.162*doubt+0.058*prim-0.113*brace-0.155*peek+
      0.101*hold+0.16*dip-0.136*up+0.089*ease(9,9.8,s),
    pitchOffset=0.053*search-0.102*startle+0.111*doubt-0.043*prim+0.114*brace+
      0.054*peek+0.095*hold+0.067*dip-0.136*up+0.051*l.bounce+0.014*sin(s*3.1),
    yawOffset= -0.094*search+0.094*startle-0.128*prim+0.113*brace+0.117*up)
  result=result.mouthCorners(0.19*prim+0.36*hold+0.34*grin-0.34*doubt,
    0.16*prim-0.49*hold+0.23*grin-0.61*doubt)
  result=result.carry(posture(t),build)
