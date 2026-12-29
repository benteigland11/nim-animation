## Common image key for source-time renders. History-dependent finishes must
## supply their predecessor digest. Opaque sources are never silently reused.
import std/options
import cache/api, film/direct
export api

type
  TemporalInput* = enum independent, historyDependent, opaque

proc imageKey*(base:CacheKeyInput,local:int,cfg:Take,kind:TemporalInput,
               history="",filmTick:Option[Tick]=none(Tick)):string =
  if kind==opaque:
    raise newException(ValueError,"Opaque source requires direct rendering")
  if kind==historyDependent and not isValidSha256Hex(history):
    raise newException(ValueError,"Missing temporal predecessor digest")
  var key = base
  key.canonicalInputs.add [paramRate("fps",cfg.fps),paramInt("width",cfg.width),
    paramInt("height",cfg.height),paramInt("samples",cfg.samples),paramInt("slices",cfg.slices),
    paramFloat("shutter",cfg.shutter.toFloat64),paramString("temporal",$kind)]
  if kind==historyDependent: key.canonicalInputs.add paramString("predecessor",history)
  if filmTick.isSome: key.canonicalInputs.add paramInt("filmTick",int64(filmTick.get))
  for i,_,time in exposureTicks(local,cfg):
    key.canonicalInputs.add paramInt("time" & $i,int64(time))
  let r = computeCacheKey(key)
  if r.issues.len!=0: raise newException(ValueError,r.issues[0].message)
  r.value
