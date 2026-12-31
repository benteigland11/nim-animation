## Work out many things at once when each stands on its own: the pose at every frame, an
## outline at every stage of a fold, a grey picture of every frame. The program is copied, so
## the work may use anything that is loaded, meshes and takes included, without locks. What it
## changes stays in its copy: only the answer comes back, and always in order.
##
##   let lows = spread(200, proc(i: int): float32 = lowest(i))
##   for picture in inTurn(827, draw): pipe.write picture
##
## For loops over the rows of one picture use `acrossRows`, which costs less to start.
import std/[cpuinfo, os, strutils]
import ./[packing, rows]
when defined(posix): import std/posix

proc handsFor*(count: int): int =
  ## Copies worth making: one for each two threads of the processor, as many as fit in half
  ## the free memory, and `SCULPT_HANDS` at most when that is set.
  result = min(count, max(1, countProcessors() div 2))
  let most = getEnv("SCULPT_HANDS")
  if most.len > 0: result = min(result, max(1, parseInt(most)))
  when defined(linux):
    # A copy shares what it does not touch. Count it whole all the same.
    try:
      var free = 0
      for line in lines("/proc/meminfo"):
        if line.startsWith("MemAvailable:"): free = line.splitWhitespace[1].parseInt * 1024
      let own = readFile("/proc/self/statm").splitWhitespace[1].parseInt * 4096
      result = clamp(free div 2 div max(1, own), 1, result)
    except IOError, ValueError: discard
  when not defined(posix): result = 1

when defined(posix):
  type Copy = tuple[pid: Pid, pipe: cint]

  proc sendAll(pipe: cint, text: string): bool =
    var sent = 0
    while sent < text.len:
      let n = posix.write(pipe, unsafeAddr text[sent], text.len - sent)
      if n < 0:
        if errno == EINTR: continue
        return false
      sent += n
    true

  proc readAll(pipe: cint, text: var string, size: int): bool =
    text.setLen size
    var got = 0
    while got < size:
      let n = posix.read(pipe, addr text[got], size - got)
      if n < 0 and errno == EINTR: continue
      if n <= 0: return false
      got += n
    true

  proc readCount(pipe: cint, n: var int): bool =
    var text: string
    if not pipe.readAll(text, sizeof(int)): return false
    copyMem(addr n, addr text[0], sizeof(int))
    true

  proc labour[T](pipe: cint, first, step, count: int, work: proc(i: int): T) =
    ## The life of one copy. It never returns.
    alone = true
    signal(SIGPIPE, SIG_DFL)  # Nobody left to tell: stop.
    for i in countup(first, count - 1, step):
      var text = newString(sizeof(int))
      var fault = ""
      try: text.pack work(i)
      except CatchableError as e: fault = $e.name & ": " & e.msg
      except Defect as e: fault = $e.name & ": " & e.msg
      if fault.len > 0: text = newString(sizeof(int)) & fault
      # How long the answer is, or less than nothing where it is a fault.
      let size = if fault.len > 0: -fault.len else: text.len - sizeof(int)
      copyMem(addr text[0], unsafeAddr size, sizeof(int))
      if not pipe.sendAll(text) or fault.len > 0: break
    flushFile stdout
    flushFile stderr
    exitnow(0)

  proc letGo(copies: var seq[Copy]) =
    for c in copies: discard close(c.pipe)
    for c in copies:
      var how: cint
      while waitpid(c.pid, how, 0) < 0 and errno == EINTR: discard
    copies.setLen 0

iterator inTurn*[T](count: int, work: proc(i: int): T, hands = 0): T =
  ## Each answer in order, as soon as it and those before it are there.
  let hands = if hands > 0: min(hands, count) else: handsFor(count)
  when defined(posix):
    if hands > 1 and not alone:
      var copies: seq[Copy]
      try:
        flushFile stdout  # Or every copy would say it again.
        flushFile stderr
        for k in 0..<hands:
          var ends: array[2, cint]
          if pipe(ends) != 0: raise newException(OSError, "No room for another pipe")
          let pid = fork()
          if pid == 0:
            for c in copies: discard close(c.pipe)
            discard close(ends[0])
            labour(ends[1], k, hands, count, work)
          discard close(ends[1])
          if pid < 0:
            discard close(ends[0])
            raise newException(OSError, "The program could not be copied")
          copies.add (pid, ends[0])
        for i in 0..<count:
          let pipe = copies[i mod hands].pipe
          var size: int
          var text: string
          if not pipe.readCount(size) or not pipe.readAll(text, abs(size)):
            raise newException(IOError, "A copy of the program died at " & $i)
          if size < 0: raise newException(ValueError, "At " & $i & ", " & text)
          var (answer, at) = (default(T), 0)
          text.unpack(at, answer)
          yield answer
      finally: copies.letGo
    else:
      for i in 0..<count: yield work(i)
  else:
    for i in 0..<count: yield work(i)

proc spread*[T](count: int, work: proc(i: int): T, hands = 0): seq[T] =
  ## `work` of 0..<count, worked out side by side. A fault in any is raised here.
  for q in inTurn(count, work, hands): result.add q
