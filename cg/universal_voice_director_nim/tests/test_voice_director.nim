import std/[json, strutils, unittest]
import ../src/voice_director_lib

castVoice Mentor:
  id = "mentor"
  age = 58
  gender = "male"
  register = vrBaritone
  timbre = "dry, grounded baritone"
  cadence = "measured academic cadence"
  delivery = "calm precision"
  anchorText = "Check the drift on the second channel before logging the reading."
  pan = -0.22
  proximity = 0.82
  seed = 101
  mood("firm", "controlled authority with a sharper edge", "Do not sign that report yet.")

castVoice Analyst:
  id = "analyst"
  age = 44
  gender = "female"
  register = vrAlto
  timbre = "clear, warm alto"
  cadence = "crisp everyday rhythm"
  anchorText = "The signal repeats every four intervals without variation."
  backend = tbQwenVoiceDesign
  grokSpeaker = "ara"
  pan = 0.25
  proximity = 0.80
  seed = 202

# A scene is exported, so it belongs at the top level.
dialogueScene sampleExchange:
  space = asBrickStudy
  scoreTrack = "demo_cue.mp3"
  scoreDuckDb = -16.5
  strictPronunciation = true
  pronounce "Calder" => "Call-der"

  say Analyst, "I {read|red} Calder's annex. [pause 420] [fast]Look at the spacing.[/fast]":
    lineId = "L001"
    tone = btDryHumor
    pace = 0.98
    pauseAfterMs = 340
    subtext = "pointing calmly at the readout"
    emphasis = @["spacing"]

  say Mentor, "Too regular for drift. [split 500] [soft]Check it again.[/soft]":
    lineId = "L002"
    tone = btMeasured
    moodAnchor = "firm"
    overlapMs = 60
    pauseAfterMs = 450
    breathBefore = true

