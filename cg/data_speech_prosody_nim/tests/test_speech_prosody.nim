import std/[unittest,math,random]
import speech_prosody_lib

func tone(frequency:float, rate:int):seq[float32] =
  for i in 0..<rate div 3:
    let phase=2*PI*frequency*i.float/rate.float
    result.add float32(0.4*sin(phase)+0.2*sin(phase*2))

suite "isolated voice contour":
  test "sample clock and pitch across rates":
    for rate in [16000,44100,48000]:
      for hz in [92.0,155.0,238.0,350.0]:
        let pcm=tone(hz,rate)
        let track=voiceFrames(pcm,rate)
        check track==voiceFrames(pcm,rate)
        check track.len==34
        check track[10].sample==rate div 10
        check abs(track[10].hz-hz)<2
        check track[10].clarity>0.95
        check abs(track[10].rms-0.316)<0.02
  test "silence, DC and unvoiced input":
    check voiceFrames([],48000).len==0
    var data=newSeq[float32](12000)
    for f in voiceFrames(data,48000):check f.hz==0
    for x in data.mitems:x=0.5
    check voiceFrames(data,48000)[10].hz==0
    var rng=initRand(921)
    for x in data.mitems:x=float32(rng.rand(1.0)-0.5)
    for f in voiceFrames(data,48000):check f.hz==0
  test "bad settings":
    expect ValueError:discard voiceFrames([],0)
    expect ValueError:discard voiceFrames([],48000,analysisRate=0)
    expect ValueError:discard voiceFrames([],48000,windowMs=4)
    expect ValueError:discard voiceFrames([NaN.float32],48000)
    expect ValueError:discard voiceFrames([2'f32],48000)
  test "little endian, padded metadata, malformed chunks":
    let header="RIFF\x32\0\0\0WAVEJUNK\1\0\0\0Z\0fmt \x10\0\0\0\1\0\1\0" &
      "\x80\xbb\0\0\0\x77\1\0\2\0\x10\0data\4\0\0\0"
    let bytes=header & "\0\x80\0\x40"
    let source=monoPcm16(bytes)
    check source.rate==48000
    check source.samples == @[-1'f32,0.5'f32]
    expect ValueError:discard monoPcm16(bytes[0..^2])
    var bad=bytes
    bad[16]='\x7f'
    expect ValueError:discard monoPcm16(bad)
    bad=bytes
    bad[32]='\2'
    expect ValueError:discard monoPcm16(bad)
