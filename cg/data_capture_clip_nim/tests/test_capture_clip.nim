import std/[math,strutils,unittest]
import ../src/capture_clip_lib

const arm="""HIERARCHY
ROOT Base
{
  OFFSET 0 0 0
  CHANNELS 6 Xposition Yposition Zposition Zrotation Yrotation Xrotation
  JOINT Upper
  {
    OFFSET 0 10 0
    CHANNELS 3 Zrotation Yrotation Xrotation
    End Site
    {
      OFFSET 5 0 0
    }
  }
}
MOTION
"""
func near(a,b:Vec,slack=1e-6):bool =
  result=true
  for i in 0..2:
    if abs(a[i]-b[i])>slack:return false

suite "capture clip":
  test "joints, tips and units":
    let c=readClip(arm & "Frames: 2\nFrame Time: 0.5\n0 0 0 0 0 0 0 0 0\n0 0 4 90 0 0 90 0 0\n",0.1)
    check c.joints.len==2 and c.columns==9
    check abs(c.seconds-0.5)<1e-9
    let a=c.stanceAt(0)
    check near(a.at[1],[0.0,1,0]) and near(a.tip[1],[0.5,1,0])
    let b=c.stanceAt(0.5)
    check near(b.at[1],[-1.0,0,0.4]) and near(b.tip[1],[-1.5,0,0.4],1e-6)
    check c.jointIndex("upper")==1
    expect KeyError:discard c.jointIndex("tail")
  test "angles blend the short way":
    let c=readClip(arm & "Frames: 2\nFrame Time: 1\n0 0 0 0 0 0 170 0 0\n0 0 0 0 0 0 -170 0 0\n")
    check near(c.stanceAt(0.5).tip[1],[-5.0,10,0],1e-5)
  test "time is clamped":
    let c=readClip(arm & "Frames: 1\nFrame Time: 1\n1 2 3 0 0 0 0 0 0\n")
    check near(c.stanceAt(-4).at[0],[1.0,2,3]) and near(c.stanceAt(9).at[0],[1.0,2,3])
  test "strokes are found with their speed":
    # The base drifts at 1 m/s while the tip joint swings out and back once.
    var body=""
    const n=240
    for i in 0..<n:
      let t=i.float/120
      let bend=90*exp(-pow((t-1)/0.12,2))
      body.add "$1 0 0 $2 0 0 0 0 0\n" % [$t,$bend]
    let c=readClip(arm & "Frames: $1\nFrame Time: $2\n" % [$n,$(1/120)] & body,0.1)
    let hits=c.bursts(1,2.0,relativeTo=0)
    check hits.len==2 # Out, then back.
    check hits[0].peak<1 and hits[1].peak>1
    check hits[0].start<hits[0].peak and hits[0].stop>hits[0].peak
    check abs(hits[0].speed-hits[1].speed)<0.5
    check c.bursts(1,2.0,relativeTo=0,first=1.0).len==1
    check c.bursts(1,99.0).len==0
  test "broken files say where":
    expect ValueError:discard readClip("HIERARCHY\nROOT A\n{\n")
    expect ValueError:discard readClip(arm & "Frames: 2\nFrame Time: 1\n0 0 0 0 0 0 0 0 0\n")
    expect ValueError:discard readClip(arm & "Frames: 1\nFrame Time: 1\n0 0 0\n")
    expect ValueError:discard readClip(arm.replace("Zrotation","Wrotation") & "Frames: 1\nFrame Time: 1\n")
    expect ValueError:discard readClip(arm,0)
