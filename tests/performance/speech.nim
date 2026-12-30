## Check continuous source timing, independent of camera angle.
import std/[random,sequtils]
import ../../examples/performance/direction
import ../../examples/outskirts/players

block:
  let flat=speechTrack([(0,"_"),(21,"b"),(21,"m"),(75,"V"),(111,"_:")],200)
  doAssert flat.articulate(-1)==expression() and flat.articulate(200)==expression()
  doAssert flat.articulate(21)[seal]>0.5 and flat.articulate(21)[partLips]==0
  doAssert flat.articulate(90)[partLips]>0.3 and flat.articulate(151)==expression()
  for bad in [ @[(11,"v"),(10,"m")], @[(0,""),(2,"b")], @[(0,"a"),(21,"b")]]:
    var caught=false
    try: discard speechTrack(bad,20)
    except ValueError: caught=true
    doAssert caught

block recordedWords:
  let source = [(0,"m"),(500,"a"),(1000,"_"),(2000,"p"),(2900,"i")]
  let aligned=source.fitWords([(0,1000,4800,9000),(2000,3000,24000,30000)],34000)
  doAssert aligned == @[(0,"_"),(4800,"m"),(6900,"a"),(9000,"_"),
                        (24000,"p"),(29400,"i"),(30000,"_")]
  let track=speechTrack(aligned,34000)
  doAssert track.articulate(16000)==expression()
  doAssert track.articulate(24000)[seal]>0.5
  doAssert source.fitWords([(0,1000,0,10),(2000,3000,10,20)],20) ==
    @[(0,"m"),(5,"a"),(10,"p"),(19,"i")]
  for bad in [@[(0,1000,10,20),(2000,3000,19,30)], @[(0,1000,0,31)],
              @[(0,0,0,30)], @[(1100,1900,0,20)], @[(0,1000,0,0)]]:
    var caught=false
    try: discard source.fitWords(bad,30)
    except ValueError: caught=true
    doAssert caught

block rhoticVowels:
  # eSpeak English in "shortcut", "story" and "market".
  for symbol in ["'O@","o@","A@"]:
    let pose=speechTrack([(0,symbol)],6000).articulate(2500)
    doAssert pose[partLips]>0.25 and pose[seal]==0
    if symbol!="A@":doAssert pose[roundLips]>0.3

block sharedAperture:
  let vowel=expression(jaw=0.35,smile=0.12)
  let open=vowel.shareAperture()
  doAssert open[partLips]<vowel[partLips] and open[upperLipUp]>0 and open[lowerLipDown]>0
  doAssert vowel.shareAperture(0)==vowel
  doAssert expression(jaw=0.35,purse=1).shareAperture()[partLips]==vowel[partLips]
  for bad in [-0.1'f32,1.1,NaN.float32]:
    var caught=false
    try:discard vowel.shareAperture(bad)
    except ValueError:caught=true
    doAssert caught

let s=cuts[0]
var rng=initRand(71)
for who in Role:
  let d=dialogue[who]
  let start=s.atMark(if who==professor:"firstLine" else:"reply")
  let actor=if who==professor:vale else:corin
  var sealed,opened:Expression
  var count=0
  for p in d.phones:
    let pose=s.poseAt(who,start+p.tick).face
    if p.symbol in ["p","b","m"]:
      doAssert pose[partLips]==0 and pose[seal]>0.5
      doAssert pose.shareAperture()==pose
      sealed=pose
      inc count
  var reference:seq[ActingPose]
  var maxBlink,maxBreath,maxRound,maxSpread:float32
  for tick in countup(0,s.duration,100):
    let pose=s.poseAt(who,tick)
    pose.face.validate()
    if tick<start or tick>=start+d.track.duration:
      for k in partLips..corners: doAssert pose.face[k]==0
    if opened[partLips]<pose.face[partLips]: opened=pose.face
    maxBlink=max(maxBlink,pose.face[closeL])
    maxBreath=max(maxBreath,pose.breath)
    maxRound=max(maxRound,pose.face[roundLips])
    # Articulation splits lateral extension between retraction and smile.
    maxSpread=max(maxSpread,pose.face[corners]+pose.face[retract])
    reference.add pose
  var order=toSeq(0..<reference.len)
  rng.shuffle(order)
  for i in order: doAssert s.poseAt(who,i*100)==reference[i]
  doAssert count==4 and maxBlink==1 and maxBreath>0.5 and maxRound>0.2 and maxSpread>0.2
  let a=actor.perform(sealed)
  let b=actor.perform(opened)
  doAssert a.uv==b.uv
  var drop=0'f32
  for i,v in a.vertices:
    if v.y < -0.14 and v.z>0.055: drop=max(drop,v.y-b.vertices[i].y)
  doAssert drop>0.003 and drop<0.025
  echo who,"   ",reference.len," pose checks, ",count," closures, jaw travel ",drop*1000," mm"
doAssert s.poseAt(archivist,s.atMark("budget")+1000).face[innerL]>0.6
doAssert word(archivist,"building",2)==130658
let control=performance(Role,Lane,100):
  mark testStart,0
  after replaceStart,testStart,10
  drive professor, brow, testStart, 5, 30, 10, 0.4, additive
  drive professor, brow, testStart, 5, 30, 10, 0.3, additive
  drive professor, brow, replaceStart, 5, 5, 5, 0.2, overrideValue
doAssert abs(control.sampleAt(professor,8)[brow]-0.7)<1e-6
doAssert control.sampleAt(professor,17)[brow]==0.2'f32
