## Compile-Time Metaprogramming Neural Voice Director DSL (`castVoice` & `dialogueScene`).
##
## Raises neural TTS voice casting, beat-level acting direction, intra-line pacing
## choreography (`[pause ms]`, `[breath ms]`, `[split ms]`, `[rate r]...[/rate]`,
## `[slow]`, `[fast]`, `[soft]`, `[lean]`), compile-time pronunciation control
## (`{written|spoken}`, `pronounce "word" => "spoken"`, and heteronym linting),
## acoustic space placement, and word-level animation alignment into a strongly-typed,
## compile-time validated Nim DSL.

import std/[json, macros, math, strutils]

type
  TtsBackend* = enum
    tbQwenCloneAnchored = "qwen_clone_anchored"
    tbQwenVoiceDesign = "qwen_voice_design"
    tbQwenCustom = "qwen_custom"
    tbF5Clone = "f5_clone"
    tbGeminiTts = "gemini_tts"
    tbGrokTts = "grok_tts"

  VoiceRegister* = enum
    vrBass = "deep bass"
    vrBaritone = "baritone"
    vrTenor = "tenor"
    vrAlto = "alto"
    vrMezzo = "mezzo-soprano"
    vrSoprano = "soprano"

  AcousticSpace* = enum
    asDryStudio = "dry_studio"
    asCanteenBackTable = "canteen_back_table"
    asBrickStudy = "brick_study"
    asDowntownGlass = "downtown_glass"
    asCabinComms = "cabin_comms"

  BeatTone* = enum
    btNeutral = "natural, grounded conversational tone"
    btMeasured = "measured, unhurried, precise delivery with quiet restraint"
    btDryHumor = "warm-dry, understated humor with an observant glint"
    btBlunt = "direct, blunt, concrete phrasing with zero melodrama"
    btCalmAuthority = "calm, immaculate institutional poise with even cadence"
    btHarder = "firmer, sharper edge with controlled intensity and no shouting"
    btQuiet = "low, intimate, close-mic voice with gentle breath support"
    btUrgent = "focused, brisk, clipped delivery with restrained urgency"
    btReflective = "thoughtful, slightly slower, contemplative cadence"
    btWhisper = "hushed, breathy under-the-breath delivery"

  PronunciationRule* = object
    written*: string
    spoken*: string

  ExpectedWord* = object
    written*: string
    spoken*: string

  WordPauseOp* = object
    afterWordIdx*: int   ## 0-based index in `expectedWords` (-1 = leading pause)
    ms*: int             ## target pause duration in ms (60..4000)
    withBreath*: bool    ## insert subtle organic actor inhale during the pause

  SpanModOp* = object
    startWordIdx*: int   ## inclusive 0-based word index
    endWordIdx*: int     ## inclusive 0-based word index
    rate*: float64       ## local tempo multiplier (0.70..1.35; 1.0 = unchanged)
    gainDb*: float64     ## local micro-dynamics dB (-8.0..+6.0; 0.0 = unchanged)

  SpeechSegment* = object
    displayText*: string
    ttsText*: string
    geminiText*: string
    splitPauseAfterMs*: int
    splitBreath*: bool
    expectedWords*: seq[ExpectedWord]
    wordPauses*: seq[WordPauseOp]
    spanMods*: seq[SpanModOp]
    pronunciations*: seq[PronunciationRule]

  MoodAnchor* = object
    key*: string
    direction*: string
    anchorText*: string

  VoiceActor* = object
    id*: string
    age*: int
    gender*: string
    register*: VoiceRegister
    timbre*: string
    cadence*: string
    delivery*: string
    language*: string
    backend*: TtsBackend
    customSpeaker*: string
    grokSpeaker*: string
    refAudioPath*: string
    anchorText*: string
    moodAnchors*: seq[MoodAnchor]
    pan*: float64
    proximity*: float64
    seed*: int

  DialogueBeat* = object
    lineId*: string
    actorId*: string
    text*: string
    displayText*: string
    ttsText*: string
    geminiText*: string
    segments*: seq[SpeechSegment]
    tone*: BeatTone
    style*: string
    subtext*: string
    moodAnchor*: string
    backendOverride*: string
    xVectorOnly*: bool
    pace*: float64
    pauseAfterMs*: int
    overlapMs*: int
    gainDb*: float64
    whisper*: bool
    breathBefore*: bool
    emphasis*: seq[string]
    seed*: int

  DialogueScene* = object
    sceneName*: string
    space*: AcousticSpace
    scoreTrack*: string
    scoreStartSec*: float64
    scoreDuckDb*: float64
    scoreEnterLine*: string
    scoreFadeInSec*: float64
    strictPronunciation*: bool
    lexicon*: seq[PronunciationRule]
    actors*: seq[VoiceActor]
    beats*: seq[DialogueBeat]

  AlignedWord* = object
    word*: string
    startSec*: float64
    endSec*: float64

  AlignedBeat* = object
    index*: int
    lineId*: string
    actorId*: string
    text*: string
    wavPath*: string
    durationSec*: float64
    pauseAfterMs*: int
    overlapMs*: int
    matchScore*: float64
    words*: seq[AlignedWord]
    envelope50Hz*: seq[float64]

  AlignedScene* = object
    sceneName*: string
    space*: string
    sampleRate*: int
    beats*: seq[AlignedBeat]

