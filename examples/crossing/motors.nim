## Drives share the camera and physical trajectories with the picture.
import std/[os,math]
import sculpt/compose
from ../ford_gt/apex_sound import FordGtV8
from ../breakwater/truck_engine import RescueV8
import ../breakwater/[machine,loose_sand]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib
import ./[coverage,stunt]

let replay=machine.machine.readRigid(paramStr(1)).onSand()
proc motor(name:string,start,duration:float64,truck=false) =
  var perf=DrivePerformance(name:name)
  var keys:seq[RetardedPassSample]
  for i in 0..int(duration*96):
    let t=i.float64/96
    let s=(start+t).float32
    # Continue the last camera rail through the sound tail after picture ends.
    let source=round(s*48000).int64
    let stop=int64(timeline.actionTick(timeline.actionEnd.source))
    let screen=timeline.actionCue(Tick(min(source,stop)))
    let near=timeline.actionAt(screen).angle.cameraAtSource(source.float32/48000,replay)
    let tractor=replay.poseTruck(s).pose
    let drive=escapeAt(s)
    let center=if truck:tractor.body.translationPart+vec3(0,0,(if s<10:1.8 else: -1.8))
               else:gtPoint(s)+vec3(0,0,1.42)
    let vector=center-near.eye.rawVec3
    let right=unit(cross((near.aim-near.eye).rawVec3,vec3(0,1,0)))
    keys.add (t,length(vector).float64,clamp(dot(unit(vector),right)*1.6,-0.79,0.79).float64)
    let approach=name=="arrival"
    let speed=if approach:tractor.roadState.speed+leadIn(s).speed
              elif truck:drive.speed
              else:racingAt(s).speed
    # Gear ratios are engine RPM per m/s including final reduction.
    let second=if approach:5.9 elif truck:24.16 elif start<1:2.51 else:19.41
    let shift=s.float64-second
    let gear=if approach:(if shift<0:2 else:1)
             elif truck and s>=lateCut:3
             elif shift<0:1 else:2
    let ratio=if approach:
                (if actionPace:[0.0,110,73][gear] else:[0.0,141,101][gear])
              elif truck:[0.0,427,284,(if actionPace:68.0 else:94.0)][gear]
              elif actionPace and start<1:[0.0,126,100][gear]
              elif actionPace:[0.0,151,115][gear]
              else:[0.0,215,145][gear]
    let idle=if truck:710.0 else:1240.0
    let kick=if truck and not approach: max(0.0,1-abs(s.float64-21.53)/0.9)*870 else:0.0
    let rpm=max(idle+kick,speed.float64*ratio)+28*sin(4.4*t)
    let gas=if shift>=0 and shift<0.089:0.08
            elif approach:clamp((4.8-s.float64)*0.9,0.075,0.89)
            elif truck and s<launchAt:0.21 else:0.92
    perf.appendSegment(t,rpm,gas,gear,shift>=0 and shift<0.057,shift>=0 and shift<0.012)
  var pcm=synthesizeEngine(if truck:RescueV8 else:FordGtV8,perf,48000)
  var stereo=renderRetardedPass(pcm,48000,keys,refDistM=8.0,distOffsetM=5.5,
      sourceHeightM=if truck:1.0 else:0.4,groundReflection=0.31)
  stereo.applyEdgeFades(46,180)
  stereo.normalizePeak(0.91)
  var outPcm=newSeq[array[2,float32]](stereo.left.len)
  for i in 0..<outPcm.len:outPcm[i]=[stereo.left[i].float32,stereo.right[i].float32]
  let f=open(paramStr(2)/(name & ".f32"),fmWrite)
  defer:f.close()
  let bytes=outPcm.len*8
  doAssert f.writeBuffer(addr outPcm[0],bytes)==bytes
motor("lead",0,5.0)
motor("escape",17.18,7.5)
motor("arrival",3.1,4.4,true)
motor("pursue",20.78,7.32,true)
