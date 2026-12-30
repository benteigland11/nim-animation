## Narrative Sound Design, Multi-Layer Recipes & Mix Compiler (`sculpt/soundmix`).
##
## Bridges `cg/universal_sound_story_nim` with `sculpt/story`, `sculpt/cue_sheet`,
## and `cg/universal_foley_sampler_nim` so one story plan and one cue sheet drive
## picture, physics, and a broadcast-audited 48 kHz stereo mix.
##
## Three compile-time metaprogramming layers:
##   1. `soundMix`           — Typed bus console (`{.pure.}` bus enum), independent hero
##                             LUFS mastering, spectral presence-band carving, pre-impact
##                             breaths, overlap voice leveling, peak-only lookahead limiter,
##                             and compile-time ducking DAG cycle detection.
##   2. `soundRecipe` /      — Multi-layer compound sound grammar (`layer`, `mirror`,
##      `catalogSoundRecipe`   `scatter`, `subPunch`) with bus + foley-catalog validation,
##                             band carving, pitch/pan trajectories & 20 ms RMS calibration.
##   3. `soundStory` /       — Narrative sound direction anchored directly to `sculpt/story`
##      `bindSoundStory`       beats (`lead`/`support`/`recede`/`drop`, postures, acoustic
##                             perspective, J/L-cuts, breaths, swells, audio motifs, and
##                             compile-time editorial linting via `soundNotes`/`approved`).

import std/[macros, math, os, strutils, tables]
import ./[story, cue_sheet]
import ../../cg/universal_sound_story_nim/src/sound_story_lib
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib
import ../../cg/universal_physical_foley_nim/src/physical_foley_lib

export sound_story_lib, physical_foley_lib
export foley_sampler_lib.bindFoleyCatalog, foley_sampler_lib.verifyAtomKeyCT,
       foley_sampler_lib.StereoPcm, foley_sampler_lib.FoleyBank

# =============================================================================
# 1. FoleyBank / StereoPcm Interop & Studio Atom Loader
# =============================================================================

func toMixStereo*(pcm: StereoPcm): MixStereo =
  ## Converts a `foley_sampler_lib.StereoPcm` stem into a `MixStereo` bus buffer.
  MixStereo(sampleRate: pcm.sampleRate, left: pcm.left, right: pcm.right)

func toStereoPcm*(pcm: MixStereo): StereoPcm =
  ## Converts a `MixStereo` render back to `foley_sampler_lib.StereoPcm`.
  StereoPcm(sampleRate: pcm.sampleRate, left: pcm.left, right: pcm.right)

func registerSynthAtom*(bank: var SoundBank, name: string, samples: seq[float64], sampleRate = 48000) =
  ## Registers a procedurally synthesized copyright-free dry mono buffer into `bank`.
  bank.registerAtom(SoundAtom(name: name, sampleRate: sampleRate, samples: samples))

func addFoleyBank*(dest: var SoundBank, src: FoleyBank) =
  ## Copies atoms from a `foley_sampler_lib.FoleyBank` into a `SoundBank` (under both
  ## full `"pack/atom"` keys and short `"atom"` stems).
  for k, a in src.atoms.pairs:
    let sa = SoundAtom(name: k, sampleRate: a.sampleRate, samples: a.samples)
    dest.registerAtom(sa)
    let slash = k.rfind('/')
    if slash >= 0 and slash + 1 < k.len:
      let shortName = k[slash + 1 .. ^1]
      if not dest.hasAtom(shortName):
        dest.registerAtom(SoundAtom(name: shortName, sampleRate: a.sampleRate, samples: a.samples))

