#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then echo 'usage: bash examples/ridge/render.sh fresh-directory' >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/ridge" examples/ridge/lookout.nim
export DENSITY=1 BARE=0
"$out/ridge" "$out" 1024 8 {0..71} | tee "$out/render.log"
"$out/ridge" "$out/replay" 1024 8 71 0 43 52
BARE=1 "$out/ridge" "$out/plain" 1024 8 0 43 52
python3 -B examples/ridge/sound.py "$out"
ffmpeg -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/lookout.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/lookout.mp4"
python3 -B examples/ridge/verify.py "$out"
