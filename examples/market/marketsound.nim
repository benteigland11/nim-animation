## Record the same actor and fabric in a moving listener's coordinate system.
import std/json
import sculpt/[cinema,dynamics,foley,subtext,snatch]
import ./launch, ./descent, ./display, ./witness
import ../ridge/brocade

proc marketSound*(stage:var SoundStage,scarf:Drape,trader:Witness,frames:int,
                  view:proc(t:Tick,f:ParticleFrame):MarketView,closeMic=true):JsonNode =
  var prior=scarf.sim.sample(Tick(0))
  var source=vec3(-0.39,poleHeight,0)
  let role=trader.actor.role
  let steps=newJArray()
  var prevBreath,prevGrip:float32
  var prevWrist:Vec3
  for k in countup(0,start+frames*1000,dt):
    let f=scarf.sim.sample(Tick(k))
    let diag=scarf.sim.diagnose(f)
    let i=(k-start)*2
    let (hits,slip)=scarf.sim.railContact(f,source)
    let at=Tick(k-start)
    let body=trader.acting(at).body
    var path=attempt(at).hand
    if trader.offset!=nil:path=translation[Local,Local](trader.offset(at))*path
    let wrist=apply(body.collar*path,localPoint(0,-0.017,0)).rawVec3+eyeLevel
    let chest=body.response.breath
    if i>=0 and i<frames*2000:
      let t=Tick(i)
      let cam=view(t,f)
      let mic=listener(cam.eye,cam.aim)
      stage.flutter(t,mic,scarf.sheet,along,across,f,prior,diag,downdraft)
      stage.control("rail",t,slip,mic,Point[World](source))
      let mouth=apply(body.head,Point[Local](role.anatomy.mouth)).rawVec3+eyeLevel
      let flow=(chest-prevBreath)*(48000'f32/dt)
      stage.control("intake",t,max(0'f32,flow),mic,Point[World](mouth))
      stage.control("release",t,max(0'f32,-flow),mic,Point[World](mouth))
      stage.control("cuff",t,length(wrist-prevWrist)*(48000'f32/dt),mic,Point[World](wrist))
      let row= %*[i,hits,slip,diag.stretchByKind[structural],diag.maxPenetration,chest,wrist]
      if trader.alert and closeMic:
        # Tightening the hand tugs at the cuff. No contact event on a miss.
        let grip=trader.gesture.sample(at.secondsAt).closure
        let drive=max(0'f32,grip-prevGrip)*(48000'f32/dt)
        let pivot=apply(body.collar*trader.target(at).hand,localPoint(0,-0.017,0)).rawVec3+eyeLevel
        stage.control("cinch",t,drive,mic,Point[World](pivot))
        row.add %grip
        row.add %length(pivot-wrist)
        prevGrip=grip
      steps.add row
    prevWrist=wrist
    prevBreath=chest
    prior=f
  result=steps
