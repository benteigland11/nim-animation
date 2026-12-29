#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 && ( $# != 2 || ${2:-} != --market ) ]]; then echo 'usage: bash examples/ridge/silk.sh fresh-directory [--market]' >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
flags=()
if [[ ${2:-} == --market ]]; then flags+=(-d:marketFlight); fi
nim c "${flags[@]}" --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/ridge/silk.nim
"$out/render" "$out"
python3 -B examples/ridge/flutter.py "$out"
"$out/render" "$out" film {0..71} | tee "$out/render.log"
"$out/render" "$out/solid" solid 0 16 20 26 31 50 69
"$out/render" "$out/replay" film 71 0 22 49
"$out/render" "$out/replay"
for f in events steps shutter; do cmp "$out/$f.json" "$out/replay/$f.json"; done
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/silk.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/silk.mp4"
python3 -B examples/ridge/check_silk.py "$out" "${2:-}"
