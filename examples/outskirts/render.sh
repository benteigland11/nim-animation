#!/usr/bin/env bash
# Keep original PPMs so an edit or a comparison doesn't require a rerender.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^(morning|dusk|proof|test)$ ]]; then
  echo 'usage: bash examples/outskirts/render.sh morning|dusk|proof|test NEW_DIRECTORY' >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
workers=${WORKERS:-22}
compile() {
  nim c -d:release --path:src --hints:off --nimcache:"$out/cache" -o:"$out/run" "$1"
}
case "$1" in
  proof)
    compile examples/outskirts/proof.nim
    "$out/run" "$out/cup" "${WIDTH:-1440}" "${SPP:-1024}" "$workers"
    ffmpeg -v error -i "$out/cup.ppm" "$out/Stoneware.png"
    exit ;;
  test)
    compile tests/sculpt/optics.nim
    "$out/run"
    exit ;;
  morning) export SCULPT_CODA=0; name=Window; count=168 ;;
  dusk) export SCULPT_CODA=1; name=Washed; count=120 ;;
esac
width=${WIDTH:-1152}
if [[ ! $width =~ ^[1-9][0-9]*$ ]] || ((width % 24)); then
  echo 'Use a positive width divisible by 24 for 2.40:1 video.' >&2
  exit 2
fi
compile examples/outskirts/window.nim
"$out/run" "$out/frames" 0 "$count" "$width" "${SPP:-16}" "$workers"
ffmpeg -v error -framerate 24 -i "$out/frames/%04d.ppm" -frames:v "$count" \
  -c:v libx264 -preset slow -threads 12 -crf 14 -pix_fmt yuv420p -movflags +faststart "$out/$name.mp4"
ffprobe -v error -show_entries stream=width,height,avg_frame_rate,duration,nb_frames "$out/$name.mp4"
