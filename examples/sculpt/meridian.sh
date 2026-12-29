#!/usr/bin/env bash
# Keep this script and its Nim sources under examples/sculpt in a Sculpt tree.
set -euo pipefail
if [[ $# != 2 || ( "$1" != test && "$1" != film && "$1" != compare ) ]]; then
  echo "usage: bash examples/sculpt/meridian.sh test|film|compare NEW_DIRECTORY" >&2
  exit 2
fi
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
workers=${WORKERS:-12}
build() {
  nim c -d:release --hints:off --path:src --nimcache:"$out/cache" -o:"$out/run" "$1"
}
case "$1" in
  test)
    build tests/sculpt/vault.nim
    "$out/run" | tee "$out/report.txt"
    exit 0
    ;;
  film)
    build examples/sculpt/meridian.nim
    "$out/run" "$out/frames" 0 35 1280 4 "$workers" 3
    "$out/run" "$out/frames" 35 180 1280 7 "$workers" 1
    ffmpeg -n -v error -framerate 24 -i "$out/frames/%04d.ppm" -frames:v 180 \
      -c:v libx264 -threads 12 -preset slow -crf 14 -pix_fmt yuv420p -movflags +faststart "$out/film.mp4"
    ;;
  compare)
    build examples/sculpt/meridian_review.nim
    for mode in normal drag; do
      "$out/run" "$mode" "$out/$mode" 24 168 640 3 "$workers" 1
    done
    cmp "$out/normal/0024.ppm" "$out/drag/0024.ppm"
    if cmp -s "$out/normal/0066.ppm" "$out/drag/0066.ppm"; then
      echo "The two load settings gave identical frame 66" >&2
      exit 1
    fi
    ffmpeg -n -v error -framerate 24 -start_number 24 -i "$out/normal/%04d.ppm" \
      -framerate 24 -start_number 24 -i "$out/drag/%04d.ppm" \
      -filter_complex '[0:v]pad=644:360:0:0:black[l];[l][1:v]hstack' -frames:v 144 \
      -c:v libx264 -threads 10 -preset medium -crf 14 -pix_fmt yuv420p -movflags +faststart "$out/compare.mp4"
    ;;
esac
ffprobe -v error -show_entries stream=width,height,avg_frame_rate,duration,nb_frames "$out/$1.mp4"
