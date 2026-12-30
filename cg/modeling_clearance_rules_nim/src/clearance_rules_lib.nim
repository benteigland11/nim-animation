## Symmetric collision tests over named components, independent of geometry.
## Cartesian assembly datum at the base, +X right, +Y up, +Z forward.
## Names are case sensitive. Times are nonnegative seconds including endpoints.
import std/strutils

type ClearanceRule* = object
  subjects, targets, joints: seq[string]
  first, last: float32

func checked(names: openArray[string], exact = false): seq[string] =
  for name in names:
    if name.len == 0 or name.strip != name or name in result or
        ('*' in name and (exact or name[^1] != '*' or name.count('*') != 1)):
      raise newException(ValueError, "Invalid or repeated assembly selector: " & name)
    result.add name

func guardPairs*(subjects: openArray[string], against: openArray[string] = ["*"],
                 joints: openArray[string] = [], fromSec = 0'f32,
                 throughSec = Inf.float32): ClearanceRule =
  ## Protect each subject against each target. A trailing * matches a prefix.
  ## Named joint exceptions apply to targets of this rule only. Other rules
  ## can require the same pair, for example at the closed stop.
  if subjects.len == 0 or against.len == 0 or
      not (fromSec >= 0 and fromSec < Inf and throughSec >= fromSec):
    raise newException(ValueError, "Expected two sets of names and an ordered time window")
  result = ClearanceRule(subjects: checked(subjects), targets: checked(against),
                         joints: checked(joints, true), first: fromSec, last: throughSec)

func matches(pattern, name: string): bool =
  if pattern[^1] != '*': return name == pattern
  if name.len < pattern.len - 1: return false
  for i in 0 ..< pattern.len - 1:
    if pattern[i] != name[i]: return false
  true

func selects(patterns: seq[string], name: string): bool =
  for pattern in patterns:
    if matches(pattern, name): return true

func covers(rule: ClearanceRule, a, b: string): bool =
  rule.subjects.selects(a) and b notin rule.joints and rule.targets.selects(b)

func needsCheck*(rules: openArray[ClearanceRule], a, b: string, seconds: float32): bool =
  ## Test an unordered pair of distinct components at a finite instant.
  if not (seconds >= 0 and seconds < Inf) or a.len == 0 or b.len == 0:
    raise newException(ValueError, "Expected named components and a valid time")
  if a == b: return false
  for rule in rules:
    if seconds >= rule.first and seconds <= rule.last and
        (rule.covers(a, b) or rule.covers(b, a)): return true

func validateRoster*(rules: openArray[ClearanceRule], names: openArray[string]) =
  ## Bind selectors once against the actual inventory before filtering any hits.
  ## An unmatched selector must never turn a typo into a clean test.
  if rules.len == 0: raise newException(ValueError, "No clearance rules")
  for rule in rules:
    for patterns in [rule.subjects, rule.targets, rule.joints]:
      for pattern in patterns:
        var found = false
        for name in names:
          if matches(pattern, name):
            found = true
            break
        if not found: raise newException(ValueError, "No assembly matches " & pattern)
    for joint in rule.joints:
      if not rule.targets.selects(joint):
        raise newException(ValueError, "Joint outside protected targets: " & joint)
    var active = false
    for a in names:
      if not rule.subjects.selects(a): continue
      for b in names:
        if a != b and rule.covers(a, b):
          active = true
          break
      if active: break
    if not active: raise newException(ValueError, "Rule selects no distinct pair")

iterator activeWindows*(rules:openArray[ClearanceRule], a,b:string,
                        first,last:float32):tuple[first,last:float32] =
  ## Intersect each matching rule with an inclusive interval in seconds.
  ## Windows can overlap. Never bridge a gap between disjoint rules.
  if not (first>=0 and first<=last and last<Inf) or a.len==0 or b.len==0:
    raise newException(ValueError,"Invalid clearance interval")
  if a!=b:
    for rule in rules:
      let lo=max(first,rule.first)
      let hi=min(last,rule.last)
      if lo<=hi and (rule.covers(a,b) or rule.covers(b,a)):
        yield (lo,hi)

func timeIndependent*(rules:openArray[ClearanceRule]):bool =
  ## Only permanent pair rules can be reused out of order without a clock.
  for rule in rules:
    if rule.first!=0 or rule.last!=Inf.float32:return false
  true
