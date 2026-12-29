#!/usr/bin/env bash
# Rebuild the two 6 s views of Act III's ridge walk. No scene cache is required.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(wide|overlook|both|test)$ ]]; then
  echo 'usage: bash examples/outskirts/beside.sh wide|overlook|both|test NEW_DIRECTORY' >&2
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
  nim c --path:src --hints:off -d:release --nimcache:"$out/cache" -o:"$out/beside" "$1"
}
if [[ $1 == test ]]; then
  build tests/sculpt/stride.nim
  "$out/beside"
  exit
fi
build examples/outskirts/beside.nim
cd -- "$out"
render_walk() {
  local mode=$1 name=$2 workers=$3
  OVERLOOK="$mode" ./beside "$name" 0 144 "$width" "${SPP:-16}" "${WORKERS:-$workers}"
  ffmpeg -v error -framerate 24 -i "$name/%04d.ppm" -frames:v 144 -c:v libx264 \
    -crf 13 -threads 12 -preset slow -pix_fmt yuv420p -movflags +faststart "$name.mp4"
  ffprobe -v error -show_entries stream=width,height,nb_frames,duration,avg_frame_rate "$name.mp4"
}
if [[ $1 != overlook ]]; then render_walk 0 Beside 22; fi
if [[ $1 != wide ]]; then render_walk 1 Overlook 16; fi
if [[ $1 == both ]]; then
  ffmpeg -v error -i Beside.mp4 -i Overlook.mp4 \
    -filter_complex '[0:v]pad=iw:ih+4:0:0:black[a];[a][1:v]vstack=inputs=2:shortest=1' \
    -an -c:v libx264 -crf 13 -threads 12 -preset slow -pix_fmt yuv420p -movflags +faststart In-step.mp4
fi
