#!/usr/bin/env bash
set -euo pipefail
mode=--loom
options=()
control=(0 16 32)
if [[ ${1:-} == --bloom ]]; then
  mode=--bloom; shift
elif [[ ${1:-} == --petals ]]; then
  mode=--petals; shift
  options=(--petals)
  control=(0 9 17)
fi
if [[ $# != 1 && $# != 4 ]]; then
  echo 'usage: bash examples/market/loom.sh [--bloom|--petals] fresh-output [upstream-build gossamer-build leeward-build]' >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
if [[ $# == 4 ]]; then
  portrait=$(cd -- "$2" && pwd)
  silk=$(cd -- "$3" && pwd)
  flight=$(cd -- "$4" && pwd)
fi
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/market/spindle.nim
"$out/render" "$mode" "$out"
"$out/render" "$mode" "$out" film {0..71} | tee "$out/render.log"
"$out/render" "$mode" "$out/bare" bare "${control[@]}"
"$out/render" "$mode" "$out/replay" film 71 0 32
python3 -B examples/market/loom_cut.py "${options[@]}" "$out"
if [[ $# == 4 ]]; then
  python3 -B examples/market/loom_cut.py "${options[@]}" "$out" "$portrait" "$silk" "$flight" "$out/edit"
fi
