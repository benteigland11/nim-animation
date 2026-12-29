#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 2 ]]; then echo 'usage: bash examples/market/thermal.sh lead-cut fresh-directory' >&2; exit 2; fi
lead=$(cd -- "$1" && pwd)
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c -d:thermal -d:release --threads:on --path:src --hints:off --nimcache:"$out/cache" \
  -o:"$out/render" examples/market/leeward.nim
"$out/render" "$out/new"
"$out/render" "$out/new" film {239..359} | tee "$out/render.log"
"$out/render" "$out/replay" film 359 303 239 263 264 321 295
python3 -B examples/market/thermal_cut.py "$lead" "$out/new" "$out/edit"
