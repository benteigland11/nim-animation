#!/usr/bin/env bash
set -euo pipefail
mode=()
case ${1:-} in
  --glance|--second-look|--hem|--lead) mode=("$1"); shift ;;
esac
if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo 'usage: bash examples/market/upstream.sh [--glance|--second-look|--hem|--lead] fresh-directory [leeward-build]' >&2
  exit 2
fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
if [[ $# == 2 ]]; then flight=$(cd -- "$2" && pwd); fi
cd -- "$(dirname -- "$0")/../.."
nim c --path:src --hints:off --threads:on -d:release --nimcache:"$out/cache" -o:"$out/render" examples/market/upstream.nim
"$out/render" "${mode[@]}" "$out"
if [[ ${#mode[@]} -gt 0 ]]; then
  nim c -r -d:release --hints:off --nimcache:"$out/voice-cache" -o:"$out/voice" examples/voice/sigh.nim "$out"
fi
python3 -B examples/ridge/flutter.py "$out"
"$out/render" "${mode[@]}" "$out" film {0..95} | tee "$out/render.log"
"$out/render" "${mode[@]}" "$out/still" still 33 42 71 95
"$out/render" "${mode[@]}" "$out/replay" film 95 0 59 36 72
"$out/render" "${mode[@]}" "$out/replay"
if [[ ${#mode[@]} -gt 0 ]]; then "$out/voice" "$out/replay"; fi
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/silk.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/silk.mp4"
python3 -B examples/market/check_upstream.py "$out" "${mode[@]}"
if [[ $# == 2 ]]; then python3 -B examples/market/cut_upstream.py "$out" "$flight" "$out/cut"; fi