const
  CommonHeteronyms* = [
    "read", "lead", "live", "wind", "tear",
    "bow", "row", "wound", "bass", "desert"
  ]

func fnv1a64*(s: string): uint64 =
  ## Deterministic FNV-1a 64-bit hash for stable scene and beat cache keys.
  var h: uint64 = 14695981039346656037'u64
  for ch in s:
    h = h xor uint64(ord(ch))
    h = h * 1099511628211'u64
  h

func isWordChar(c: char): bool {.inline.} =
  c in {'a'..'z', 'A'..'Z', '0'..'9', '\''}

func normWordToken(s: string): string =
  s.toLowerAscii().strip(chars = {'\''})

func tokenizeWords(s: string): seq[string] =
  var cur = ""
  for c in s:
    if isWordChar(c):
      cur.add c
    else:
      let w = normWordToken(cur)
      if w.len > 0:
        result.add w
      cur.setLen(0)
  let w = normWordToken(cur)
  if w.len > 0:
    result.add w

func lookupLexicon(word: string, lexicon: seq[PronunciationRule]): string =
  let lw = normWordToken(word)
  if lw.len == 0:
    return ""
  for rule in lexicon:
    if normWordToken(rule.written) == lw:
      return rule.spoken
  ""

func parseIntStrict(s: string): tuple[ok: bool, val: int] =
  let t = s.strip()
  if t.len == 0:
    return (false, 0)
  var v = 0
  for c in t:
    if c notin {'0'..'9'}:
      return (false, 0)
    v = v * 10 + (ord(c) - ord('0'))
  (true, v)

func parseFloatStrict(s: string): tuple[ok: bool, val: float64] =
  let t = s.strip()
  if t.len == 0:
    return (false, 0.0)
  var sign = 1.0
  var idx = 0
  if t[0] == '-':
    sign = -1.0
    idx = 1
  elif t[0] == '+':
    idx = 1
  if idx >= t.len:
    return (false, 0.0)
  var intPart = 0.0
  var fracPart = 0.0
  var fracDiv = 1.0
  var seenDot = false
  var seenDigit = false
  while idx < t.len:
    let c = t[idx]
    if c in {'0'..'9'}:
      seenDigit = true
      let d = float64(ord(c) - ord('0'))
      if seenDot:
        fracDiv *= 10.0
        fracPart += d / fracDiv
      else:
        intPart = intPart * 10.0 + d
    elif c == '.' and not seenDot:
      seenDot = true
    else:
      return (false, 0.0)
    inc idx
  if not seenDigit:
    return (false, 0.0)
  (true, sign * (intPart + fracPart))

func collapseSpaces(s: string): string =
  var prevSpace = true
  for c in s:
    if c in {' ', '\t', '\n', '\r'}:
      if not prevSpace:
        result.add ' '
        prevSpace = true
    else:
      result.add c
      prevSpace = false
  result = result.strip()

func performedCue*(geminiText: string): bool =
  ## True when the text asks the actor for a sound, such as a sigh or a laugh.
  ## A pause alone is silence.
  for cue in ["sigh", "chuckle", "laugh", "gasp", "cough", "groan", "grunt", "breath", "throat-clearing"]:
    if "<" & cue & ">" in geminiText: return true

