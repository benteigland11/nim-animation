## Skip work whose inputs have not changed.
import structural_fingerprint_lib

type Settings = object
  width, height: int
  title: string
  onDone: proc() {.nimcall.} ## An address, different on every build. Left out below.

func absorb(f: var Fingerprint, x: Settings) = f.absorbFields(x, ["onDone"])

var known = fingerprint(Settings(width: 640, height: 360, title: "first"))
for title in ["first", "second", "second"]:
  let now = fingerprint(Settings(width: 640, height: 360, title: title))
  echo title, (if now == known: ": nothing changed, keep the last result" else: ": changed, do the work")
  known = now
