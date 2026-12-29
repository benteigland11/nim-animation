## Standalone test suite for Ticket R (src/reader/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_reader -o:/tmp/nimbin_reader_run tests/reader/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_reader_rel -o:/tmp/nimbin_reader_run_rel tests/reader/run.nim

import std/[json, os, osproc, strutils, tables]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/reader/api

# 1. Compile-time port assignment check (SWARM.md Global Rule 3)
let checkReadShot: ports.ReadShot = api.readShot
doAssert not checkReadShot.isNil

proc issueToJsonLine(iss: Issue): string =
  let sev =
    case iss.severity
    of Severity.info: "info"
    of Severity.warning: "warning"
    of Severity.error: "error"
  let obj = %*{
    "version": 1,
    "severity": sev,
    "stage": iss.stage,
    "code": iss.code,
    "subject": string(iss.subject),
    "tick": int64(iss.tick),
    "source": {
      "path": iss.source.path,
      "line": iss.source.line,
      "column": iss.source.column
    },
    "message": iss.message,
    "hint": iss.hint
  }
  $obj

proc assertNoShotValue(rep: Report[Shot]) =
  doAssert rep.issues.len > 0
  doAssert string(rep.value.id) == ""
  doAssert rep.value.boxes.len == 0
  doAssert rep.value.events.len == 0

