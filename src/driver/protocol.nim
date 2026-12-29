## CLI exit codes, diagnostic ordering, JSONL encoding, and stdout/stderr protocol.
## Conforms to SPEC §12 and contracts/diagnostic.schema.json.

import std/json
import ../../contracts/v1
import ../output/api as outputApi

type
  ExitCode* = enum
    ecOk = 0
    ecInternal = 1
    ecBadInput = 2
    ecSemantic = 3
    ecCapability = 4
    ecRender = 5
    ecInspect = 6

  IssueCounts* = object
    info*: int
    warning*: int
    error*: int

const
  ProtocolVersion* = 1
  ValidStages* = ["read", "plan", "sample", "kernel", "layout", "render", "inspect", "export", "bake"]

proc stageRank*(stage: string): int =
  for i, s in ValidStages:
    if s == stage:
      return i
  ValidStages.len

proc severityString*(sev: Severity): string =
  outputApi.severityToString(sev)

proc makeIssue*(
    code, stage, message, hint: string,
    severity: Severity = Severity.error,
    subject: string = "",
    tick: int64 = -1'i64,
    source: Span = Span(path: "", line: 0, column: 0)
): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: severity,
    subject: Id(subject),
    source: source,
    tick: Tick(tick)
  )

proc countIssues*(issues: openArray[Issue]): IssueCounts =
  for iss in issues:
    case iss.severity
    of Severity.info: inc result.info
    of Severity.warning: inc result.warning
    of Severity.error: inc result.error

proc hasErrors*(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc sortIssues*(issues: openArray[Issue]): seq[Issue] =
  outputApi.sortIssues(issues)

proc encodeIssueJson*(issue: Issue): string =
  ## Delegates to Ticket O (`src/output/api.nim`, ports.Encode) for strict schema-compliant JSON.
  outputApi.encode(issue)

proc exitCodeForIssues*(issues: openArray[Issue]): ExitCode =
  ## Maps the earliest fatal error issue to SPEC §12 exit codes.
  let ordered = sortIssues(issues)
  for iss in ordered:
    if iss.severity != Severity.error:
      continue
    case iss.code
    of "CAP001":
      return ecCapability
    of "READ001":
      return ecBadInput
    of "REF001", "TIME001", "TIME002", "TIME003", "TRACK001", "BIND001",
       "MATH001", "KERN001", "KERN002", "LAYOUT001":
      return ecSemantic
    of "GL001", "NUM001", "IO001":
      return ecRender
    of "VIEW001", "CONTACT001":
      return ecInspect
    else:
      return ecInternal
  ecOk

proc buildSummaryJson*(
    command: string,
    exitCode: ExitCode,
    issues: openArray[Issue],
    backend: string,
    manifestPath: string,
    extra: JsonNode = nil
): JsonNode =
  let counts = countIssues(issues)
  let statusStr = if exitCode == ecOk: "ok" else: "failed"
  result = %*{
    "version": ProtocolVersion,
    "command": command,
    "status": statusStr,
    "exitCode": ord(exitCode),
    "issues": {
      "info": counts.info,
      "warning": counts.warning,
      "error": counts.error
    },
    "backend": backend,
    "manifest": manifestPath
  }
  if extra != nil and extra.kind == JObject:
    for k, v in extra:
      if not result.hasKey(k):
        result[k] = v

proc logStderr*(msg: string) =
  stderr.writeLine("[anim] " & msg)
