## Split a picture-sized loop over the processor's cores. For work where every row can
## be done on its own, so the result is the same to the last bit on one core or twelve.
import std/locks

type
  RowWork* = proc(first, past: int) {.closure, gcsafe, raises: [ValueError].}
    ## Does rows first..<past. It may read anything and write only its own rows.
  RowJob = object
    work: ptr RowWork
    first, past: int
    fault: string
  Hand = object
    ## One standing worker. It sleeps between jobs and is never let go: Nim does not give
    ## back the memory of a thread that has ended, so a new crew for every picture of a
    ## film would each leave its scratch space behind.
    thread: Thread[ptr Hand]
    lock: Lock
    changed: Cond
    job: ptr RowJob

proc go(j: ptr RowJob) {.thread, nimcall.} =
  try: j.work[](j.first, j.past)
  except ValueError as e: j.fault = "" & e.msg

const most = 64
var alone*: bool  ## Set in a copy of the program made by `spread`, where the crew does not exist.
var crew: ptr UncheckedArray[Hand]
var hired: int
var crewLock: Lock  # Held by whoever has the crew. A second caller meanwhile hires its own.
initLock crewLock

proc stand(h: ptr Hand) {.thread, nimcall.} =
  while true:
    acquire h.lock
    while h.job == nil: wait(h.changed, h.lock)
    let j = h.job
    release h.lock
    go(j)
    acquire h.lock
    h.job = nil
    broadcast h.changed
    release h.lock

proc acrossRows*(rows: int; work: RowWork; workers = 12; least = 32) =
  ## Calls `work` on bands of rows at the same time and waits for them all. A `ValueError`
  ## from any band is raised here afterwards. Pictures
  ## with fewer than `least` rows a worker use fewer workers.
  let hands = if alone: 1 else: clamp(rows div max(1, least), 1, max(1, workers))
  if hands == 1:
    work(0, rows)
    return
  var jobs = newSeq[RowJob](hands)
  for k in 0..<hands:
    jobs[k] = RowJob(work: unsafeAddr work, first: rows*k div hands, past: rows*(k+1) div hands)
  if hands <= most and tryAcquire(crewLock):
    try:
      if crew == nil: crew = cast[ptr UncheckedArray[Hand]](allocShared0(sizeof(Hand)*most))
      while hired < hands:
        let h = addr crew[hired]
        initLock h.lock
        initCond h.changed
        createThread(h.thread, stand, h)
        inc hired
      for k in 0..<hands:
        withLock crew[k].lock:
          crew[k].job = addr jobs[k]
          broadcast crew[k].changed
      for k in 0..<hands:
        withLock crew[k].lock:
          while crew[k].job != nil: wait(crew[k].changed, crew[k].lock)
    finally: release crewLock
  else:
    # Rows inside rows, or two callers at once.
    var pool = newSeq[Thread[ptr RowJob]](hands)
    for k in 0..<hands: createThread(pool[k], go, addr jobs[k])
    joinThreads(pool)
  for j in jobs:
    if j.fault.len > 0: raise newException(ValueError, j.fault)
