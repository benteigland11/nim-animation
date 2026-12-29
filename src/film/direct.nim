## The renderer sees source time only. Placement metadata is kept alongside passes.
import std/[json, strutils]
import reel_compiler_lib
import sculpt/contacts
import clock/api as clock
export reel_compiler_lib, contacts

func config*(plan: Schedule, slot, width, workers:int, draft:bool):Take =
  let p = plan.entries[slot].settings
  take(width,if draft: 1 else: p.samples, workers,if draft: 1 else: p.slices,
       height=width*5 div 12,fps=Rate(num:plan.fps.int32,den:1))

proc metadata*(plan: Schedule, f:int, cfg:Take):JsonNode =
  let (slot,local) = plan.index.locate(FilmFrame(f))
  let e = plan.entries[slot]
  let offset = plan.index.startAt(slot)-int(e.clip.first)
  let nominal = clock.tickAt(f,cfg.fps)
  if nominal.issues.len>0: raise newException(ValueError,nominal.issues[0].message)
  result = %*{"placement":e.clip.id,"source":e.clip.source,"filmFrame":f,
    "filmTick":int64(nominal.value),"sourceFrame":int(local),"span":e.span,
    "samples":cfg.samples,"ticks":[],"marks":[],"contacts":[]}
  for slice,center,t in exposureTicks(int(local),cfg):
    result["ticks"].add %int64(t)
    result["sourceTick"] = %int64(center)
  for m in e.marks:
    result["marks"].add %*{"name":m.id,"frame":offset+int(m.at),"span":m.span}
  for c in e.contacts:
    result["contacts"].add %*{"a":c.a,"b":c.b,"first":offset+int(c.first),
      "past":offset+int(c.past),"limit":c.tolerance,"span":c.span}

proc shoot*(film:auto, f:int, cfg:Take):RenderedFrame =
  let p = film.plan.index.locate(FilmFrame(f))
  if cfg.fps.num != film.plan.fps or cfg.fps.den != 1:
    raise newException(ValueError,"Rate mismatch")
  result = expose(film.callbacks[p.slot],int(p.local),cfg)
  result.cameraCue = film.plan.entries[p.slot].clip.id

func stem*(f:int):string = align($f,6,'0')
