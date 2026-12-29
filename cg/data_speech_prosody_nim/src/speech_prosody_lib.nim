## Voicing, pitch and RMS on a regular sample clock for isolated mono speech.
import std/math

type
  VoiceFrame* = object
    sample*:int
    rms*,hz*,clarity*:float32
  MonoAudio* = object
    rate*:int
    samples*:seq[float32]

func monoPcm16*(wav:string):MonoAudio =
  ## RIFF PCM16 bytes. Walk chunks so tags and odd-length padding are safe.
  func uintAt(pos,count:int):int =
    var n=0'i64
    for j in countdown(count-1,0):n=n*256+ord(wav[pos+j])
    if n>high(int): raise newException(ValueError,"Oversize WAV field")
    int(n)
  if wav.len<12 or wav[0..3]!="RIFF" or wav[8..11]!="WAVE" or uintAt(4,4)!=wav.len-8:
    raise newException(ValueError,"Expected a complete RIFF WAVE")
  var pos=12
  while pos<wav.len:
    if wav.len-pos<8:raise newException(ValueError,"Incomplete WAV chunk header")
    let count=uintAt(pos+4,4)
    let tag=wav[pos..pos+3]
    pos+=8
    if count>wav.len-pos or count mod 2>wav.len-pos-count:
      raise newException(ValueError,"Truncated WAV chunk")
    case tag
    of "fmt ":
      if count<16 or result.rate!=0 or uintAt(pos,2)!=1 or uintAt(pos+2,2)!=1 or
          uintAt(pos+12,2)!=2 or uintAt(pos+14,2)!=16:
        raise newException(ValueError,"Expected one mono PCM16 format")
      result.rate=uintAt(pos+4,4)
      if result.rate<=0:raise newException(ValueError,"Invalid sample rate")
    of "data":
      if result.rate==0 or result.samples.len!=0 or count==0 or count mod 2!=0:
        raise newException(ValueError,"Expected one nonempty PCM16 data block after fmt")
      result.samples=newSeq[float32](count div 2)
      for j in 0..<result.samples.len:
        let u=uintAt(pos+2*j,2)
        result.samples[j]=float32(if u>=32768:u-65536 else:u)/32768
    else:discard
    pos+=count+count mod 2
  if result.samples.len==0:raise newException(ValueError,"No PCM samples")

func voiceFrames*(samples:openArray[float32],rate:int,hopMs=10,windowMs=48,
                  floorHz=65,ceilingHz=440,minClarity=0.60'f32,
                  minRms=0.001'f32,analysisRate=8000,smoothingHz=1100):seq[VoiceFrame] =
  ## Normalized autocorrelation. Prefer the earliest strong local maximum
  ## so matching two or three periods does not halve the pitch estimate.
  if smoothingHz<ceilingHz or rate notin 1000..384000 or hopMs notin 1..1000 or windowMs notin 1..1000 or
      floorHz<1 or ceilingHz<=floorHz or ceilingHz>min(analysisRate,rate) div 4 or
      not (minClarity>0 and minClarity<=1 and minRms>=0 and minRms<=1):
    raise newException(ValueError,"Invalid contour settings")
  let stride=max(1,rate div analysisRate)
  let fs=rate.float64/stride.float64
  let hop=rate*hopMs div 1000
  let width=int(fs*windowMs.float/1000)
  let lowLag=int(fs/ceilingHz.float)
  let highLag=int(ceil(fs/floorHz.float))
  if width<highLag*2+2:raise newException(ValueError,"Pitch window needs two complete periods")
  var reduced=newSeq[float64](samples.len div stride)
  for i,x in samples:
    if not (x >= -1 and x<=1):raise newException(ValueError,"Invalid normalized PCM")
    if i div stride<reduced.len:reduced[i div stride]+=x.float64/stride.float
  # Smooth high harmonics for the period search only. Preserve broadband
  # energy for the amplitude envelope and centre the filter on the sample.
  var smooth=newSeq[float64](reduced.len)
  let radius=int(fs/smoothingHz.float) div 2
  for i in 0..<reduced.len:
    for j in max(0,i-radius)..min(reduced.high,i+radius):
      smooth[i]+=reduced[j]*(radius+1-abs(i-j)).float
    smooth[i]/=float((radius+1)*(radius+1))
  var x=newSeq[float64](width)
  var corr=newSeq[float64](highLag+2)
  var total=newSeq[float64](width+1)
  for center in countup(0,samples.len-1,hop):
    var frame=VoiceFrame(sample:center)
    let first=center div stride-width div 2
    var sum,rawSum,rawPower:float64
    for j in 0..<width:
      x[j]=0
      if first+j in 0..<reduced.len:
        x[j]=smooth[first+j]
        rawSum+=reduced[first+j]
        rawPower+=reduced[first+j]*reduced[first+j]
      sum+=x[j]
    for j in 0..<width:
      x[j]-=sum/width.float
      total[j+1]=total[j]+x[j]*x[j]
    frame.rms=sqrt(max(0.0,rawPower/width.float-(rawSum/width.float)^2)).float32
    if frame.rms>=minRms and total[width]>0:
      for lag in lowLag-1..highLag+1:
        var cross=0.0
        for j in 0..<width-lag:cross+=x[j]*x[j+lag]
        let power=total[width-lag]+total[width]-total[lag]
        corr[lag]=if power>0:2*cross/power else:0
      var best=0.0
      for k in lowLag..highLag:
        if corr[k]>=corr[k-1] and corr[k]>corr[k+1]:best=max(best,corr[k])
      if best>=minClarity:
        for k in lowLag..highLag:
          if corr[k]>=max(minClarity.float,0.90*best) and corr[k]>=corr[k-1] and corr[k]>corr[k+1]:
            let offset=0.5*(corr[k-1]-corr[k+1])/(corr[k-1]-2*corr[k]+corr[k+1])
            frame.hz=clamp(float32(fs/(k.float+offset)),floorHz.float32,ceilingHz.float32)
            frame.clarity=float32(min(corr[k],1.0))
            break
    result.add frame
