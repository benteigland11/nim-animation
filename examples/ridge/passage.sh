#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then echo 'usage: bash examples/ridge/passage.sh fresh-directory' >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release -d:passage --nimcache:"$out/cache" -o:"$out/render" examples/ridge/silk.nim
"$out/render" "$out"
"$out/render" "$out" control
python3 -B examples/ridge/flutter.py "$out"
"$out/render" "$out" film {0..119} | tee "$out/render.log"
"$out/render" "$out/replay" film 59 0 31 16 50 119 88 74 96
"$out/render" "$out/replay"
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/silk.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/silk.mp4"
python3 -B examples/ridge/check_passage.py "$out"