proc loadStudioSoundBank*(libRoot = "departments/sound-design/foley_lib",
                          extraDirs: openArray[string] = @[]): SoundBank =
  ## Loads curated 48 kHz dry WAV atoms from `departments/sound-design/foley_lib/`
  ## (under both `"pack/stem"` and `"stem"` keys) plus any optional extra shot folders.
  result = newSoundBank()
  for pack in ["mech", "cafe", "outdoors", "scifi"]:
    let pDir = libRoot / pack
    if dirExists(pDir):
      for kind, path in walkDir(pDir):
        if kind == pcFile and path.endsWith(".wav"):
          let stem = splitFile(path).name
          let atom = sound_story_lib.loadWavAtom(pack & "/" & stem, path)
          result.registerAtom(atom)
          if not result.hasAtom(stem):
            result.registerAtom(SoundAtom(name: stem, sampleRate: atom.sampleRate, samples: atom.samples))
  for dir in extraDirs:
    if dirExists(dir):
      for kind, path in walkDir(dir):
        if kind == pcFile and path.endsWith(".wav"):
          let stem = splitFile(path).name
          result.registerAtom(sound_story_lib.loadWavAtom(stem, path))

proc loadCc0SoundBank*(cc0Root = "departments/sound-design/foley_lib/cc0",
                       localRoot = "departments/sound-design/foley_lib/local"): SoundBank =
  ## Loads the programmatically verified CC0 / Public Domain real-microphone dry foley pack
  ## produced by `python3 departments/sound-design/ingest_cc0.py`, overlaid with any optional
  ## local packs in `foley_lib/local/` (e.g. Sonniss GDC or personal recordings).
  if not dirExists(cc0Root):
    raise newException(IOError,
      "Missing CC0 foley pack at '" & cc0Root &
      "'. Run: python3 departments/sound-design/ingest_cc0.py")
  result = newSoundBank()
  for rootDir in [cc0Root, localRoot]:
    if not dirExists(rootDir): continue
    for kind, pDir in walkDir(rootDir):
      if kind == pcDir:
        let pack = lastPathPart(pDir)
        for fk, path in walkDir(pDir):
          if fk == pcFile and path.endsWith(".wav"):
            let stem = splitFile(path).name
            let atom = sound_story_lib.loadWavAtom(pack & "/" & stem, path)
            result.registerAtom(atom)
            result.registerAtom(SoundAtom(name: stem, sampleRate: atom.sampleRate, samples: atom.samples))

# =============================================================================
# 2. CueSheet Bridge (Single-Source Physics/VFX -> SoundMix Impacts & Recipes)
# =============================================================================

