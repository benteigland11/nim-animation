#!/usr/bin/env python3
"""Compile Nim without repeating work.

  ./sculpt build film.nim -o build/film -d:sculptDevelopment -d:animWithGl
  ./sculpt build shot.nim -o build/shot --quick

Two things make a compile slow. Nim reads the whole engine again on one core for every
build, about 7 seconds for a scene, even when nothing changed. A fresh cache then sends
every module through the C compiler as well. So every build here keeps its cache, and a
build with nothing changed is skipped.

--quick uses Nim's incremental compiler (`nim ic`), which reads only what changed: about
2 seconds after an edit to a scene. It is experimental and cannot build the GPU tracer. When
it fails, the ordinary compiler has the last word, so an error message always comes from
that one. If it broke on good code, it rests for an hour with a clean cache. A Mac always
uses the ordinary compiler. `./sculpt inspect`, `scout` and `turntable` use it. Tests and films do not.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import os
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHES = ROOT / "build/nimcache"
PATHS = ("--path:src", "--path:.")
QUICK_LIMIT = 4 << 30  # Bytes. The incremental cache grows with each new scene. Then it starts again.
QUICK = sys.platform != "darwin"  # On a Mac, clang rejects the C that Nim 2.4.4's incremental compiler writes.
REST = 3600  # Seconds without the incremental compiler after it breaks.


@dataclass
class Built:
    ok: bool
    binary: Path
    output: str   # What the compiler said.
    how: str      # "quick" or "ordinary"
    seconds: float


@contextlib.contextmanager
def alone(folder: Path):
    """One build at a time in a cache. Two would write the same files."""
    folder.mkdir(parents=True, exist_ok=True)
    try:
        import fcntl
    except ImportError:  # Windows has no such lock.
        yield
        return
    with open(folder / ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def size(folder: Path) -> int:
    return sum(f.stat().st_size for f in folder.rglob("*") if f.is_file())


def build(source, flags=(), out=None, quick=False, caches=None, root=ROOT) -> Built:
    """Compile `source` from the folder `root`. Give the same flags in the same order to reuse a cache."""
    began = time.monotonic()
    source, flags = Path(source).resolve(), [str(f) for f in flags]
    caches = Path(caches or CACHES)
    key = hashlib.sha256("\n".join(flags).encode()).hexdigest()[:10]
    if out:
        binary = Path(out).resolve()
    else:
        place = hashlib.sha256(str(source).encode()).hexdigest()[:8]
        binary = caches / "bin" / f"{source.stem}-{place}-{key}"
    binary.parent.mkdir(parents=True, exist_ok=True)

    def compile_with(command, cache, extra=()):
        return subprocess.run(["nim", command, "--hints:off", *PATHS, *flags, *extra, f"--nimcache:{cache}",
                               f"-o:{binary}", str(source)], cwd=root, capture_output=True, text=True)

    fast, broke = caches / f"quick-{key}", caches / f"quick-{key}" / "broke"
    quick = quick and QUICK and not (broke.is_file() and time.time() - broke.stat().st_mtime < REST)
    if quick:
        with alone(fast):
            if size(fast) > QUICK_LIMIT:
                shutil.rmtree(fast / "nim", ignore_errors=True)
            done = compile_with("ic", fast / "nim")
            if done.returncode == 0:
                return Built(True, binary, done.stderr + done.stdout, "quick", time.monotonic() - began)
    cache = caches / f"ordinary-{key}"
    with alone(cache):
        # nimBetterRun skips the build when every file read last time, and the command, are the same.
        done = compile_with("c", cache, ["-d:nimBetterRun"])
    if quick and done.returncode == 0:  # Good code, so the incremental compiler broke. Its cache may be bad.
        with alone(fast):
            shutil.rmtree(fast / "nim", ignore_errors=True)
            broke.touch()
    return Built(done.returncode == 0, binary, (done.stderr + done.stdout).strip(), "ordinary",
                 time.monotonic() - began)


def main() -> int:
    cli = argparse.ArgumentParser(prog="./sculpt build", description=__doc__,
                                  formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("source")
    cli.add_argument("-o", "--out", help="where the program goes (default: build/nimcache/bin)")
    cli.add_argument("--quick", action="store_true", help="incremental compiler, for looks and checks")
    cli.add_argument("--debug", action="store_true", help="leave out -d:release")
    args, flags = cli.parse_known_args()
    if not args.debug:
        flags = ["-d:release", "--threads:on", *flags]  # As ./sculpt inspect orders them, to share its cache.
    done = build(args.source, flags, args.out, args.quick)
    if done.output:
        print(done.output, file=sys.stderr)
    if not done.ok:
        return 1
    if args.quick and done.how != "quick":
        print("The incremental compiler could not build this. The ordinary one did.", file=sys.stderr)
    print(f"{done.binary}  ({done.seconds:.1f} s, {done.how})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