func parseDirectedLine*(rawText: string, lexicon: seq[PronunciationRule] = @[]): tuple[
    displayText, ttsText, geminiText: string, segments: seq[SpeechSegment], err: string] =
  ## Compile-time & runtime parser for directed dialogue lines.
  ##
  ## Supported inline directives:
  ##   - `{written|spoken}`       : pronunciation override (e.g. `{read|red}`)
  ##   - `[pause 450]` / `[p 450]`: surgical word-boundary pause (60..4000 ms)
  ##   - `[breath 300]` / `[b 300]`: organic actor inhale + pause (120..4000 ms)
  ##   - `[split 520]` / `[s 520]`: hard breath-group split into separate TTS phrase
  ##   - `[split_breath 520]` / `[sb 520]`: hard split with subtle inhale before next phrase
  ##   - `[rate 0.86]...[/rate]`  : local clause tempo curve (0.70..1.35)
  ##   - `[slow]...[/slow]`       : shorthand for `[rate 0.86]`
  ##   - `[fast]...[/fast]`       : shorthand for `[rate 1.12]`
  ##   - `[soft]...[/soft]`       : local micro-dynamics (-2.4 dB)
  ##   - `[lean]...[/lean]`       : local micro-dynamics (+1.8 dB)
  var segs: seq[SpeechSegment] = @[]
  var cur = SpeechSegment()
  var openSpans: seq[tuple[tag: string, startWord: int, rate: float64, gainDb: float64]] = @[]

  proc flushWord(wordBuf: var string, seg: var SpeechSegment, lex: seq[PronunciationRule]) =
    if wordBuf.len == 0:
      return
    var spokenOverride = lookupLexicon(wordBuf, lex)
    if spokenOverride.len == 0 and wordBuf.len > 2 and wordBuf.toLowerAscii().endsWith("'s"):
      let baseWord = wordBuf[0 .. ^3]
      let baseSpoken = lookupLexicon(baseWord, lex)
      if baseSpoken.len > 0:
        spokenOverride = baseSpoken & "'s"
    let dispW = wordBuf
    let ttsW = if spokenOverride.len > 0: spokenOverride else: wordBuf
    seg.displayText.add dispW
    seg.ttsText.add ttsW
    seg.geminiText.add ttsW
    if spokenOverride.len > 0:
      seg.pronunciations.add PronunciationRule(written: dispW, spoken: spokenOverride)
    let wTok = normWordToken(dispW)
    let sToks = tokenizeWords(ttsW)
    if wTok.len > 0:
      seg.expectedWords.add ExpectedWord(
        written: wTok,
        spoken: if sToks.len > 0: sToks.join(" ") else: wTok
      )
    wordBuf.setLen(0)

  var i = 0
  var wordBuf = ""
  while i < rawText.len:
    let ch = rawText[i]
    if ch == '{':
      flushWord(wordBuf, cur, lexicon)
      let closeIdx = rawText.find('}', i + 1)
      if closeIdx < 0:
        return ("", "", "", @[], "Unclosed pronunciation override '{' in: " & rawText)
      let inner = rawText[i + 1 .. closeIdx - 1]
      let barIdx = inner.find('|')
      if barIdx < 0:
        return ("", "", "", @[], "Pronunciation override must use `{written|spoken}` syntax: {" & inner & "}")
      let written = inner[0 .. barIdx - 1].strip()
      let spoken = inner[barIdx + 1 .. ^1].strip()
      if written.len == 0 or spoken.len == 0:
        return ("", "", "", @[], "Empty written or spoken text in `{" & inner & "}`")
      cur.displayText.add written
      cur.ttsText.add spoken
      cur.geminiText.add spoken
      cur.pronunciations.add PronunciationRule(written: written, spoken: spoken)
      let wToks = tokenizeWords(written)
      let sToks = tokenizeWords(spoken)
      if wToks.len == 1:
        cur.expectedWords.add ExpectedWord(
          written: wToks[0],
          spoken: if sToks.len > 0: sToks.join(" ") else: wToks[0]
        )
      else:
        for idxW, wt in wToks:
          let st = if idxW < sToks.len: sToks[idxW] else: wt
          cur.expectedWords.add ExpectedWord(written: wt, spoken: st)
      i = closeIdx + 1
    elif ch == '[':
      flushWord(wordBuf, cur, lexicon)
      let closeIdx = rawText.find(']', i + 1)
      if closeIdx < 0:
        return ("", "", "", @[], "Unclosed pacing directive '[' in: " & rawText)
      let tagBody = rawText[i + 1 .. closeIdx - 1].strip()
      if tagBody.len == 0:
        return ("", "", "", @[], "Empty pacing directive `[]`")
      let parts = tagBody.splitWhitespace()
      let cmd = parts[0].toLowerAscii()
      case cmd
      of "sigh", "chuckle", "laugh", "gasp", "cough", "groan", "grunt":
        cur.geminiText.add " <" & cmd & "> "
      of "inhale":
        cur.geminiText.add " <breath> "
      of "throat":
        cur.geminiText.add " <throat-clearing> "
      of "short":
        cur.geminiText.add " <short pause> "
      of "long":
        cur.geminiText.add " <long pause> "
      of "pause", "p":
        if parts.len != 2:
          return ("", "", "", @[], "`[pause ms]` expects one integer argument, got: [" & tagBody & "]")
        let pMs = parseIntStrict(parts[1])
        if not pMs.ok or pMs.val < 60 or pMs.val > 4000:
          return ("", "", "", @[], "`[pause ms]` duration must be 60..4000 ms, got: " & parts[1])
        cur.wordPauses.add WordPauseOp(
          afterWordIdx: cur.expectedWords.len - 1,
          ms: pMs.val,
          withBreath: false
        )
        cur.geminiText.add(if pMs.val >= 550: " <long pause> " else: " <short pause> ")
      of "breath", "b":
        let msVal =
          if parts.len == 1: 280
          elif parts.len == 2:
            let pMs = parseIntStrict(parts[1])
            if not pMs.ok or pMs.val < 120 or pMs.val > 4000:
              return ("", "", "", @[], "`[breath ms]` duration must be 120..4000 ms, got: " & parts[1])
            pMs.val
          else:
            return ("", "", "", @[], "`[breath ms]` takes 0 or 1 integer argument")
        cur.wordPauses.add WordPauseOp(
          afterWordIdx: cur.expectedWords.len - 1,
          ms: msVal,
          withBreath: true
        )
        cur.geminiText.add " <breath> "
      of "split", "s", "split_breath", "sb":
        if openSpans.len > 0:
          return ("", "", "", @[], "Close span tag `[" & openSpans[^1].tag & "]` before `[" & tagBody & "]`")
        let withB = cmd in ["split_breath", "sb"]
        let msVal =
          if parts.len == 1: 420
          elif parts.len == 2:
            let pMs = parseIntStrict(parts[1])
            if not pMs.ok or pMs.val < 60 or pMs.val > 4000:
              return ("", "", "", @[], "`[split ms]` duration must be 60..4000 ms, got: " & parts[1])
            pMs.val
          else:
            return ("", "", "", @[], "`[split ms]` takes 0 or 1 integer argument")
        cur.displayText = collapseSpaces(cur.displayText)
        cur.ttsText = collapseSpaces(cur.ttsText)
        cur.geminiText = collapseSpaces(cur.geminiText)
        if cur.displayText.len == 0:
          return ("", "", "", @[], "`[" & tagBody & "]` cannot appear before any spoken words")
        cur.splitPauseAfterMs = msVal
        cur.splitBreath = withB
        segs.add cur
        cur = SpeechSegment()
      of "rate":
        if parts.len != 2:
          return ("", "", "", @[], "`[rate factor]` expects one float argument (0.70..1.35)")
        let rVal = parseFloatStrict(parts[1])
        if not rVal.ok or rVal.val < 0.70 or rVal.val > 1.35:
          return ("", "", "", @[], "`[rate factor]` must be in 0.70..1.35, got: " & parts[1])
        openSpans.add ("rate", cur.expectedWords.len, rVal.val, 0.0)
      of "slow":
        let r =
          if parts.len == 1: 0.86
          elif parts.len == 2:
            let rVal = parseFloatStrict(parts[1])
            if not rVal.ok or rVal.val < 0.70 or rVal.val > 1.0:
              return ("", "", "", @[], "`[slow factor]` must be in 0.70..1.0, got: " & parts[1])
            rVal.val
          else:
            return ("", "", "", @[], "`[slow]` takes 0 or 1 float argument")
        openSpans.add ("slow", cur.expectedWords.len, r, 0.0)
      of "fast":
        let r =
          if parts.len == 1: 1.12
          elif parts.len == 2:
            let rVal = parseFloatStrict(parts[1])
            if not rVal.ok or rVal.val < 1.0 or rVal.val > 1.35:
              return ("", "", "", @[], "`[fast factor]` must be in 1.0..1.35, got: " & parts[1])
            rVal.val
          else:
            return ("", "", "", @[], "`[fast]` takes 0 or 1 float argument")
        openSpans.add ("fast", cur.expectedWords.len, r, 0.0)
      of "soft":
        let db =
          if parts.len == 1: -2.4
          elif parts.len == 2:
            let gVal = parseFloatStrict(parts[1])
            if not gVal.ok or gVal.val < -8.0 or gVal.val > 0.0:
              return ("", "", "", @[], "`[soft dB]` must be in -8.0..0.0, got: " & parts[1])
            gVal.val
          else:
            return ("", "", "", @[], "`[soft]` takes 0 or 1 float argument")
        openSpans.add ("soft", cur.expectedWords.len, 1.0, db)
      of "lean":
        let db =
          if parts.len == 1: 1.8
          elif parts.len == 2:
            let gVal = parseFloatStrict(parts[1])
            if not gVal.ok or gVal.val < 0.0 or gVal.val > 6.0:
              return ("", "", "", @[], "`[lean dB]` must be in 0.0..6.0, got: " & parts[1])
            gVal.val
          else:
            return ("", "", "", @[], "`[lean]` takes 0 or 1 float argument")
        openSpans.add ("lean", cur.expectedWords.len, 1.0, db)
      of "/rate", "/slow", "/fast", "/soft", "/lean":
        let expectedTag = cmd[1 .. ^1]
        if openSpans.len == 0 or openSpans[^1].tag != expectedTag:
          return ("", "", "", @[], "Mismatched closing tag `[" & cmd & "]`")
        let sp = openSpans.pop()
        let endIdx = cur.expectedWords.len - 1
        if endIdx >= sp.startWord:
          cur.spanMods.add SpanModOp(
            startWordIdx: sp.startWord,
            endWordIdx: endIdx,
            rate: sp.rate,
            gainDb: sp.gainDb
          )
      else:
        return ("", "", "", @[], "Unknown pacing directive `[" & tagBody & "]`")
      i = closeIdx + 1
    elif isWordChar(ch):
      wordBuf.add ch
      inc i
    else:
      flushWord(wordBuf, cur, lexicon)
      cur.displayText.add ch
      cur.ttsText.add ch
      cur.geminiText.add ch
      inc i

  flushWord(wordBuf, cur, lexicon)
  if openSpans.len > 0:
    return ("", "", "", @[], "Unclosed pacing span `[" & openSpans[^1].tag & "]`")

  cur.displayText = collapseSpaces(cur.displayText)
  cur.ttsText = collapseSpaces(cur.ttsText)
  cur.geminiText = collapseSpaces(cur.geminiText)
  # A line may be nothing but a performed sound. Such a line stays one segment.
  if cur.displayText.len == 0 and (segs.len > 0 or not cur.geminiText.performedCue):
    return ("", "", "", @[], "Empty dialogue segment after directive parsing")
  segs.add cur

  var allDisp: seq[string] = @[]
  var allTts: seq[string] = @[]
  var allGem: seq[string] = @[]
  for s in segs:
    allDisp.add s.displayText
    allTts.add s.ttsText
    allGem.add s.geminiText
  (allDisp.join(" "), allTts.join(" "), allGem.join(" <long pause> "), segs, "")

