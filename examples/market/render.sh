#!/usr/bin/env bash
set -euo pipefail
film=${2:-stall}
if [[ $# -lt 1 || $# -gt 2 || ($film != lift && $film != stall) ]]; then
  echo "usage: bash examples/market/render.sh new-directory [stall|lift]" >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/$film" "examples/market/$film.nim"
if [[ $film == lift ]]; then
  "$out/lift" "$out" --inspect
  "$out/lift" "$out" 1152 10 {0..71} | tee "$out/render.log"
  python3 -B examples/market/lift_sound.py "$out"
else
  KEEP_LINEAR=1 "$out/stall" "$out" 960 7 2 {0..83} | tee "$out/render.log"
  python3 -B examples/market/sound.py "$out"
fi
ffmpeg -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/$film.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/$film.mp4"
python3 -B examples/market/verify.py "$out" "$film"
