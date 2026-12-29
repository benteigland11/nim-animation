#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then echo 'usage: bash examples/market/firstlight.sh fresh-directory' >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/market/firstlight.nim
"$out/render" "$out"
python3 -B examples/ridge/flutter.py "$out"
"$out/render" "$out" film {0..95} | tee "$out/render.log"
"$out/render" "$out/empty" empty 0 12 38
"$out/render" "$out/replay" film 95 0 42 67
"$out/render" "$out/replay"
for f in events steps shutter; do cmp "$out/$f.json" "$out/replay/$f.json"; done
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/silk.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/silk.mp4"
python3 -B examples/market/check_firstlight.py "$out"
