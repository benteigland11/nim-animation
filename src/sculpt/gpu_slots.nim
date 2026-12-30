## Machine-wide limit on how many processes render on the GPU at once.
##
## Every process that initialises the Sculpt GPU path tracer takes one of
## SCULPT_GPU_SLOTS (default 4) slots, held with flock on files under
## /tmp/sculpt-gpu-slots-<uid>. The kernel drops the lock when the process
## exits, crashes or is killed, so there is nothing stale to clean up.
## A process that finds every slot busy waits, and says so on stderr.

import std/[os, strutils]

when defined(posix):
  import std/posix

const
  defaultSlots = 4
  maxSlots = 256
  repeatSeconds = 30.0
  pollMicros = 500_000
  markerEnv = "SCULPT_GPU_SLOT_HELD"

when defined(posix):
  proc c_flock(fd: cint, op: cint): cint {.importc: "flock", header: "<sys/file.h>", sideEffect.}
  const
    lockEx = cint(2)
    lockNb = cint(4)
    lockUn = cint(8)

type
  SlotState = enum ssUndecided, ssHeld, ssShared, ssOff

var
  state = ssUndecided
  slotFd: cint = -1
  succeeded = false
  warned = false

proc warnOnce(msg: string, tail = ". Continuing without the render limit.") =
  if not warned:
    warned = true
    stderr.writeLine "Sculpt GPU slots: " & msg & tail

proc slotLimit*(): int =
  ## Number of GPU processes allowed at once (SCULPT_GPU_SLOTS, default 4).
  result = defaultSlots
  let raw = getEnv("SCULPT_GPU_SLOTS").strip
  if raw.len > 0:
    try:
      let n = parseInt(raw)
      if n >= 1: result = min(n, maxSlots)
      else: warnOnce "SCULPT_GPU_SLOTS=" & raw & " is not a positive number, using " & $defaultSlots, "." 
    except ValueError:
      warnOnce "SCULPT_GPU_SLOTS=" & raw & " is not a number, using " & $defaultSlots, "." 

proc slotDir*(): string =
  ## Where the slot files live. SCULPT_GPU_SLOT_DIR overrides it (for tests).
  let custom = getEnv("SCULPT_GPU_SLOT_DIR").strip
  if custom.len > 0: return custom
  "/tmp/sculpt-gpu-slots-" & $getuid()

when defined(posix):
  proc slotPath(dir: string, i: int): string = dir / ("slot" & $i)

  proc trySlot(dir: string, i: int): cint =
    ## Returns an open, locked, close-on-exec fd, or -1 if busy or unusable.
    let fd = open(slotPath(dir, i).cstring, O_RDWR or O_CREAT or O_CLOEXEC, Mode(0o600))
    if fd < 0: return -1
    if c_flock(fd, lockEx or lockNb) != 0:
      discard close(fd)
      return -1
    fd

  proc procDirPath(pid: string): string = "/proc/" & pid & "/fd"

  proc holders(dir: string): seq[string] =
    ## PIDs that have a slot file of this directory open. Only processes of
    ## the same user can be seen, which is all that share these slots.
    let prefix = dir & "/slot"
    for kind, procDir in walkDir("/proc", relative = true):
      if kind != pcDir or procDir.len == 0 or not procDir.allCharsInSet(Digits): continue
      try:
        for _, fd in walkDir(procDirPath(procDir), relative = true):
          let target = expandSymlink(procDirPath(procDir) / fd)
          if target.startsWith(prefix) and procDir notin result:
            result.add procDir
      except CatchableError:
        discard  # process ended, or belongs to another user

  proc ancestorHoldsSlot(): bool =
    ## True if a living ancestor of this process holds a slot (it left a marker).
    let marker = getEnv(markerEnv).strip
    if marker.len == 0: return false
    var target: int
    try: target = parseInt(marker)
    except ValueError: return false
    if target <= 1 or target == int(getpid()): return false
    var p = int(getppid())
    for _ in 0..<256:
      if p == target: return dirExists("/proc/" & $p)
      if p <= 1: return false
      var parent = 0
      try:
        for line in lines("/proc/" & $p & "/status"):
          if line.startsWith("PPid:"):
            parent = parseInt(line[5..^1].strip)
            break
      except CatchableError:
        return false
      if parent == 0 or parent == p: return false
      p = parent
    false

proc acquireGpuSlot*() =
  ## Take one GPU slot for this process, waiting if all are busy.
  ## Calling it again in the same process does nothing.
  if state != ssUndecided: return
  when not defined(posix):
    state = ssOff
    return
  else:
    let n = slotLimit()
    let dir = slotDir()
    try:
      createDir(dir)
    except CatchableError as e:
      state = ssOff
      warnOnce "cannot create " & dir & " (" & e.msg.splitLines()[0] & ")"
      return
    let shared = ancestorHoldsSlot()
    var waited = 0.0
    var nextReport = 0.0
    var opened = 0
    while true:
      opened = 0
      for i in 0..<n:
        let fd = open(slotPath(dir, i).cstring, O_RDWR or O_CREAT or O_CLOEXEC, Mode(0o600))
        if fd < 0: continue
        inc opened
        if c_flock(fd, lockEx or lockNb) == 0:
          slotFd = fd
          state = ssHeld
          putEnv(markerEnv, $getpid())
          if waited > 0:
            stderr.writeLine "Sculpt GPU slots: a slot is free now, starting this render (waited " &
              $int(waited) & " s)."
          return
        discard close(fd)
      if opened == 0:
        state = ssOff
        warnOnce "cannot open slot files in " & dir
        return
      if shared:
        state = ssShared
        stderr.writeLine "Sculpt GPU slots: all " & $n & " GPU slots are busy, but the process that started this one (PID " &
          getEnv(markerEnv).strip & ") already holds a slot, so this render goes ahead without its own slot instead of waiting on its parent."
        return
      if waited >= nextReport:
        let pids = holders(dir)
        let who = if pids.len > 0: " (PIDs " & pids.join(", ") & ")" else: ""
        let sofar = if waited > 0: " Waited " & $int(waited) & " s so far." else: ""
        stderr.writeLine "Sculpt GPU slots: waiting for a free GPU slot. " & $opened & " of " & $n &
          " slots are taken by other renders" & who & "." & sofar &
          " This is expected: the render will start by itself when a slot frees up, so do not kill or relaunch it."
        nextReport = waited + repeatSeconds
      discard usleep(Useconds(pollMicros))
      waited += float64(pollMicros) / 1_000_000.0

proc noteGpuInitResult*(ok: bool) =
  ## Keep the slot after a successful GPU init (until exit). If this process
  ## never initialised the GPU successfully, give the slot back.
  if ok:
    succeeded = true
    return
  if succeeded or state == ssUndecided: return
  when defined(posix):
    if state == ssHeld and slotFd >= 0:
      discard c_flock(slotFd, lockUn)
      discard close(slotFd)
      slotFd = -1
      if getEnv(markerEnv) == $getpid(): delEnv(markerEnv)
  state = ssUndecided

proc holdsGpuSlot*(): bool = state == ssHeld