func findAmbiguousHeteronyms*(rawText: string, lexicon: seq[PronunciationRule] = @[]): seq[string] =
  ## Scans raw directed dialogue text for un-disambiguated English heteronyms (like `read`,
  ## `lead`, `live`, `wind`, `tear`) outside `{written|spoken}` overrides and `lexicon`.
  var stripped = ""
  var i = 0
  while i < rawText.len:
    if rawText[i] == '{':
      let closeIdx = rawText.find('}', i + 1)
      if closeIdx < 0: break
      stripped.add ' '
      i = closeIdx + 1
    elif rawText[i] == '[':
      let closeIdx = rawText.find(']', i + 1)
      if closeIdx < 0: break
      stripped.add ' '
      i = closeIdx + 1
    else:
      stripped.add rawText[i]
      inc i

  for w in tokenizeWords(stripped):
    if lookupLexicon(w, lexicon).len > 0:
      continue
    if w in CommonHeteronyms and w notin result:
      result.add w

func validateActor*(a: VoiceActor): bool =
  ## Pure validation predicate usable both at compile time (`static`) and runtime.
  if a.id.len == 0 or a.timbre.len == 0 or a.anchorText.len == 0:
    return false
  if a.age < 5 or a.age > 105:
    return false
  if a.pan < -1.0 or a.pan > 1.0:
    return false
  if a.proximity < 0.05 or a.proximity > 1.0:
    return false
  true

