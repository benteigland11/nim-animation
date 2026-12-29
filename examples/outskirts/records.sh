#!/usr/bin/env bash
# The Unasked. Launch from any working directory with a fresh destination.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(test|render|proof)$ ]]; then
  echo 'usage: bash examples/outskirts/records.sh test|proof|render NEW_DIRECTORY' >&2
  exit 2
fi
width=${WIDTH:-1152}
if [[ ! $width =~ ^[1-9][0-9]*$ ]] || (( width % 24 )); then
  echo 'Choose a positive width divisible by 24.' >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
build() {
  nim c --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/records" "$1"
}
if [[ $1 == test ]]; then
  build tests/sculpt/records.nim
  "$out/records"
  exit
fi
build examples/outskirts/records.nim
cd -- "$out"
if [[ $1 == proof ]]; then
  for i in 34 60 96 107 135 155; do
    ./records frames "$i" "$((i+1))" "$width" "${SPP:-28}" "${WORKERS:-21}"
    name=$(printf '%04d' "$i")
    ffmpeg -v error -i "frames/$name.ppm" -frames:v 1 "$name.png"
  done
  exit
fi
./records frames 0 156 "$width" "${SPP:-28}" "${WORKERS:-21}"
ffmpeg -v error -framerate 24 -i frames/%04d.ppm -frames:v 156 -c:v libx264 \
  -crf 13 -threads 12 -preset slow -pix_fmt yuv420p -movflags +faststart Records.mp4
ffprobe -v error -show_entries stream=width,height,nb_frames,duration,avg_frame_rate Records.mp4