suite "voice_director_lib":
  test "compile-time castVoice builds valid actors and casting prompts":
    check validateActor(Mentor)
    check validateActor(Analyst)
    let p = buildCastingPrompt(Mentor)
    check "58-year-old male" in p
    check "baritone" in p
    check Mentor.moodAnchors.len == 1
    check Mentor.moodAnchors[0].key == "firm"

  test "parseDirectedLine handles pronunciation overrides, pauses, breaths, splits, and span mods":
    let lex = @[PronunciationRule(written: "Calder", spoken: "Call-der")]
    let raw = "I {read|red} Calder's note. [pause 480] [slow]Twice.[/slow] [split_breath 550] [lean]Check the meter.[/lean]"
    let res = parseDirectedLine(raw, lex)
    check res.err.len == 0
    check res.segments.len == 2
    check res.displayText == "I read Calder's note. Twice. Check the meter."
    check "I red Call-der's note." in res.ttsText
    check res.segments[0].wordPauses.len == 1
    check res.segments[0].wordPauses[0].ms == 480
    check res.segments[0].wordPauses[0].afterWordIdx == 3
    check res.segments[0].spanMods.len == 1
    check res.segments[0].spanMods[0].rate < 0.90
    check res.segments[0].splitPauseAfterMs == 550
    check res.segments[0].splitBreath == true
    check res.segments[1].spanMods.len == 1
    check res.segments[1].spanMods[0].gainDb > 1.0

  test "parseDirectedLine lowers native vocalization cues to geminiText cleanly":
    let res = parseDirectedLine("[sigh] I {read|red} it. [short] [chuckle] Twice.")
    check res.err.len == 0
    check res.displayText == "I read it. Twice."
    check "<sigh>" in res.geminiText
    check "<short pause>" in res.geminiText
    check "<chuckle>" in res.geminiText
    check "I red it." in res.geminiText

  test "a line can be one performed sound without words":
    let sigh = parseDirectedLine("[sigh]")
    check sigh.err == ""
    check sigh.displayText == ""
    check sigh.geminiText == "<sigh>"
    check sigh.segments.len == 1
    check parseDirectedLine("[short]").err.len > 0
    check parseDirectedLine("").err.len > 0

  test "parseDirectedLine rejects malformed tags and out-of-range parameters":
    check parseDirectedLine("Hello [pause 10] world").err.len > 0
    check parseDirectedLine("Hello [rate 2.5]world[/rate]").err.len > 0
    check parseDirectedLine("Hello [slow]world").err.len > 0
    check parseDirectedLine("Hello {read} world").err.len > 0

  test "findAmbiguousHeteronyms flags bare heteronyms and ignores disambiguated ones":
    let amb1 = findAmbiguousHeteronyms("I read the report in the wind.")
    check "read" in amb1
    check "wind" in amb1
    let amb2 = findAmbiguousHeteronyms("I {read|red} the report in the {wind|wihnd}.")
    check amb2.len == 0

  test "dialogueScene macro lowers pacing segments, lexicon, and strict pronunciation checks":
    check sampleExchange.actors.len == 2
    check sampleExchange.beats.len == 2
    let manifestStr = sampleExchange.toManifestJson()
    let parsed = parseJson(manifestStr)
    check parsed["sceneName"].getStr() == "sampleExchange"
    check parsed["space"].getStr() == "brick_study"
    check parsed["lexicon"].len == 1
    check parsed["beats"][0]["text"].getStr() == "I read Calder's annex. Look at the spacing."
    check "I red" in parsed["beats"][0]["ttsText"].getStr()
    check parsed["beats"][0]["segments"][0]["wordPauses"][0]["ms"].getInt() == 420
    check parsed["beats"][1]["segments"].len == 2
    check parsed["beats"][1]["segments"][0]["splitPauseAfterMs"].getInt() == 500
    check parsed["beats"][1]["moodAnchor"].getStr() == "firm"
    check parsed["beats"][1]["overlapMs"].getInt() == 60
    check parsed["beats"][0]["contentHash"].getStr().len == 16
    check parsed["actors"][0]["backend"].getStr() == "qwen_voice_design"
    check parsed["actors"][0]["grokSpeaker"].getStr() == "ara"
    check parsed["actors"][1]["backend"].getStr() == "qwen_clone_anchored"
    check $tbGrokTts == "grok_tts"
    check $tbGeminiTts == "gemini_tts"

  test "parseAlignedScene and speechEnergyAt interpolate 50Hz RMS envelope":
    let sampleAligned = """
    {
      "sceneName": "demo",
      "space": "dry_studio",
      "sampleRate": 48000,
      "beats": [
        {
          "index": 0,
          "lineId": "L001",
          "actorId": "mentor",
          "text": "Hello world",
          "wavPath": "fake.wav",
          "durationSec": 0.06,
          "pauseAfterMs": 300,
          "overlapMs": 0,
          "matchScore": 1.0,
          "words": [
            {"word": "Hello", "startSec": 0.0, "endSec": 0.03},
            {"word": "world", "startSec": 0.03, "endSec": 0.06}
          ],
          "envelope50Hz": [0.0, 0.5, 1.0, 0.2]
        }
      ]
    }
    """
    let aligned = parseAlignedScene(sampleAligned)
    check aligned.sceneName == "demo"
    check aligned.beats.len == 1
    check aligned.beats[0].words.len == 2
    check abs(speechEnergyAt(aligned.beats[0], 0.01) - 0.25) < 1e-6
    check abs(speechEnergyAt(aligned.beats[0], 0.04) - 1.0) < 1e-6
    check speechEnergyAt(aligned.beats[0], -0.1) == 0.0

  test "validateActor and validateBeat reject out-of-range inputs":
    var badActor = Mentor
    badActor.pan = 1.8
    check not validateActor(badActor)
    var badBeat = DialogueBeat(actorId: "mentor", text: "Hi", pace: 2.5, pauseAfterMs: 200)
    check not validateBeat(badBeat)
