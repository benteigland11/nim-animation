## Powered joints on the screen clock. The chassis can take weight or
## wait at a detent while these actuators continue to run.
import sculpt/socketrail
import ./blocking
export socketrail

type
  NosePart* = enum brow, cheek, inboard, outboard, apron, corner, innerPane, outerPane
  FrontPlan = object
    pieces:array[NosePart,PanelPeel]
    locks:array[2,PanelPeel]
    fins:array[8,PanelPeel]

template peel(first,clear,last:int,h,withdraw,dock,turn:Vec3):PanelPeel =
  panelPeel(seconds(first/24),seconds(clear/24),seconds(last/24),h,withdraw,dock,turn)

func build(side:RigSide):FrontPlan =
  let s=side.signOf
  let d=if side==port:16 else:0
  let g=if side==port:0 else:7
  # The latch bars lift off the wet face before the centre plate traverses.
  for j in 0..1:
    let k=2*j.float32-1
    let t=58+g+(if j==0:3 else:0)
    result.locks[j]=peel(t,t+3,t+10,vec3(-s*0.15,k*0.27,0.04),
      vec3(0,k*0.067,0.055),vec3(s*0.14,k*0.116,-0.13),vec3(-k*58,0,s*k*12))
  for j in 0..7:
    let k=j.float32-3.5
    let t=56+g+(if side==port:j else:7-j)
    result.fins[j]=peel(t,t+3,t+9,vec3(0.16*s,k*0.072,0.06),
      vec3(s*0.105,0,0.019),vec3(s*(0.21-0.015*abs(k)),0.026*k,-0.21),
      vec3(-42,-s*42,0))
  # The light stays readable while the casing opens around it.
  result.pieces[brow]=peel(128+d,133+d,144+d,vec3(0,0.29,-0.16),
    vec3(0,0.164,0.08),vec3(s*0.09,0.09,-0.14),vec3(-38,s*7,s*15))
  result.pieces[cheek]=peel(132+d,137+d,149+d,vec3(s*0.32,0,-0.32),
    vec3(s*0.195,0,0.01),vec3(s*0.148,-0.11,-0.13),vec3(15,s*46,-s*17))
  result.pieces[inboard]=peel(139+d,144+d,152+d,vec3(-s*0.13,0.05,0.14),
    vec3(-s*0.045,0,0.145),vec3(-s*0.108,0.087,0.016),vec3(6,-s*12,0))
  result.pieces[outboard]=peel(146+d,149+d,157+d,vec3(s*0.13,0.05,0.14),
    vec3(s*0.05,0,0.105),vec3(s*0.082,-0.064,-0.086),vec3(-9,s*14,0))
  result.pieces[apron]=peel(130+d,135+d,146+d,vec3(0,-0.19,-0.14),
    vec3(0,-0.103,0.14),vec3(-s*0.14,-0.016,-0.12),vec3(62,-s*17,s*6))
  result.pieces[corner]=peel(137+d,148+d,170+d,vec3(s*1.13,-0.72,1.14),
    vec3(s*0.37,-0.059,0.543),vec3(-s*0.31,-0.16,0.25),vec3(8,s*23,s*31))
  # Pull side panes out of their seals before turning them into ribs.
  let w=if side==port:158 else:174
  result.pieces[innerPane]=peel(w,w+5,w+15,vec3(-s*0.39,0,0.06),
    vec3(-s*0.064,0,0.12),vec3(-s*0.11,-0.132,0.025),vec3(7,s*55,-s*13))
  result.pieces[outerPane]=peel(w+7,w+13,w+23,vec3(s*0.39,0,0.06),
    vec3(s*0.085,0,0.118),vec3(s*0.107,0.149,0.016),vec3(-8,-s*59,-s*12))

const front* = [build(port),build(starboard)]
func piece*(side:RigSide,k:NosePart):PanelPeel=front[ord(side)].pieces[k]
func grilleLock*(side:RigSide,j:int):PanelPeel=front[ord(side)].locks[j]
func grilleFin*(side:RigSide,j:int):PanelPeel=front[ord(side)].fins[j]
func atFrame*(plan:PanelPeel,frame:float32):Pose=plan.peelAt(seconds(frame/24))
func stops*(plan:PanelPeel,a,b:float32):bool =
  plan.seatedBetween(seconds(a/24),seconds(b/24))
