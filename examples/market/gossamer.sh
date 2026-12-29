#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 && $# != 4 ]]; then
  echo 'usage: bash examples/market/gossamer.sh fresh-output [spindle-build upstream-build leeward-build]' >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
if [[ $# == 4 ]]; then
  wide=$(cd -- "$2" && pwd)
  portrait=$(cd -- "$3" && pwd)
  flight=$(cd -- "$4" && pwd)
fi
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/market/gossamer.nim
"$out/render" "$out"
"$out/render" "$out" film {90..161} | tee "$out/render.log"
"$out/render" "$out/plain" control 95 104 124 145
"$out/render" "$out/replay" film 161 90 124
python3 -B examples/market/gossamer_cut.py "$out" "$out/plain" "$out/replay"
python3 -B examples/market/gossamer_cut.py "$out" "$out/insert"
if [[ $# == 4 ]]; then
  python3 -B examples/market/gossamer_cut.py "$out" "$wide" "$portrait" "$flight" "$out/edit"
fi
