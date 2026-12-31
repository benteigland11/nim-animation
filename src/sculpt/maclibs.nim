## Where a Mac keeps the libraries that Linux finds by name. `tools/setup_mac.sh` puts them in
## build/mac/lib. Homebrew's own folder is not on the loader's path either, so both are looked at.
import std/os

const repoLibs = currentSourcePath().parentDir.parentDir.parentDir / "build" / "mac" / "lib"

proc macLibraryFolders*(): seq[string] =
  ## In the order they are tried. SCULPT_MAC_LIBS goes first.
  let own = getEnv("SCULPT_MAC_LIBS")
  if own.len > 0: result.add own
  result.add [repoLibs, "build/mac/lib", "/opt/homebrew/lib", "/usr/local/lib"]

proc macLibrary*(name: string): string =
  ## The full path of a .dylib, or its bare name for the loader to try.
  for folder in macLibraryFolders():
    if fileExists(folder / name): return absolutePath(folder / name)
  name
