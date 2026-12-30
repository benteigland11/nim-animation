import std/unittest
import clearance_rules_lib

suite "Assembly clearance rules":
  const rules = [guardPairs(["panel"], joints = ["hinge"]),
                 guardPairs(["hinge"], ["panel"], throughSec = 0),
                 guardPairs(["pin*"], ["rim"], fromSec = 0.5, throughSec = 1)]
  test "swap order, joint exception and scoped override":
    rules.validateRoster(["hinge", "panel", "pin1", "rim"])
    check rules.needsCheck("hinge", "panel", 0)
    check not rules.needsCheck("panel", "hinge", 0.01)
    check rules.needsCheck("hinge2", "panel", 1)
    check not rules.needsCheck("panel", "panel", 1)
  test "inclusive window, prefix and unselected contacts":
    for t in [0.5'f32, 1]:
      check rules.needsCheck("rim", "pin2", t)
      check rules.needsCheck("pin2", "rim", t)
    check not rules.needsCheck("rim", "spindle", 0.5)
    check not rules.needsCheck("pin2", "rim", 0.49)
    check not rules.needsCheck("pin2", "rim", 1.01)
    expect ValueError: discard rules.needsCheck("rim","pin2",NaN.float32)
  test "reject missing or ineffective rules":
    expect ValueError: rules.validateRoster(["hinge", "panel", "rim"])
    expect ValueError: rules.validateRoster(["panel", "pin1", "rim"])
    expect ValueError: [guardPairs(["one"])].validateRoster(["one"])
    expect ValueError: [guardPairs(["one"],["two"],["three"])].validateRoster(["one","two","three"])
    expect ValueError: discard guardPairs(["a"], joints = ["*"])
    expect ValueError: discard guardPairs(["a","a"])
    expect ValueError: discard guardPairs(["a*b"])
    expect ValueError: discard guardPairs(["a"], fromSec = 1, throughSec = 0)

suite "Time windows":
  test "clip both boundaries and preserve disjoint windows":
    let rules=[guardPairs(["a"],throughSec=1),guardPairs(["b"],fromSec=2)]
    var intervals:seq[(float32,float32)]
    for interval in rules.activeWindows("b","a",1,3):intervals.add interval
    check intervals == @[(1'f32,1'f32),(2'f32,3'f32)]
    for interval in rules.activeWindows("a","b",1.1,1.9):check false
    expect ValueError:
      for interval in rules.activeWindows("a","b",2,1):discard
  test "distinguish permanent guards from clocked releases":
    check [guardPairs(["a"])].timeIndependent
    check not [guardPairs(["a"],fromSec=1)].timeIndependent
    check not [guardPairs(["a"],throughSec=0)].timeIndependent