func validateBeat*(b: DialogueBeat): bool =
  ## Pure validation predicate for directed dialogue beats.
  if b.actorId.len == 0 or b.text.strip().len == 0:
    return false
  if b.pace < 0.65 or b.pace > 1.35:
    return false
  if b.pauseAfterMs < 0 or b.pauseAfterMs > 8000:
    return false
  if b.overlapMs < 0 or b.overlapMs > 800:
    return false
  if b.gainDb < -18.0 or b.gainDb > 12.0:
    return false
  true

func buildCastingPrompt*(a: VoiceActor, extraDirection: string = ""): string =
  ## Lowers a typed `VoiceActor` casting bible into a natural-language neural TTS prompt.
  var parts: seq[string] = @[]
  let genderTxt = if a.gender.len > 0: a.gender else: "adult"
  parts.add "A " & $a.age & "-year-old " & genderTxt & " speaker with a " & $a.register & " voice"
  if a.timbre.len > 0:
    parts.add a.timbre
  if a.cadence.len > 0:
    parts.add a.cadence
  if a.delivery.len > 0:
    parts.add a.delivery
  if extraDirection.len > 0:
    parts.add extraDirection
  parts.add "Clean close-mic film dialogue, natural human breathing, zero theatrical exaggeration."
  parts.join(". ")

func buildDirectionPrompt*(a: VoiceActor, b: DialogueBeat): string =
  ## Compiles typed acting beats (`tone`, `subtext`, `whisper`, `emphasis`, `pace`) into a
  ## backend-ready neural TTS instruction prompt anchored to the character's casting bible.
  var cues: seq[string] = @[$b.tone]
  if b.whisper:
    cues.add "spoken softly almost under the breath"
  if b.breathBefore:
    cues.add "slight natural inhale before speaking"
  if b.pace < 0.90:
    cues.add "deliberate, unhurried pace"
  elif b.pace > 1.08:
    cues.add "slightly brisk, focused pace"
  if b.emphasis.len > 0:
    cues.add "subtle natural weight on '" & b.emphasis.join("', '") & "'"
  if b.subtext.len > 0:
    cues.add b.subtext
  buildCastingPrompt(a, cues.join("; "))

