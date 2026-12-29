#!/usr/bin/env bash
# Build individual shots or the complete silent review cut at 24 fps.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(all|ridge|macro|signal|window|burn|test)$ ]]; then
  echo "usage: bash examples/outskirts/act1.sh all|ridge|macro|signal|window|burn|test NEW_DIRECTORY" >&2
  exit 2
fi
width=${WIDTH:-1152}
if [[ ! $width =~ ^[1-9][0-9]*$ ]] || ((width % 24)); then
  echo 'Choose a positive width divisible by 24.' >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
source=examples/outskirts/first.nim
if [[ $1 == test ]]; then source=tests/sculpt/outskirts.nim; fi
nim c --hints:off --path:src -d:release --nimcache:"$out/cache" -o:"$out/first" "$source"
if [[ $1 == test ]]; then "$out/first"; exit; fi
selection=$1
cd -- "$out"
make_shot() {
  local mode=$1 name=$2 count=$3
  if [[ $selection != all && $selection != "$mode" ]]; then return; fi
  ./first "$mode" "$mode" 0 "$count" "$width" "${SPP:-$4}" "${WORKERS:-22}" "${SLICES:-$5}"
  ffmpeg -v error -framerate 24 -i "$mode/%04d.ppm" -frames:v "$count" \
    -c:v libx264 -crf 14 -preset slow -threads 12 -pix_fmt yuv420p -movflags +faststart "$name.mp4"
  printf "file '%s.mp4'\n" "$name" >> shots.txt
}
make_shot ridge Ridge 144 8 2
make_shot macro Refusal 96 10 4
make_shot signal Release 120 18 1
make_shot window Window 168 16 1
make_shot burn Static-fire 204 8 2
if [[ $selection == all ]]; then
  ffmpeg -v error -f concat -i shots.txt -map 0:v -c copy -movflags +faststart Act-I.mp4
  ffprobe -v error -show_entries stream=width,height,avg_frame_rate,duration,nb_frames Act-I.mp4
fi
