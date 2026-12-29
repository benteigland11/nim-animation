## Nim animation compiler CLI entrypoint (SPEC §12).
## Compiles cleanly in --core profile without GL headers or libraries.

import std/[json, os]
import ./driver/[cli, protocol]

proc main() =
  try:
    let res = executeCli(commandLineParams())
    stdout.writeLine(res.stdoutLine)
    quit(ord(res.exitCode))
  except CatchableError as e:
    let iss = @[makeIssue(
      code = "IO001",
      stage = "export",
      message = "Unhandled internal exception: " & e.msg,
      hint = "Inspect stack trace and file an internal defect report."
    )]
    logStderr("internal fault: " & e.msg)
    let summary = buildSummaryJson("internal", ecInternal, iss, "none", "")
    stdout.writeLine($summary)
    quit(ord(ecInternal))

when isMainModule:
  main()