func toManifestJson*(scene: DialogueScene): string =
  ## Serializes a typed `DialogueScene` into the deterministic JSON manifest consumed by
  ## workstation neural TTS bridges (`Qwen3-TTS`, `F5-TTS`, etc.).
  var actorMap: seq[tuple[id: string, actor: VoiceActor]] = @[]
  var actorsArr = newJArray()
  for a in scene.actors:
    actorMap.add (a.id, a)
    var mObj = newJObject()
    for m in a.moodAnchors:
      mObj[m.key] = %*{
        "prompt": buildCastingPrompt(a, m.direction),
        "text": m.anchorText
      }
    actorsArr.add %*{
      "id": a.id,
      "age": a.age,
      "gender": a.gender,
      "register": $a.register,
      "language": if a.language.len > 0: a.language else: "English",
      "backend": $a.backend,
      "customSpeaker": a.customSpeaker,
      "grokSpeaker": a.grokSpeaker,
      "refAudioPath": a.refAudioPath,
      "castingPrompt": buildCastingPrompt(a),
      "anchorText": a.anchorText,
      "moodAnchors": mObj,
      "pan": a.pan,
      "proximity": a.proximity,
      "seed": a.seed
    }

  var lexArr = newJArray()
  for r in scene.lexicon:
    lexArr.add %*{"written": r.written, "spoken": r.spoken}

  var beatsArr = newJArray()
  for idx, b in scene.beats:
    var matchedActor = VoiceActor(id: b.actorId, age: 40, gender: "adult", register: vrBaritone,
      timbre: "clear", anchorText: b.text, pan: 0.0, proximity: 0.75, seed: 101)
    for pair in actorMap:
      if pair.id == b.actorId:
        matchedActor = pair.actor
        break
    let compiledPrompt = buildDirectionPrompt(matchedActor, b)
    let lineId = if b.lineId.len > 0: b.lineId else: "L" & align($(idx + 1), 3, '0')
    let segs =
      if b.segments.len > 0: b.segments
      else:
        let parsed = parseDirectedLine(b.text, scene.lexicon)
        parsed.segments
    let dispTxt = if b.displayText.len > 0: b.displayText else: b.text
    let ttsTxt = if b.ttsText.len > 0: b.ttsText else: dispTxt
    let gemTxt = if b.geminiText.len > 0: b.geminiText else: ttsTxt

    var segsArr = newJArray()
    var hashSig = b.actorId & "|" & b.text & "|" & ttsTxt & "|" & gemTxt & "|" & b.style & "|" & compiledPrompt & "|" & b.moodAnchor & "|" & $b.pace & "|" & $b.xVectorOnly
    for seg in segs:
      var ewArr = newJArray()
      for ew in seg.expectedWords:
        ewArr.add %*{"written": ew.written, "spoken": ew.spoken}
      var wpArr = newJArray()
      for wp in seg.wordPauses:
        wpArr.add %*{"afterWordIdx": wp.afterWordIdx, "ms": wp.ms, "withBreath": wp.withBreath}
        hashSig.add "|P:" & $wp.afterWordIdx & ":" & $wp.ms & ":" & $wp.withBreath
      var smArr = newJArray()
      for sm in seg.spanMods:
        smArr.add %*{"startWordIdx": sm.startWordIdx, "endWordIdx": sm.endWordIdx, "rate": sm.rate, "gainDb": sm.gainDb}
        hashSig.add "|M:" & $sm.startWordIdx & ":" & $sm.endWordIdx & ":" & $sm.rate & ":" & $sm.gainDb
      var prArr = newJArray()
      for pr in seg.pronunciations:
        prArr.add %*{"written": pr.written, "spoken": pr.spoken}
      hashSig.add "|S:" & seg.ttsText & ":" & seg.geminiText & ":" & $seg.splitPauseAfterMs & ":" & $seg.splitBreath
      segsArr.add %*{
        "displayText": seg.displayText,
        "ttsText": seg.ttsText,
        "geminiText": if seg.geminiText.len > 0: seg.geminiText else: seg.ttsText,
        "splitPauseAfterMs": seg.splitPauseAfterMs,
        "splitBreath": seg.splitBreath,
        "expectedWords": ewArr,
        "wordPauses": wpArr,
        "spanMods": smArr,
        "pronunciations": prArr
      }

    let beatHash = toHex(fnv1a64(hashSig))
    beatsArr.add %*{
      "lineId": lineId,
      "actorId": b.actorId,
      "text": dispTxt,
      "rawText": b.text,
      "ttsText": ttsTxt,
      "geminiText": gemTxt,
      "segments": segsArr,
      "tone": $b.tone,
      "style": b.style,
      "subtext": b.subtext,
      "moodAnchor": if b.moodAnchor.len > 0: b.moodAnchor else: "base",
      "backendOverride": b.backendOverride,
      "xVectorOnly": b.xVectorOnly,
      "compiledPrompt": compiledPrompt,
      "contentHash": beatHash,
      "pace": b.pace,
      "pauseAfterMs": b.pauseAfterMs,
      "overlapMs": b.overlapMs,
      "gainDb": b.gainDb,
      "whisper": b.whisper,
      "breathBefore": b.breathBefore,
      "emphasis": b.emphasis,
      "seed": if b.seed != 0: b.seed else: matchedActor.seed + idx * 13
    }

  let root = %*{
    "sceneName": scene.sceneName,
    "space": $scene.space,
    "scoreTrack": scene.scoreTrack,
    "scoreStartSec": scene.scoreStartSec,
    "scoreDuckDb": scene.scoreDuckDb,
    "scoreEnterLine": scene.scoreEnterLine,
    "scoreFadeInSec": if scene.scoreFadeInSec > 0.0: scene.scoreFadeInSec else: 2.0,
    "lexicon": lexArr,
    "actors": actorsArr,
    "beats": beatsArr
  }
  root.pretty()

proc parseAlignedScene*(jsonText: string): AlignedScene =
  ## Parses `<scene>_aligned.json` produced by the neural TTS + word-alignment bridge back
  ## into typed Nim structs for animation lip-sync, blinks, head turns, and foley timing.
  let node = parseJson(jsonText)
  result.sceneName = node.getOrDefault("sceneName").getStr("")
  result.space = node.getOrDefault("space").getStr("dry_studio")
  result.sampleRate = node.getOrDefault("sampleRate").getInt(48000)
  if node.hasKey("beats"):
    for b in node["beats"]:
      var ab = AlignedBeat(
        index: b.getOrDefault("index").getInt(0),
        lineId: b.getOrDefault("lineId").getStr(""),
        actorId: b.getOrDefault("actorId").getStr(""),
        text: b.getOrDefault("text").getStr(""),
        wavPath: b.getOrDefault("wavPath").getStr(""),
        durationSec: b.getOrDefault("durationSec").getFloat(0.0),
        pauseAfterMs: b.getOrDefault("pauseAfterMs").getInt(350),
        overlapMs: b.getOrDefault("overlapMs").getInt(0),
        matchScore: b.getOrDefault("matchScore").getFloat(1.0)
      )
      if b.hasKey("words"):
        for w in b["words"]:
          ab.words.add AlignedWord(
            word: w.getOrDefault("word").getStr(""),
            startSec: w.getOrDefault("startSec").getFloat(0.0),
            endSec: w.getOrDefault("endSec").getFloat(0.0)
          )
      if b.hasKey("envelope50Hz"):
        for v in b["envelope50Hz"]:
          ab.envelope50Hz.add v.getFloat(0.0)
      result.beats.add ab