func markImpactsFromCueSheet*(mixer: var SoundMixer, cs: CueSheet, busName: string,
                              kindFilter = "", minStrength = 0.05'f32) =
  ## Registers `CueSheet` impacts onto `busName` so `preImpact` breath ducking stays
  ## locked to physics/VFX timestamps without hand-copying timings.
  for imp in cs.impacts:
    if imp.strength < minStrength: continue
    if kindFilter.len > 0 and imp.kind != kindFilter: continue
    mixer.markImpact(busName, float64(imp.tSec), weight = clamp(float64(imp.strength), 0.25, 1.5))

func triggerOnCueImpacts*(mixer: var SoundMixer, bank: SoundBank, cs: CueSheet,
                          recipe: SoundRecipeSpec, kindFilter = "",
                          baseLevelDb = 0.0, panScale = 0.22,
                          minStrength = 0.05'f32, seed = 482'u64) =
  ## Triggers `recipe` on every matching `CueSheet` impact with automatic strength-to-dB
  ## scaling, spatial X-panning, and round-robin variation indexing.
  var idx = 0
  for imp in cs.impacts:
    if imp.strength < minStrength: continue
    if kindFilter.len > 0 and imp.kind != kindFilter: continue
    let sDb = baseLevelDb + gainToDb(max(0.05, float64(imp.strength)))
    let panEst = clamp(float64(imp.pos[0]) * panScale, -0.88, 0.88)
    mixer.triggerRecipe(bank, recipe, tSec = float64(imp.tSec), pan = panEst,
                        levelDb = sDb, variation = idx, seed = seed)
    inc idx

# =============================================================================
# 3. Compile-Time Single-Source `bindSoundStory` (Locked to `sculpt/story.Story`)
# =============================================================================

func beatSpanFromStory*(plan: Story, beatName: string): tuple[startSec, stopSec: float64, cut: bool] =
  ## Looks up a beat's timing and cut flag from a `sculpt/story.Story` plan (NimVM-safe!).
  let idx = plan.find(beatName)
  (startSec: plan.start(beatName), stopSec: plan.stop(beatName), cut: plan.beats[idx].cut)

macro bindSoundStory*(consoleType: untyped, storyPlanExpr: untyped, body: untyped): untyped =
  ## Single-source narrative sound direction anchored directly to a `sculpt/story.Story` plan:
  ##   - Every `beat "name":` pulls `startSec`, `stopSec`, and `cut` from `storyPlanExpr`
  ##     (zero duplicated timestamps!).
  ##   - Missing/renamed story beats fail at compile time inside `const`!
  ##   - Every bus is statically checked against `<ConsoleType>Bus`!
  ##   - Runs narrative editorial validation (`approved`) at compile time!
  body.expectKind nnkStmtList
  let stSym = genSym(nskVar, "boundSt")
  let busNamesSym = ident(consoleType.strVal & "BusNames")
  var stmts = newStmtList()

  for top in body:
    if top.kind notin {nnkCall, nnkCommand} or top[0].strVal != "beat" or top.len < 3:
      error("bindSoundStory expects `beat \"name\":` (timings come from the Story plan)", top)
    let nameNode = top[1]
    let blk = top[^1]
    blk.expectKind nnkStmtList
    let bSym = genSym(nskVar, "beatSpec")
    let spanSym = genSym(nskLet, "span")
    let bStmts = buildBeatStmts(bSym, consoleType, blk)
    stmts.add quote do:
      block:
        let `spanSym` = beatSpanFromStory(`storyPlanExpr`, `nameNode`)
        var `bSym` = SoundBeatSpec(
          name: `nameNode`,
          startSec: `spanSym`.startSec,
          stopSec: `spanSym`.stopSec,
          cut: `spanSym`.cut,
          posture: spDriving,
          perspective: persMedium
        )
        `bStmts`
        `stSym`.beats.add `bSym`

  result = quote do:
    block:
      var `stSym` = SoundStorySpec(title: `storyPlanExpr`.title)
      `stmts`
      approved(`stSym`, `busNamesSym`)

# =============================================================================
# 4. Compile-Time Catalog-Verified `catalogSoundRecipe` (Bus + Atom Enum Checked!)
# =============================================================================

proc resolveCatalogAtomList(catalogType, n: NimNode): NimNode =
  let arr = newNimNode(nnkBracket)
  arr.copyLineInfo(n)
  if n.kind == nnkBracket:
    for el in n:
      arr.add quote do: resolveAtomKey(`catalogType`, `el`)
  elif n.kind == nnkPrefix and n[0].strVal == "@" and n[1].kind == nnkBracket:
    for el in n[1]:
      arr.add quote do: resolveAtomKey(`catalogType`, `el`)
  else:
    arr.add quote do: resolveAtomKey(`catalogType`, `n`)
  result = prefix(arr, "@")

macro catalogSoundRecipe*(recipeIdent: untyped, consoleType: untyped,
                          catalogType: untyped, body: untyped): untyped =
  ## Compile-time dual-verified recipe DSL: checks BOTH bus identifiers against
  ## `<ConsoleType>Bus` AND every foley atom (enum identifier or string literal) against
  ## `catalogType` (generated by `bindFoleyCatalog`), with closest-match typo hints!
  body.expectKind nnkStmtList
  let rSym = genSym(nskVar, "recipe")
  let nameLit = newLit(recipeIdent.strVal)
  let busNamesSym = ident(consoleType.strVal & "BusNames")
  let busEnumTy = ident(consoleType.strVal & "Bus")
  var stmts = newStmtList()

  for top in body:
    if top.kind notin {nnkCall, nnkCommand}:
      error("catalogSoundRecipe expects `layer`, `mirror`, `scatter`, or `subPunch`", top)
    let kw = top[0].strVal
    let lSym = genSym(nskVar, "lyr")
    var lStmts = newStmtList()
    let blk = top[^1]
    blk.expectKind nnkStmtList

    case kw
    of "layer":
      if top.len < 3: error("layer expects: layer <atomOrList>:", top)
      let atomsNode = resolveCatalogAtomList(catalogType, top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkAtom, atoms: `atomsNode`, spanSec: 0.35,
          attackSec: 0.002, tailSec: 0.08, rmsCalibrated: true
        )
    of "mirror":
      if top.len < 3: error("mirror expects: mirror [<leftAtom>, <rightAtom>]:", top)
      let atomsNode = resolveCatalogAtomList(catalogType, top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkMirror, atoms: `atomsNode`, spanSec: 0.55,
          staggerSec: 0.012, spreadEnd: 0.45,
          attackSec: 0.018, tailSec: 0.25, rmsCalibrated: true
        )
    of "scatter":
      if top.len < 3: error("scatter expects: scatter [<atom1>, ...]:", top)
      let atomsNode = resolveCatalogAtomList(catalogType, top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkScatter, atoms: `atomsNode`, count: 6,
          windowSec: 0.70, curveExp: 1.30, spanSec: 0.24,
          spreadStart: 0.14, spreadEnd: 0.45, fadeDb: -8.0,
          attackSec: 0.003, tailSec: 0.14, rmsCalibrated: true
        )
    of "subPunch":
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkSubPunch, startHz: 62.0, endHz: 34.0,
          decaySec: 0.072, spanSec: 0.24, rmsCalibrated: true
        )
    else:
      error("Unknown catalogSoundRecipe layer kind '" & kw & "'", top)

    for line in blk:
      var k: string
      var v: NimNode
      if line.kind == nnkCall and line.len == 2 and line[0].kind == nnkIdent and line[1].kind == nnkStmtList and line[1].len == 1:
        k = line[0].strVal; v = line[1][0]
      elif line.kind in {nnkAsgn, nnkExprEqExpr} and line[0].kind == nnkIdent:
        k = line[0].strVal; v = line[1]
      elif line.kind in {nnkCommand, nnkCall} and line.len == 2 and line[0].kind == nnkIdent:
        k = line[0].strVal; v = line[1]
      else:
        error("Expected `key: value` directive", line)

      case k
      of "bus":
        if v.kind != nnkIdent: error("Expected typed bus identifier", v)
        let dot = newDotExpr(busEnumTy, v)
        dot.copyLineInfo(v)
        lStmts.add quote do:
          `lSym`.busName = $`dot`
      of "at":
        lStmts.add quote do:
          `lSym`.atSec = float64(`v`)
      of "stagger":
        lStmts.add quote do:
          `lSym`.staggerSec = float64(`v`)
      of "span":
        lStmts.add quote do:
          `lSym`.spanSec = float64(`v`)
      of "slice":
        lStmts.add quote do:
          `lSym`.sliceStartSec = float64(`v`)
      of "gainDb":
        lStmts.add quote do:
          `lSym`.gainDb = float64(`v`)
      of "fadeDb":
        lStmts.add quote do:
          `lSym`.fadeDb = float64(`v`)
      of "pitch":
        let arr = newNimNode(nnkBracket)
        if v.kind == nnkBracket:
          for el in v: arr.add quote do: float64(`el`)
        elif v.kind == nnkPrefix and v[0].strVal == "@" and v[1].kind == nnkBracket:
          for el in v[1]: arr.add quote do: float64(`el`)
        else:
          arr.add quote do: float64(`v`)
        let pNode = prefix(arr, "@")
        lStmts.add quote do:
          `lSym`.pitchCurve = `pNode`
      of "pan":
        let arr = newNimNode(nnkBracket)
        if v.kind == nnkBracket:
          for el in v: arr.add quote do: float64(`el`)
        elif v.kind == nnkPrefix and v[0].strVal == "@" and v[1].kind == nnkBracket:
          for el in v[1]: arr.add quote do: float64(`el`)
        else:
          arr.add quote do: float64(`v`)
        let pNode = prefix(arr, "@")
        lStmts.add quote do:
          `lSym`.panCurve = `pNode`
      of "spread":
        if v.kind == nnkInfix and v[0].strVal == "..":
          let s0 = v[1]; let s1 = v[2]
          lStmts.add quote do:
            `lSym`.spreadStart = float64(`s0`)
            `lSym`.spreadEnd = float64(`s1`)
        else:
          lStmts.add quote do:
            `lSym`.spreadEnd = float64(`v`)
      of "band":
        if v.kind != nnkInfix or v[0].strVal != "..":
          error("Expected frequency range `lo..hi`", v)
        let loN = v[1]; let hiN = v[2]
        lStmts.add quote do:
          `lSym`.loHz = float64(`loN`)
          `lSym`.hiHz = float64(`hiN`)
      of "attack":
        lStmts.add quote do:
          `lSym`.attackSec = float64(`v`)
      of "tail":
        lStmts.add quote do:
          `lSym`.tailSec = float64(`v`)
      of "count":
        lStmts.add quote do:
          `lSym`.count = int(`v`)
      of "window":
        lStmts.add quote do:
          `lSym`.windowSec = float64(`v`)
      of "curve":
        lStmts.add quote do:
          `lSym`.curveExp = float64(`v`)
      of "startHz":
        lStmts.add quote do:
          `lSym`.startHz = float64(`v`)
      of "endHz":
        lStmts.add quote do:
          `lSym`.endHz = float64(`v`)
      of "decay":
        lStmts.add quote do:
          `lSym`.decaySec = float64(`v`)
      of "texture":
        let tNode = resolveCatalogAtomList(catalogType, v)
        lStmts.add quote do:
          `lSym`.atoms = `tNode`
      of "rmsCalibrated":
        lStmts.add quote do:
          `lSym`.rmsCalibrated = bool(`v`)
      else:
        error("Unknown catalogSoundRecipe directive '" & k & "'", line)

    stmts.add quote do:
      block:
        var `lSym`: RecipeLayerSpec
        `lStmts`
        `rSym`.layers.add `lSym`

  result = quote do:
    const `recipeIdent`* = block:
      var `rSym` = SoundRecipeSpec(name: `nameLit`)
      `stmts`
      validateRecipe(`rSym`, `busNamesSym`)

