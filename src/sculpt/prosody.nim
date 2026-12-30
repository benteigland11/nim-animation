## Offline inference from an isolated 48 kHz voice. No script or word times.
import std/[algorithm,math]
import ./speechmotion
import ../../cg/data_speech_prosody_nim/src/speech_prosody_lib
export speechmotion

type
  VocalAccent* = object
    tick*:int
    gesture*:Inflection
    weight*,level*,slope*:float32
  Prosody* = object
    accents*:seq[VocalAccent]
    motion*:SpeechMotion
    samples*:int
    levels*,frication*:seq[float32]
    pause*:tuple[first,past:int]

func median(values:var seq[float32]):float32 =
  if values.len==0:return
  values.sort()
  values[values.len div 2]

func inferSpeech*(pcm:openArray[float32],mirror=false,spacingMs=460,
                  strength=1'f32):Prosody =
  ## Relative levels and semitone slopes, measured every 10 ms. The longest
  ## internal quiet stretch is available for a listener's interrupted reply.
  if spacingMs notin 200..5000 or not (strength>0 and strength<=1):
    raise newException(ValueError,"Invalid gesture spacing or strength")
  let frames=voiceFrames(pcm,48000)
  # Measure on the original PCM, before pitch analysis discards the high
  # frequencies. The first difference separates hiss from a voiced vowel
  # even when both have the same RMS. Preserve the final partial hop.
  result.samples=pcm.len
  for at in countup(0,pcm.len-1,480):
    let lo=max(0,at-600)
    let hi=min(pcm.len,at+600)
    let n=float64(hi-lo)
    var sum,power,change:float64
    for k in lo..<hi:
      let x=pcm[k].float64
      sum+=x
      power+=x*x
      if k>lo:
        let delta=x-pcm[k-1].float64
        change+=delta*delta
    let energy=max(0.0,power-sum*sum/n)
    result.levels.add float32(sqrt(energy/n))
    result.frication.add float32(clamp((sqrt(change/max(energy,1e-12))-0.22)/0.46,0.0,1.0))
  var pitches,levels:seq[float32]
  for f in frames:
    if f.hz>0 and f.rms>0.003:
      pitches.add f.hz
      levels.add f.rms
  if levels.len<6:return
  let centre=pitches.median()
  levels.sort()
  let reference=levels[levels.len*9 div 10]
  var contour=newSeq[float32](frames.len)
  var energy=newSeq[float32](frames.len)
  var voiced=newSeq[bool](frames.len)
  var last= -1
  for i,f in frames:
    if f.rms>max(0.003'f32,0.095*reference):
      if last>=0 and i-last>=30 and (i-last-1)*480>result.pause.past-result.pause.first:
        result.pause=((last+1)*480,i*480)
      last=i
    if f.hz>0 and f.rms>reference*0.12:
      var semis=12'f32*log2(f.hz/centre)
      while semis>10:semis-=12
      while semis < -10:semis+=12
      contour[i]=semis
      voiced[i]=true
    for j in max(0,i-6)..min(frames.high,i+6):
      energy[i]+=min(1.4'f32,frames[j].rms/reference)*float32(7-abs(i-j))/49

  func pitchAt(i:int):tuple[valid:bool,value:float32] =
    var values:seq[float32]
    for j in max(0,i-5)..min(frames.high,i+5):
      if voiced[j]:values.add contour[j]
    if values.len>=3:result=(true,values.median())

  type Peak=tuple[index:int,score,slope,level:float32]
  var peaks:seq[Peak]
  for i,e in energy:
    if e<0.24 or i==0 or i==energy.high or energy[i-1]>e or energy[i+1]>=e:continue
    let pitch=pitchAt(i)
    if not pitch.valid:continue
    let a=pitchAt(i-8)
    let b=pitchAt(i+8)
    let slope=clamp((if b.valid:b.value else:pitch.value)-
                    (if a.valid:a.value else:pitch.value),-6'f32,6'f32)
    let rise=e-min(energy[max(0,i-15)],energy[min(energy.high,i+15)])
    if rise<0.075 and abs(slope)<1:continue
    let score=0.5'f32*e+0.28*rise+0.048*abs(slope)+0.022*abs(pitch.value)
    if score>=0.33:peaks.add (i,score.float32,slope,e)
  peaks.sort(proc(a,b:Peak):int=cmp(b.score,a.score))
  var keep:seq[Peak]
  for p in peaks:
    var clear=true
    for other in keep:
      if abs(other.index-p.index)*10<spacingMs:clear=false;break
    if clear:keep.add p
  keep.sort(proc(a,b:Peak):int=cmp(a.index,b.index))
  var beats:seq[SpeechBeat]
  for p in keep:
    # A rise lifts the head, a firm fall brings the weight forward.
    # Contrast repeated stresses with a smaller counter-movement.
    var kind=if p.slope>1.1 and p.level<0.65:Inflection.qualify
      elif p.slope>1.1:Inflection.offer
      elif p.slope < -1.1 or p.level>0.83:Inflection.insist
      elif p.level<0.52:Inflection.withdraw
      else:Inflection.qualify
    if result.accents.len>0 and result.accents[^1].gesture==kind:
      kind=case kind
        of Inflection.insist:Inflection.qualify
        of Inflection.offer:Inflection.withdraw
        else:Inflection.offer
    let weight=strength*clamp(0.35'f32+p.score*0.72,0.38'f32,1'f32)
    let tick=frames[p.index].sample
    result.accents.add VocalAccent(tick:tick,gesture:kind,level:p.level,slope:p.slope,weight:weight)
    beats.add inflect(tick,kind,weight)
  result.motion=speechMotion(beats,mirror)

func readDelivery*(wav:string,mirror=false,expectedSamples=0):Prosody =
  ## Pass PCM16 WAV bytes, e.g. staticRead("voice.wav"). Analyse once at load.
  let a=monoPcm16(wav)
  if a.rate!=48000 or (expectedSamples!=0 and a.samples.len!=expectedSamples):
    raise newException(ValueError,"Expected a 48 kHz reading matching the speech clock")
  inferSpeech(a.samples,mirror)

func answerPause*(line:Prosody,weight=0.8'f32):SpeechMotion =
  ## Optional listener direction. Stay still when there is no internal pause.
  let gap=line.pause
  if gap.past>gap.first:
    return speechMotion([inflect(gap.first+(gap.past-gap.first) div 2,Inflection.interject,weight)])
