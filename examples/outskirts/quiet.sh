#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(test|render|proof)$ ]]; then
  echo 'usage: bash examples/outskirts/quiet.sh test|proof|render NEW_DIRECTORY' >&2
  exit 2
fi
width=${WIDTH:-960}
if [[ ! $width =~ ^[1-9][0-9]*$ ]] || (( width % 24 )); then
  echo 'Choose a positive width divisible by 24.' >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
build() {
  nim c --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/quiet" "$1"
}
if [[ $1 == test ]]; then
  build tests/sculpt/acting.nim
  "$out/quiet"
  exit
fi
build examples/outskirts/quiet.nim
cd -- "$out"
if [[ $1 == proof ]]; then
  frames=(0 26 36 59 60 113 131)
  ./quiet frames "$width" "${SPP:-22}" "${WORKERS:-21}" "${frames[@]}"
  for i in "${frames[@]}"; do
    name=$(printf '%04d' "$i")
    ffmpeg -v error -i "frames/$name.ppm" -frames:v 1 "$name.png"
  done
  exit
fi
./quiet frames "$width" "${SPP:-22}" "${WORKERS:-21}" {0..131}
ffmpeg -v error -framerate 24 -i frames/%04d.ppm -frames:v 132 -c:v libx264 \
  -crf 13 -threads 12 -preset slow -pix_fmt yuv420p -movflags +faststart Quiet.mp4
ffprobe -v error -show_entries stream=width,height,nb_frames,duration,avg_frame_rate Quiet.mp4
