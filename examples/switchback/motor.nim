## Stylized opposed-six voice and dry-contact layers, synchronized at 48 kHz.
import std/[os,math,json]
import ./[camera,rig]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta
const
  rate=48000
  samples=plan.frameCount*2000
  plate = ta.MechSpec(
    name: "Switchback",
    massScale: 1.17,
    metalBrightness: 1.18,
    servoBaseHz: 245.0,
    servoGain: 0.48,
    ratchetPitchScale: 1.06,
    ratchetGain: 0.50,
    plateGain: 0.78,
    scrapeGain: 0.82,
    pneumaticGain: 0.56,
    subWeight: 0.96,
    morphGain: 0.60,
    roomWet: 0.0,
    roomDecay: 0.24
  )

defineEngine Boxer:
  cylinders = 6
  banks = 2
  vAngleDeg = 180.0
  firingOrder = @[1, 6, 2, 4, 3, 5]
  primaryLengthsM = @[0.47, 0.38, 0.41, 0.46, 0.44, 0.40]
  collectorLengthM = 0.79
  exhaustSoundSpeedMs = 575.0
  collectorReflection = 0.48
  collectorDampHz = 2460.0
  waveSteepenDrive = 1.48
  exhaustHighpassHz = 34.0
  bankBalanceL = 1.00
  bankBalanceR = 0.94
  bankDelayMs = 0.16
  intakeFreq1Hz = 440.0
  intakeFreq2Hz = 1280.0
  intakeLevel = 0.26
  turbulenceLevel = 0.36
  gearboxWhineLevel = 0.036
  gearboxToothFactor = 18.5
  overrunPopLevel = 0.34
  shiftBarkLevel = 0.58
  engineBrakeRasp = 0.72
  cycleDispersion = 0.10
  blowdownWidthDeg = 44.0
  idleRpm = 800.0
  redlineRpm = 7400.0
  upshiftCutMs = 34.0
  gearRatios = @[2.61, 1.71, 1.23, 0.94, 0.77, 0.63]
  formant(56.0, 1.05, 6.8)
  formant(96.0, 1.05, 6.4)
  formant(255.0, 1.20, 3.8)
  formant(720.0, 1.30, 2.8)
  formant(1920.0, 1.20, 2.2)

let outDir=paramStr(1)
var perf=DrivePerformance(name:"Switchback")
var listener:seq[RetardedPassSample]
for i in 0..samples div 500:
  let t=i.float32/96
  let d=drive(t)
  let c=camera(t)
  let emitter=frame(t).pointOn(0,0.53+stance(t).reach,-1.24)
  let axis=unit(cross((c.aim-c.eye).rawVec3,vec3(0,1,0)))
  let v=emitter-c.eye.rawVec3
  listener.add (t.float64,length(v).float64,clamp(dot(unit(v),axis),-0.8,0.8).float64)
  let gear=if t<1.17:3 elif t<2.83:4 elif t<4.08:3 else:2
  let rpm=max(970'f32,d.speed*[0'f32,0,191,158,124][gear])+wave(t,1,1.14,1.3)*415+
    1420*wave(t,4.91,5.43,6.17)+wave(t,7.61,8.32,9.14)*743
  perf.appendSegment(t,rpm,if t<1.14:0.89 elif t<3.04:0.46 else:0.12,
    gear,t>=1.14 and t<1.21,t>=1.14 and t<1.16)
let voice=synthesizeEngine(Boxer,perf,rate)
var roadSound=renderRetardedPass(voice,rate,listener,refDistM=6.0,distOffsetM=4.2,
  sourceHeightM=0.46,groundReflection=0.33)
roadSound.normalizePeak(0.89)
var grit=ta.StereoPcm(sampleRate:rate,left:newSeq[float64](samples),right:newSeq[float64](samples))
for i in 0..5:
  let at=contact+i.float32*(releaseHand-contact)/6
  ta.addMetalScrape(grit,plate,at,0.278,1140-i.float64*136,2560-i.float64*197,
    0.33,0.57-i.float64*0.066,uint64(125+i))
let stream=open(outDir/"engine.f32",fmWrite)
for i in 0..<samples:
  var lr=[(roadSound.left[i]+grit.left[i]).float32,(roadSound.right[i]+grit.right[i]).float32]
  discard stream.writeBuffer(addr lr,sizeof(lr))
stream.close()
writeFile(outDir/"cues.json",pretty(%*{"frames":plan.frameCount,"fps":24,"sampleRate":rate,
  "touch":contact,"free":releaseHand,"locks":latches,"ribs":vanes,"fingers":knuckles,"cheeks":cheeks,
  "offside":offside,"crown":crown,"shuttles":{"hood":bonnet,"brake":brakeVents,
    "purge":purge,"grille":intake,"arm":bracers,"shin":shins,"rise":recover,"roof":canopyRails}}))
