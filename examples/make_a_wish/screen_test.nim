## Screen test: one flame is the only light. Same lens and pose for each actor.
import std/[os, strutils, math]
import sculpt/[cinema, casting, tailoring, subtext, finalrender, effects]
import ../outskirts/[holds, principals, tovin, mira, nell, womenswear]

type Mood = enum rest, wish, blow, smile, stare
func face(m: Mood): Expression =
  case m
  of rest: result = expression()
  of wish: result = expression(blink = 1, smile = 0.16)
  of blow:
    result = expression(blink = 0.1, purse = 0.95, jaw = 0.10, narrow = 0.25)
    result[protrude] = 0.5
  of smile: result = expression(smile = 0.45, narrow = 0.2)
  of stare: result = expression(press = 0.4, frown = 0.35, narrow = 0.35)

proc portrait(actor: CastFace, m: Mood, t: Tick): Exposure =
  result = composeShot(t, worldPoint(0.34, -0.03, 0.80), worldPoint(0.02, -0.045, 0.06))
  result.photograph(lens(60, 24, 4), metres(0.80))
  result.light = meshLights(4)
  result.light.film = fmAgX
  result.light.exposure = 1.0
  result.art.put(root(), "flame", ball(1, 24, 16), enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(420, 190, 52)),
                 moveBy(0.0, -0.13, 0.30)*stretch(0.0042, 0.0125, 0.0042))
  let mark = worldPoint(0.0, -0.13, 0.30)
  let note = shiftFocus(mark, mark, 0, follow = 0.6).directLook(actor.role, t, face(m))
  result.art.dressTorso(root(), pullover, collar = note.body.collar)
  let load = hairLoad(contact = note.body.shoulderGuard())
  let first = result.art.pieces.len
  result.art.addReaction(root(), actor, note.body, note.mark, note.crown, load)
  result.art.settleHair(actor, first, load)

when isMainModule:
  let dir = paramStr(1)
  createDir(dir)
  let preset = take(paramStr(2).parseInt, 8, 12, height = paramStr(2).parseInt*9 div 16).finalRender
  let names = ["mira", "nell", "tovin", "vale", "corin", "solt"]
  let players = [miraSen, nellArvo, tovinRell, castList[edrinVale], castList[corinDace], castList[avenSolt]]
  for i, n in names:
    if paramCount() > 2 and n notin paramStr(3).split(','): continue
    let ready = preset.prepareCast([players[i]])
    for m in Mood:
      if paramCount() > 3 and $m notin paramStr(4).split(','): continue
      proc shot(t: Tick): Exposure = portrait(ready[0], m, t)
      discard edit(shot, @[]).renderGpuFinal(dir/n, m.ord, m.ord+1, getEnv("SCULPT_GPU", "7900 XTX"), preset,
        pipeline = true)
      echo n, " ", m
