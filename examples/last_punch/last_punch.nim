## The scene. Every word is in words.nim.
import ./words

scene lastPunch, breakwater, gt:
  mood dread
  camera watches, near = 13
  breakwater faces gt, apart = 9
  gt charges breakwater
  breakwater swings gt.head
  gt slips
  camera circles breakwater, near = 10, start = 60, sweep = 45
  gt strikes breakwater.knee
  gt strikes breakwater.chest, hard = 2
  breakwater falls
  holds 1.2