# =============================================================================
# 5. Human-Readable Mix & Telemetry Summary
# =============================================================================

proc printSoundMixReport*(mix: MixStereo, story: SoundStorySpec,
                          busNames: openArray[string] = @[]) =
  ## Prints the spotting sheet, global mix clarity audit, and per-beat LUFS contrast table.
  echo formatSoundReport(story, busNames)
  let a = auditMix(mix)
  echo "Mix Audit: passed=", a.passed,
       "  peak=", formatFloat(a.peakDbfs, ffDecimal, 2), " dBFS",
       "  lufs=", formatFloat(a.integratedLufs, ffDecimal, 2),
       "  span=", formatFloat(a.dynamicSpanDb, ffDecimal, 1), " dB",
       "  busy=", formatFloat(a.busyRatio * 100.0, ffDecimal, 0), "%",
       "  clear=", formatFloat(a.clearHitsPerSec, ffDecimal, 1), "/s",
       "  clicks=", formatFloat(a.bareClicksPerSec, ffDecimal, 1), "/s"
  if a.warnings.len > 0:
    echo "  Warnings: ", a.warnings.join("; ")
  for ba in auditBeats(mix, story):
    echo "  beat ", alignLeft(ba.name, 14),
         " [", formatFloat(ba.startSec, ffDecimal, 2), "..", formatFloat(ba.stopSec, ffDecimal, 2), "s]",
         "  activeLufs=", align(formatFloat(ba.activeLufs, ffDecimal, 2), 6),
         "  peak=", align(formatFloat(ba.peakDbfs, ffDecimal, 2), 6), " dBFS",
         "  span=", formatFloat(ba.dynamicSpanDb, ffDecimal, 1), " dB"