proc testTransferFixture() =
  let raw = readFile("contracts/transfer.json")
  let rep = checkReadShot(raw, "transfer.json")
  doAssert rep.issues.len == 0, "Expected clean transfer.json read, got: " & $rep.issues

  let shot = rep.value
  doAssert string(shot.id) == "transfer"
  doAssert shot.rate.num == 30'i32 and shot.rate.den == 1'i32
  doAssert shot.frames == 240'i32

  # Camera checks
  doAssert Vec3(shot.camera.eye) == [4.0'f32, 3.3'f32, 7.0'f32]
  doAssert Vec3(shot.camera.target) == [0.0'f32, 1.0'f32, 0.0'f32]
  doAssert Vec3(shot.camera.up) == [0.0'f32, 1.0'f32, 0.0'f32]
  doAssert abs(shot.camera.vfovRad - 0.62'f32) < 1e-6'f32
  doAssert abs(shot.camera.nearM - 0.1'f32) < 1e-6'f32
  doAssert abs(shot.camera.farM - 40.0'f32) < 1e-6'f32

  # Boxes
  doAssert shot.boxes.len == 3
  doAssert string(shot.boxes[0].id) == "cargo"
  doAssert string(shot.boxes[1].id) == "floor"
  doAssert string(shot.boxes[2].id) == "head"
  doAssert Vec3(shot.boxes[0].home) == [-1.0'f32, 0.3'f32, 0.0'f32]
  doAssert shot.boxes[0].extent == [0.8'f32, 0.6'f32, 0.6'f32]
  doAssert shot.boxes[0].albedo == [0.9'f32, 0.3'f32, 0.04'f32]

  # Normalized events & cumulative ticks (SPEC §6)
  doAssert shot.events.len == 12
  var absTicks = initTable[string, int64]()
  var evById = initTable[string, Event]()
  for ev in shot.events:
    let idStr = string(ev.id)
    let afterStr = string(ev.after)
    let baseTick = if afterStr.len == 0: 0'i64 else: absTicks[afterStr]
    absTicks[idStr] = baseTick + int64(ev.delta)
    evById[idStr] = ev

  doAssert absTicks["start"] == 0'i64
  doAssert absTicks["contact"] == 57600'i64
  doAssert absTicks["locked"] == 67200'i64
  doAssert absTicks["lift"] == 70400'i64
  doAssert absTicks["high"] == 118400'i64
  doAssert absTicks["cross"] == 134400'i64
  doAssert absTicks["arrive"] == 230400'i64
  doAssert absTicks["lower"] == 246400'i64
  doAssert absTicks["land"] == 294400'i64
  doAssert absTicks["release"] == 304000'i64
  doAssert absTicks["clear"] == 313600'i64
  doAssert absTicks["park"] == 361600'i64

  # Verify exact Edit B / contracts/issue.json Span for "lift": transfer.json:11:6
  let liftEv = evById["lift"]
  doAssert liftEv.source.path == "transfer.json"
  doAssert liftEv.source.line == 11'i32
  doAssert liftEv.source.column == 6'i32

  # Verify readShotWithSpans records exact line numbers for all collections
  let wsRep = api.readShotWithSpans(raw, "transfer.json")
  doAssert wsRep.issues.len == 0
  let spans = wsRep.value.spans
  doAssert spans.boxes.len == 3
  doAssert spans.boxes[0].line == 5'i32
  doAssert spans.boxes[1].line == 6'i32
  doAssert spans.boxes[2].line == 7'i32
  doAssert spans.events.len == 12
  doAssert spans.tracks.len == 5
  doAssert spans.tracks[0].line == 16'i32
  doAssert spans.tracks[4].line == 20'i32
  doAssert spans.bindings.len == 1
  doAssert spans.bindings[0].line == 22'i32
  doAssert spans.rate.line == 2'i32
  doAssert spans.camera.line == 3'i32

  # Verify Tracks & Bindings values
  doAssert shot.tracks.len == 5
  doAssert string(shot.tracks[0].target) == "head"
  doAssert string(shot.tracks[0].first) == "start"
  doAssert string(shot.tracks[0].last) == "contact"
  doAssert shot.bindings.len == 1
  doAssert string(shot.bindings[0].parent) == "head"
  doAssert string(shot.bindings[0].child) == "cargo"
  doAssert Vec3(shot.bindings[0].offset) == [0.0'f32, -0.4'f32, 0.0'f32]

  # Unreduced rate [60, 2] reduces to [30, 1] and \u escapes + -0 work cleanly
  let reducedText = raw.replace("[30, 1]", "[60, 2]").replace("\"transfer\"", "\"\\u0074ransfer\"").replace(",0]", ",-0]")
  let reducedRep = checkReadShot(reducedText, "reduced.json")
  doAssert reducedRep.issues.len == 0, "Expected clean reduced rate parse: " & $reducedRep.issues
  doAssert reducedRep.value.rate.num == 30'i32 and reducedRep.value.rate.den == 1'i32
  doAssert string(reducedRep.value.id) == "transfer"
  echo "[PASS] Checked-in contracts/transfer.json exact decode, normalized ticks, and spans (lift@11:6)"

proc testNonexistentEntityBoundary() =
  ## SWARM.md R: Keep reader errors distinct from planner errors.
  ## Syntactically valid references to nonexistent boxes must decode cleanly into Shot
  ## with exact spans so Planner (P) emits REF001 with accurate source context.
  let raw = readFile("contracts/transfer.json")
  let mutated = raw.replace("[\"head\",\"start\",\"contact\"", "[\"ghost_box\",\"start\",\"contact\"")
                   .replace("[\"head\",\"cargo\",\"locked\"", "[\"ghost_parent\",\"cargo\",\"locked\"")
  let rep = api.readShotWithSpans(mutated, "missing_entity.json")
  doAssert rep.issues.len == 0, "Reader must not emit READ001 for unresolved box references, got: " & $rep.issues
  doAssert string(rep.value.shot.tracks[0].target) == "ghost_box"
  doAssert string(rep.value.shot.bindings[0].parent) == "ghost_parent"
  doAssert rep.value.spans.tracks[0] == Span(path: "missing_entity.json", line: 16'i32, column: 6'i32)
  doAssert rep.value.spans.bindings[0] == Span(path: "missing_entity.json", line: 22'i32, column: 17'i32)
  echo "[PASS] Unresolved entity references handed to Planner with exact Spans (no false READ001)"

proc testNegativeCases(collectedIssues: var seq[Issue]) =
  let base = readFile("contracts/transfer.json")

  template expectCode(name: string, input: string, expectedCode: string, expectedStage: string, expectedLine: int32 = -1'i32) =
    let r = checkReadShot(input, name & ".json")
    assertNoShotValue(r)
    doAssert r.issues[0].code == expectedCode,
      name & ": expected " & expectedCode & ", got " & r.issues[0].code & " (" & r.issues[0].message & ")"
    doAssert r.issues[0].stage == expectedStage,
      name & ": expected stage " & expectedStage & ", got " & r.issues[0].stage
    doAssert r.issues[0].source.path == name & ".json"
    if expectedLine >= 0'i32:
      doAssert r.issues[0].source.line == expectedLine,
        name & ": expected line " & $expectedLine & ", got " & $r.issues[0].source.line
    collectedIssues.add(r.issues[0])

  # 1. Duplicate keys (root and nested)
  expectCode("dup_root_key",
    base.replace("\"frames\": 240,", "\"frames\": 240, \"frames\": 240,"),
    "READ001", "read", 2'i32)
  expectCode("dup_nested_key",
    base.replace("\"farM\":40", "\"farM\":40, \"farM\":50"),
    "READ001", "read", 3'i32)

  # 2. Trailing garbage (transfer.json has 23 lines ending with LF, so appended token starts on line 24)
  expectCode("trailing_garbage", base & "{\"extra\":1}", "READ001", "read", 24'i32)

  # 3. Unknown / redundant fields (root, camera, box)
  expectCode("unknown_root_field",
    base.replace("\"frames\": 240,", "\"frames\": 240, \"redundant\": true,"),
    "READ001", "read", 2'i32)
  expectCode("unknown_camera_field",
    base.replace("\"farM\":40", "\"farM\":40, \"fov\":60"),
    "READ001", "read", 3'i32)
  expectCode("unknown_box_field",
    base.replace("\"albedo\":[0.9,0.3,0.04]", "\"albedo\":[0.9,0.3,0.04],\"mass\":5"),
    "READ001", "read", 5'i32)

  # 4. Missing required field
  expectCode("missing_bindings",
    base.replace(",\n  \"bindings\": [[\"head\",\"cargo\",\"locked\",\"release\",[0,-0.4,0]]]", ""),
    "READ001", "read", 1'i32)

  # 5. Unsupported version
  expectCode("version_2", base.replace("\"version\": 1,", "\"version\": 2,"), "READ001", "read", 2'i32)
  expectCode("version_str", base.replace("\"version\": 1,", "\"version\": \"1\","), "READ001", "read", 2'i32)

  # 6. Bad vector / tuple lengths
  expectCode("bad_vec_box", base.replace("[-1,0.3,0]", "[-1,0.3]"), "READ001", "read", 5'i32)
  expectCode("bad_vec_cam", base.replace("[4,3.3,7]", "[4,3.3,7,1]"), "READ001", "read", 3'i32)
  expectCode("bad_rate_len", base.replace("[30, 1]", "[30, 1, 1]"), "READ001", "read", 2'i32)
  expectCode("bad_event_len", base.replace("[\"start\",\"\",0]", "[\"start\",\"\"]"), "READ001", "read", 10'i32)
  expectCode("bad_track_len",
    base.replace("[\"head\",\"start\",\"contact\",[-1,1.7,0],[-1,0.7,0]]", "[\"head\",\"start\",\"contact\",[-1,1.7,0]]"),
    "READ001", "read", 16'i32)

  # 7. Invalid UTF-8 & malformed JSON syntax
  expectCode("invalid_utf8", "{\"a\": \"\xFF\xFE\"}", "READ001", "read", 1'i32)
  expectCode("overlong_utf8", "{\"a\": \"\xC0\xAF\"}", "READ001", "read", 1'i32)
  expectCode("truncated_json", base[0 ..< 80], "READ001", "read")
  expectCode("trailing_comma", base.replace("\"farM\":40}", "\"farM\":40,}"), "READ001", "read", 3'i32)
  expectCode("unescaped_ctrl", base.replace("\"transfer\"", "\"trans\tfer\""), "READ001", "read", 2'i32)
  expectCode("lone_surrogate", base.replace("\"transfer\"", "\"\\uD800\""), "READ001", "read", 2'i32)
  expectCode("leading_zero", base.replace("\"frames\": 240,", "\"frames\": 0240,"), "READ001", "read", 2'i32)

  # 8. Nonfinite & overflowing numbers
  expectCode("nan_token", base.replace("0.62", "NaN"), "READ001", "read", 3'i32)
  expectCode("inf_token", base.replace("0.62", "Infinity"), "READ001", "read", 3'i32)
  expectCode("neginf_token", base.replace("0.62", "-Infinity"), "READ001", "read", 3'i32)
  expectCode("f64_overflow", base.replace("0.62", "1e400"), "READ001", "read", 3'i32)
  expectCode("f32_overflow", base.replace("0.62", "1e39"), "READ001", "read", 3'i32)
  expectCode("i64_overflow", base.replace("240", "99999999999999999999999"), "READ001", "read", 2'i32)
  expectCode("float_in_int", base.replace("\"frames\": 240,", "\"frames\": 240.5,"), "READ001", "read", 2'i32)

  # 9. Schema value constraints (ID pattern, extents, albedos, camera)
  expectCode("bad_id_upper", base.replace("\"cargo\"", "\"Cargo\""), "READ001", "read", 5'i32)
  expectCode("zero_extent", base.replace("[0.8,0.6,0.6]", "[0.8,0,0.6]"), "READ001", "read", 5'i32)
  expectCode("neg_albedo", base.replace("[0.9,0.3,0.04]", "[-0.1,0.3,0.04]"), "READ001", "read", 5'i32)
  expectCode("high_albedo", base.replace("[0.9,0.3,0.04]", "[1.2,0.3,0.04]"), "READ001", "read", 5'i32)
  expectCode("bad_vfov", base.replace("0.62", "3.141592653589793"), "READ001", "read", 3'i32)
  expectCode("zero_near", base.replace("\"nearM\":0.1", "\"nearM\":0"), "READ001", "read", 3'i32)

  # 10. Resource caps: nesting > 32, collection > 65536, input > 16 MiB
  let deepNest = repeat('[', 33) & repeat(']', 33)
  expectCode("nesting_33", deepNest, "READ001", "read", 1'i32)

  let overCollection = base.replace(
    "\"bindings\": [[\"head\",\"cargo\",\"locked\",\"release\",[0,-0.4,0]]]",
    "\"bindings\": [" & repeat("0,", 65536) & "0]"
  )
  expectCode("collection_65537", overCollection, "READ001", "read", 22'i32)

  let over16MiB = newString(api.MaxInputBytes + 1)
  expectCode("oversize_16mib", over16MiB, "READ001", "read", 1'i32)

  # 11. Clock / normalization diagnostics via Ticket T (exact codes & spans)
  expectCode("bad_rate_fps", base.replace("[30, 1]", "[300, 1]"), "TIME002", "plan", 2'i32)
  expectCode("missing_pred", base.replace("[\"contact\",\"start\",36]", "[\"contact\",\"ghost_ev\",36]"), "REF001", "plan", 10'i32)
  expectCode("dup_event_id", base.replace("[\"locked\",\"contact\",6]", "[\"contact\",\"start\",6]"), "REF001", "plan", 10'i32)
  expectCode("event_cycle",
    base.replace("[\"start\",\"\",0]", "[\"start\",\"park\",0]"),
    "TIME001", "plan")
  expectCode("event_past_frames",
    base.replace("[\"park\",\"clear\",30]", "[\"park\",\"clear\",500]"),
    "TIME002", "plan", 13'i32)

  echo "[PASS] All " & $collectedIssues.len & " adversarial negative tests (syntax, UTF-8, dup keys, schema, limits, clock/T)"

proc testSchemaValidationOfIssues(issues: seq[Issue]) =
  let tmpDir = joinPath(getTempDir(), "nim_anim_test_reader_" & $getCurrentProcessId())
  createDir(tmpDir)
  try:
    let jsonlPath = joinPath(tmpDir, "reader_issues.jsonl")
    var content = ""
    for iss in issues:
      content.add(issueToJsonLine(iss))
      content.add('\n')
    writeFile(jsonlPath, content)

    let pyCode = """
import json, sys, jsonschema
with open("contracts/diagnostic.schema.json", "r", encoding="utf-8") as f:
    schema = json.load(f)
validator = jsonschema.Draft202012Validator(schema)
count = 0
with open(sys.argv[1], "r", encoding="utf-8") as f:
    for line in f:
        validator.validate(json.loads(line))
        count += 1
assert count >= 35, f"expected >= 35 issues, got {count}"
print(f"jsonschema validated {count} reader/clock diagnostics cleanly")
"""
    let pyPath = joinPath(tmpDir, "check_diag.py")
    writeFile(pyPath, pyCode)
    let (output, exitCode) = execCmdEx("python3 " & quoteShell(pyPath) & " " & quoteShell(jsonlPath))
    doAssert exitCode == 0, "Diagnostic schema validation failed:\n" & output
    echo "[PASS] Independent jsonschema validation: " & output.strip()
  finally:
    if dirExists(tmpDir):
      removeDir(tmpDir)

proc main() =
  testTransferFixture()
  testNonexistentEntityBoundary()
  var collected: seq[Issue] = @[]
  testNegativeCases(collected)
  testSchemaValidationOfIssues(collected)
  echo "ALL READER TESTS PASSED"

main()
