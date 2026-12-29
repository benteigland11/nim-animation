#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 && ( $# != 2 || ${2:-} != --daybreak ) ]]; then echo 'usage: bash examples/ridge/crosswind.sh fresh-directory [--daybreak]'  >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd -- "$(dirname -- "$0")/../.."
flags=()
if [[ ${2:-} == --daybreak ]]; then flags+=(-d:daybreak); fi
nim c "${flags[@]}" --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/wind" examples/ridge/crosswind.nim
"$out/wind" "$out"
python3 -B examples/ridge/rustle.py "$out"
"$out/wind" "$out" film {0..59} | tee "$out/render.log"
"$out/wind" "$out/replay" film 59 0 24 40
"$out/wind" "$out/free" free 12 23 31 40
"$out/wind" "$out/legacy" legacy 23 28 31 35
"$out/wind" "$out/brush" brush 23 | tee "$out/brush.log"
if [[ ${2:-} == --daybreak ]]; then
  "$out/wind" "$out/clear" clear 0 31 59
  "$out/wind" "$out/dry" dry 40 49 55
fi
ffmpeg -nostdin -n -v error -framerate 24 -i "$out/%04d.ppm" -i "$out/crosswind.wav" \
  -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k "$out/crosswind.mp4"
python3 -B examples/ridge/check_wind.py "$out" "${2:-}"
