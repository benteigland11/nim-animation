## Checks the machine-wide GPU slot limit (sculpt/gpu_slots).
## Uses the slot code directly, without touching the GPU, in a private slot directory.
## With no arguments it runs every check and prints PASS or fails.
## Helper modes (the checks relaunch this program in them):
##   hold <seconds>    take a slot and keep it
##   child <seconds>   take a slot, then run "hold" as a child and wait for it
##   execchild         take a slot, then exec a shell that lists its open slot fds
##   fail              take a slot, report a failed GPU init, then report again
import std/[os, strutils, osproc, posix, times, streams]

when defined(animWithGl):
  import ../../src/sculpt/gpu_slots
else:
  import ../../src/sculpt/gpu_slots

proc stamp(msg: string) =
  echo getpid(), " ", formatFloat(epochTime(), ffDecimal, 2), " ", msg
  stdout.flushFile()

proc slotHolders(dir: string): seq[string] =
  for kind, p in walkDir("/proc", relative = true):
    if kind != pcDir or p.len == 0 or not p.allCharsInSet(Digits): continue
    try:
      for _, fd in walkDir("/proc" / p / "fd", relative = true):
        if expandSymlink("/proc" / p / "fd" / fd).startsWith(dir / "slot") and p notin result:
          result.add p
    except CatchableError: discard

proc runChecks() =
  let dir = getTempDir() / ("sculpt-gpu-slots-test-" & $getpid())
  removeDir(dir)
  putEnv("SCULPT_GPU_SLOT_DIR", dir)
  putEnv("SCULPT_GPU_SLOTS", "4")
  delEnv("SCULPT_GPU_SLOT_HELD")
  let me = getAppFilename()
  proc launch(args: seq[string]): Process =
    startProcess(me, args = args, options = {poStdErrToStdOut})
  proc errors(p: Process): string = p.outputStream.readAll()

  # Six processes, limit 4: four run, two wait; SIGKILL one holder lets a waiter start.
  var ps: seq[Process]
  for i in 0..<6:
    ps.add launch(@["hold", if i < 4: "14" else: "2"])
    sleep(400)
  sleep(2500)
  var running: seq[string]
  for p in ps:
    if p.running: running.add $p.processID
  let held = slotHolders(dir)
  doAssert held.len == 4, "expected 4 slots held, got " & $held.len
  doAssert running.len == 6, "expected 2 processes waiting, running=" & $running
  let victim = ps[0].processID
  doAssert kill(Pid(victim), SIGKILL) == 0
  sleep(2500)
  var runningAfter = 0
  for p in ps:
    if p.running: inc runningAfter
  doAssert runningAfter == 4, "after SIGKILL expected 3 holders + 1 waiter, running=" & $runningAfter
  var waited = 0
  for i, p in ps:
    let code = p.waitForExit()
    let err = p.outputStream.readAll()
    if i == 0: doAssert code in [SIGKILL.int, 128 + SIGKILL.int], "victim exit " & $code
    else: doAssert code == 0, "exit " & $code & ": " & err
    if i >= 4:
      doAssert "waiting for a free GPU slot. 4 of 4 slots are taken" in err, err
      doAssert "PID" in err, err
      doAssert "do not kill or relaunch" in err, err
      doAssert "starting this render" in err, err
      inc waited
    else:
      doAssert "Sculpt GPU slots" notin err, "holder printed: " & err
    p.close()
  doAssert waited == 2
  echo "PASS six processes, limit 4: 4 ran, 2 waited, SIGKILL of holder ", victim, " let a waiter start"

  # A parent holding a slot that waits for a GPU child must not deadlock.
  var hs: seq[Process]
  for i in 0..<3: hs.add launch(@["hold", "8"])
  sleep(1500)
  let t0 = epochTime()
  let parent = launch(@["child", "1"])
  let pcode = parent.waitForExit(timeout = 30_000)
  let perr = parent.outputStream.readAll()
  doAssert pcode == 0, "parent/child exit " & $pcode
  doAssert epochTime() - t0 < 7, "child waited on its parent"
  doAssert "child exit=0 child_held_own_slot=false" in perr, perr
  parent.close()
  for h in hs:
    doAssert h.waitForExit() == 0
    h.close()
  echo "PASS parent holding a slot, all slots busy: its GPU child went ahead instead of deadlocking"

  # Slot fd is close-on-exec.
  let ex = launch(@["execchild"])
  let exout = ex.outputStream.readAll()
  doAssert ex.waitForExit() == 0
  doAssert "child-fds-checked" in exout and "leaked" notin exout, exout
  ex.close()
  echo "PASS slot file descriptor is close-on-exec"

  # A failed GPU init gives the slot back.
  let f = launch(@["fail"])
  let fout = f.outputStream.readAll()
  doAssert f.waitForExit() == 0
  doAssert "acquired held=true" in fout and "after failed init held=false" in fout, fout
  f.close()
  doAssert slotHolders(dir).len == 0
  echo "PASS failed GPU init releases the slot"

  # SCULPT_GPU_SLOTS override.
  putEnv("SCULPT_GPU_SLOTS", "2")
  var two: seq[Process]
  for i in 0..<3: two.add launch(@["hold", "3"])
  sleep(1500)
  doAssert slotHolders(dir).len == 2
  var thirdErr = ""
  for p in two:
    doAssert p.waitForExit() == 0
    let e = p.errors()
    if "waiting" in e: thirdErr = e
    p.close()
  doAssert "2 of 2 slots are taken" in thirdErr, thirdErr
  putEnv("SCULPT_GPU_SLOTS", "4")
  echo "PASS SCULPT_GPU_SLOTS=2 lets 2 run and makes the third wait"

  # Unusable slot directory: warn and continue.
  putEnv("SCULPT_GPU_SLOT_DIR", "/proc/sculpt-gpu-slots-test")
  let bad = launch(@["hold", "0"])
  let bout = bad.outputStream.readAll()
  doAssert bad.waitForExit() == 0
  doAssert "acquired held=false" in bout, bout
  doAssert "Continuing without the render limit" in bout, bout
  bad.close()
  echo "PASS unusable slot directory warns once and continues"
  removeDir(dir)
  echo "ALL GPU SLOT CHECKS PASSED"

let mode = if paramCount() > 0: paramStr(1) else: "check"
let secs = if paramCount() > 1: parseFloat(paramStr(2)) else: 5.0

case mode
of "check":
  runChecks()
of "hold":
  acquireGpuSlot()
  stamp "acquired held=" & $holdsGpuSlot()
  sleep(int(secs * 1000))
  stamp "done"
of "child":
  acquireGpuSlot()
  stamp "parent acquired held=" & $holdsGpuSlot()
  let p = startProcess(getAppFilename(), args = @["hold", $secs], options = {poStdErrToStdOut})
  let childOut = p.outputStream.readAll()
  stamp "child exit=" & $p.waitForExit() & " child_held_own_slot=" & $("acquired held=true" in childOut)
of "execchild":
  acquireGpuSlot()
  stamp "acquired held=" & $holdsGpuSlot()
  let dir = slotDir()
  let cmd = "for f in /proc/self/fd/*; do t=$(readlink $f); case $t in " & dir & "/*) echo leaked $t;; esac; done; echo child-fds-checked"
  discard execl("/bin/sh", "sh", "-c", cmd.cstring, nil)
of "fail":
  acquireGpuSlot()
  stamp "acquired held=" & $holdsGpuSlot()
  noteGpuInitResult(false)
  stamp "after failed init held=" & $holdsGpuSlot()
else:
  quit "unknown mode " & mode
