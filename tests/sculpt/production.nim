## Import boundaries and manifests are tested in both build channels.
import std/[os, json, tempfiles]
import sculpt/production
const preset = take(16, 1, 1, height=12).finalRender
static:
  doAssert preset.renderChannel == (when defined(sculptDevelopment): RenderChannel.development
                                    else: RenderChannel.production)
  doAssert declared(prepareCast) and declared(hearOut) and declared(addReaction)
  doAssert declared(recordedSpeech) and declared(recordedTrack) and declared(RecordedSpeech)
  doAssert declared(ensembleTargets) and declared(carrySpeech)

when defined(sculptDevelopment):
  import sculpt/development
  static:
    doAssert declared(openRenderer) and declared(dualSurface) and declared(hipDenoise)
    doAssert declared(expressiveSpeech) and declared(bindDentition)
    doAssert declared(settledPlan) and declared(dialoguePlan) and declared(Temperament)
    doAssert declared(ActorProfile) and declared(feeling) and declared(during)
    doAssert declared(bakeCheeks) and declared(refineSubject)
    doAssert declared(holdFocus) and declared(portraitBand)
    doAssert finalRender().nativeDelivery().renderChannel == RenderChannel.development
else:
  static:
    doAssert not declared(bakeCheeks) and not declared(addCheeks)
    doAssert not declared(holdFocus) and not declared(portraitBand)
    doAssert not declared(nativeDelivery) and not declared(refineSubject)
    doAssert not declared(expressiveSpeech) and not declared(bindDentition)
    doAssert not declared(settledPlan) and not declared(dialoguePlan) and not declared(Temperament)
    doAssert not declared(ActorProfile) and not declared(feeling) and not declared(during)
    doAssert not declared(renderGpu)
    doAssert not declared(openRenderer) and not declared(dualSurface) and not declared(hipDenoise)

const expected = preset.renderChannel

proc shot(t: Tick): Exposure =
  result = composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
  result.light = meshLights(0)
  let glow = vec3(0.21,0.15,0.32)
  result.art.put(root(),"glow",ball(0.4),enamel(glow,glow=glow))

let dir = createTempDir("sculpt-channel-", "-check")
try:
  doAssert shot.renderFinal(dir,0,1,preset) == 1
  let path = dir/"final.json"
  let spec = parseFile(path)
  doAssert spec["channel"].getStr == $expected
  doAssert spec["sensor"].getStr == "cinematic-2x"
  doAssert spec["history"].getStr == "cut-aware"
  doAssert shot.renderFinal(dir,0,1,preset,resume=true) == 0
  spec["channel"] = %(if expected == RenderChannel.production: "development" else: "production")
  writeFile(path,$spec)
  var refused = false
  try: shot.renderFinal(dir,0,1,preset,resume=true)
  except ValueError: refused = true
  doAssert refused and parseFile(path) == spec
  echo "PASS ",expected," import boundary and cross-channel resume protection"
finally:
  removeDir(dir)