func speechEnergyAt*(beat: AlignedBeat, localSec: float64): float64 =
  ## Linearly interpolates the 50 Hz speech RMS envelope at `localSec` (0.0 .. beat.durationSec)
  ## to drive smooth jaw/lip-sync motion or acoustic cues in animation code.
  if beat.envelope50Hz.len == 0 or localSec < 0.0:
    return 0.0
  let pos = localSec * 50.0
  let i0 = int(floor(pos))
  if i0 >= beat.envelope50Hz.len:
    return 0.0
  let i1 = min(beat.envelope50Hz.high, i0 + 1)
  let frac = pos - float64(i0)
  beat.envelope50Hz[i0] + frac * (beat.envelope50Hz[i1] - beat.envelope50Hz[i0])

# --- Nim Metaprogramming DSL Macros ---

macro castVoice*(actorIdent: untyped, body: untyped): untyped =
  ## Declarative compile-time verified actor casting DSL.
  var objFields = newNimNode(nnkObjConstr)
  objFields.add ident("VoiceActor")
  var hasId, hasLang, hasBackend, hasProx, hasSeed = false
  var moodExprs: seq[NimNode] = @[]

  for stmt in body:
    if stmt.kind == nnkAsgn and stmt.len == 2:
      let fname = stmt[0].strVal
      if fname == "id": hasId = true
      elif fname == "language": hasLang = true
      elif fname == "backend": hasBackend = true
      elif fname == "proximity": hasProx = true
      elif fname == "seed": hasSeed = true
      objFields.add newColonExpr(stmt[0], stmt[1])
    elif stmt.kind == nnkCall and stmt.len == 4 and stmt[0].strVal == "mood":
      let mk = stmt[1]
      let md = stmt[2]
      let mt = stmt[3]
      moodExprs.add quote do:
        MoodAnchor(key: `mk`, direction: `md`, anchorText: `mt`)
    else:
      error("castVoice expects `field = value` or `mood(key, direction, anchorText)`", stmt)

  if not hasId:
    objFields.add newColonExpr(ident("id"), newLit(actorIdent.strVal))
  if not hasLang:
    objFields.add newColonExpr(ident("language"), newLit("English"))
  if not hasBackend:
    objFields.add newColonExpr(ident("backend"), ident("tbQwenCloneAnchored"))
  if not hasProx:
    objFields.add newColonExpr(ident("proximity"), newLit(0.78))
  if not hasSeed:
    objFields.add newColonExpr(ident("seed"), newLit(101))

  var moodSeq = newNimNode(nnkPrefix)
  moodSeq.add ident("@")
  var moodBracket = newNimNode(nnkBracket)
  for me in moodExprs:
    moodBracket.add me
  moodSeq.add moodBracket
  objFields.add newColonExpr(ident("moodAnchors"), moodSeq)

  result = quote do:
    const `actorIdent`* = block:
      let actorVal = `objFields`
      doAssert validateActor(actorVal), "castVoice validation failed for " & actorVal.id
      actorVal

