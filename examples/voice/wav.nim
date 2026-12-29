import std/[math,os]
import ./score

proc put(bytes:var string,n,size:int) =
  for i in 0..<size: bytes.add char((n shr (i*8)) and 255)

proc save*(pcm:seq[float64],name:string,gain:float64,dir=paramStr(1)) =
  var buf="RIFF"
  buf.put(36+pcm.len*2,4)
  buf.add "WAVEfmt "
  buf.put(16,4)
  buf.put(1,2)
  buf.put(1,2)
  buf.put(rate,4)
  buf.put(2*rate,4)
  buf.put(2,2)
  buf.put(16,2)
  buf.add "data"
  buf.put(pcm.len*2,4)
  var peak=0.0
  for sample in pcm:
    peak=max(peak,abs(sample))
    doAssert abs(sample*gain)<1
    buf.put(int(round(sample*gain*32767)),2)
  echo name," raw peak ",peak," gain ",gain
  writeFile(dir/name & ".wav",buf)

proc append*[N](pcm:var seq[float64],s:Utterance[N],loss=walls) =
  var v=voice(s,loss,seed)
  for i in 0..<s.duration: pcm.add v.nextSample()

