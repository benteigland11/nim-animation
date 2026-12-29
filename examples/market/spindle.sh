#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 && $# != 3 ]]; then
  echo 'usage: bash examples/market/spindle.sh fresh-directory [upstream-build leeward-build]' >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
if [[ $# == 3 ]]; then
  portrait=$(cd -- "$2" && pwd)
  flight=$(cd -- "$3" && pwd)
fi
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/market/spindle.nim
"$out/render" "$out"
"$out/render" "$out" film {0..71} | tee "$out/render.log"
"$out/render" "$out/plain" plain 0 12 29
"$out/render" "$out/replay" film 71 0 44 23
"$out/render" "$out/replay"
for path in "$out" "$out/replay"; do python3 -B examples/market/spindle_cut.py "$path"; done
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/silk.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/silk.mp4"
python3 -B examples/market/check_spindle.py "$out"
if [[ $# == 3 ]]; then
  python3 -B examples/market/spindle_cut.py "$out" "$portrait" "$flight" "$out/edit"
fi
