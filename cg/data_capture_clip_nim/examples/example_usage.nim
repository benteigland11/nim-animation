import std/[math,strformat,strutils]
import ../src/capture_clip_lib

# A two-joint arm that swings once, written the way a capture studio exports it.
var text="""HIERARCHY
ROOT Shoulder
{
  OFFSET 0 0 0
  CHANNELS 6 Xposition Yposition Zposition Zrotation Yrotation Xrotation
  JOINT Hand
  {
    OFFSET 60 0 0
    CHANNELS 3 Zrotation Yrotation Xrotation
    End Site
    {
      OFFSET 8 0 0
    }
  }
}
MOTION
Frames: 120
Frame Time: 0.0166667
"""
for i in 0..<120:
  let t=i.float/60
  text.add &"0 140 0 0 {90*tanh((t-1)*8):.4f} 0 0 0 0\n"
let clip=readClip(text,unit=0.01)
let hand=clip.jointIndex("Hand")
for b in clip.bursts(hand,2.0):
  echo &"Swing from {b.start:.2f}s to {b.stop:.2f}s, {b.speed:.1f} m/s at {b.peak:.2f}s"
echo "Hand ends at ",clip.stanceAt(2).at[hand]