macro dialogueScene*(sceneIdent: untyped, body: untyped): untyped =
  ## Declarative compile-time verified dialogue directing DSL.
  ##
  ## Supports scene-level settings (`space`, `scoreTrack`, `scoreStartSec`, `scoreDuckDb`,
  ## `strictPronunciation`), pronunciation lexicon rules (`pronounce "word" => "spoken"`),
  ## and beat blocks with compile-time validated inline pacing & pronunciation markup:
  ##   say ActorIdent, "I {read|red} the report. [pause 480] [slow]Twice.[/slow]":
  ##     tone = btMeasured
  ##     pace = 0.96
  ##     pauseAfterMs = 420
  var spaceExpr = ident("asDryStudio")
  var scoreExpr = newLit("")
  var scoreStartExpr = newLit(0.0)
  var scoreDuckExpr = newLit(-17.0)
  var scoreEnterExpr = newLit("")
  var scoreFadeInExpr = newLit(2.0)
  var strictPronExpr = newLit(false)
  var strictPronConst = false
  var staticLexicon: seq[PronunciationRule] = @[]
  var lexExprs: seq[NimNode] = @[]
  var actorIdents: seq[NimNode] = @[]
  var seenActorNames: seq[string] = @[]
  var beatBlocks: seq[NimNode] = @[]
  let lexSym = genSym(nskLet, "sceneLex")

  for stmt in body:
    if stmt.kind == nnkAsgn and stmt.len == 2:
      let k = stmt[0].strVal
      case k
      of "space": spaceExpr = stmt[1]
      of "scoreTrack": scoreExpr = stmt[1]
      of "scoreStartSec": scoreStartExpr = stmt[1]
      of "scoreDuckDb": scoreDuckExpr = stmt[1]
      of "scoreEnterLine": scoreEnterExpr = stmt[1]
      of "scoreFadeInSec": scoreFadeInExpr = stmt[1]
      of "strictPronunciation":
        strictPronExpr = stmt[1]
        if stmt[1].kind == nnkIdent and stmt[1].strVal == "true":
          strictPronConst = true
      else:
        error("Unknown dialogueScene property: " & k, stmt)
    elif (stmt.kind == nnkCommand or stmt.kind == nnkCall) and stmt.len == 2 and stmt[0].strVal == "pronounce" and
         stmt[1].kind == nnkInfix and stmt[1].len == 3 and stmt[1][0].strVal == "=>":
      let wNode = stmt[1][1]
      let sNode = stmt[1][2]
      if wNode.kind in {nnkStrLit, nnkTripleStrLit} and sNode.kind in {nnkStrLit, nnkTripleStrLit}:
        staticLexicon.add PronunciationRule(written: wNode.strVal, spoken: sNode.strVal)
      lexExprs.add quote do:
        PronunciationRule(written: `wNode`, spoken: `sNode`)
    elif (stmt.kind == nnkCommand or stmt.kind == nnkCall) and stmt.len >= 3 and stmt[0].strVal == "say":
      let actorSym = stmt[1]
      let textExpr = stmt[2]
      let aName = actorSym.repr
      if aName notin seenActorNames:
        seenActorNames.add aName
        actorIdents.add actorSym

      # Compile-time validation of inline pacing directives & ambiguous English heteronyms!
      if textExpr.kind in {nnkStrLit, nnkTripleStrLit}:
        let rawLit = textExpr.strVal
        let parsedStatic = parseDirectedLine(rawLit, staticLexicon)
        if parsedStatic.err.len > 0:
          error("Voice Director DSL syntax error: " & parsedStatic.err, textExpr)
        let ambig = findAmbiguousHeteronyms(rawLit, staticLexicon)
        if ambig.len > 0:
          let msg = "Ambiguous English heteronym(s) [" & ambig.join(", ") &
                    "] — disambiguate inline with `{word|spoken}` (e.g. `{read|red}` or `{read|reed}`) or `pronounce`"
          if strictPronConst:
            error(msg, textExpr)
          else:
            warning(msg, textExpr)

      var beatConstr = newNimNode(nnkObjConstr)
      beatConstr.add ident("DialogueBeat")
      beatConstr.add newColonExpr(ident("actorId"), newDotExpr(actorSym, ident("id")))
      beatConstr.add newColonExpr(ident("text"), textExpr)

      var hasPace, hasPause, hasTone = false
      if stmt.len >= 4 and stmt[3].kind == nnkStmtList:
        for bStmt in stmt[3]:
          if bStmt.kind == nnkAsgn and bStmt.len == 2:
            let bk = bStmt[0].strVal
            if bk == "pace": hasPace = true
            elif bk == "pauseAfterMs": hasPause = true
            elif bk == "tone": hasTone = true
            beatConstr.add newColonExpr(bStmt[0], bStmt[1])
          else:
            error("say block expects `field = value` assignments", bStmt)
      if not hasPace:
        beatConstr.add newColonExpr(ident("pace"), newLit(1.0))
      if not hasPause:
        beatConstr.add newColonExpr(ident("pauseAfterMs"), newLit(360))
      if not hasTone:
        beatConstr.add newColonExpr(ident("tone"), ident("btNeutral"))

      let lineNo = stmt.lineInfoObj.line
      beatBlocks.add quote do:
        block:
          var beatVal = `beatConstr`
          let parsedRun = parseDirectedLine(beatVal.text, `lexSym`)
          doAssert parsedRun.err.len == 0,
            "Invalid directed line at line " & $`lineNo` & ": " & parsedRun.err
          beatVal.displayText = parsedRun.displayText
          beatVal.ttsText = parsedRun.ttsText
          beatVal.geminiText = parsedRun.geminiText
          beatVal.segments = parsedRun.segments
          doAssert beatVal.displayText.len > 0 or `actorSym`.backend in {tbGeminiTts, tbGrokTts},
            "Line " & $`lineNo` & " has no words. Only tbGeminiTts or tbGrokTts performs a sigh or laugh alone"
          doAssert validateBeat(beatVal),
            "Invalid dialogue beat at line " & $`lineNo` & " for actor " & beatVal.actorId
          beatVal
    else:
      error("dialogueScene expects scene properties, `pronounce \"w\" => \"s\"`, or `say Actor, \"text\": ...` blocks", stmt)

  var lexBracket = newNimNode(nnkBracket)
  for le in lexExprs:
    lexBracket.add le
  var lexSeq = newNimNode(nnkPrefix)
  lexSeq.add ident("@")
  lexSeq.add lexBracket

  var actorsBracket = newNimNode(nnkBracket)
  for aSym in actorIdents:
    actorsBracket.add aSym
  var actorsSeq = newNimNode(nnkPrefix)
  actorsSeq.add ident("@")
  actorsSeq.add actorsBracket

  var beatsBracket = newNimNode(nnkBracket)
  for bb in beatBlocks:
    beatsBracket.add bb
  var beatsSeq = newNimNode(nnkPrefix)
  beatsSeq.add ident("@")
  beatsSeq.add beatsBracket

  let sceneNameLit = newLit(sceneIdent.strVal)
  result = quote do:
    let `sceneIdent`* = block:
      let `lexSym`: seq[PronunciationRule] = `lexSeq`
      DialogueScene(
        sceneName: `sceneNameLit`,
        space: `spaceExpr`,
        scoreTrack: `scoreExpr`,
        scoreStartSec: `scoreStartExpr`,
        scoreDuckDb: `scoreDuckExpr`,
        scoreEnterLine: `scoreEnterExpr`,
        scoreFadeInSec: `scoreFadeInExpr`,
        strictPronunciation: `strictPronExpr`,
        lexicon: `lexSym`,
        actors: `actorsSeq`,
        beats: `beatsSeq`
      )
