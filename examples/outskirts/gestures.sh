#!/usr/bin/env bash
# Run from the repository root. Keep the individual frames for review.
set -euo pipefail
out=${1:?Usage: bash examples/outskirts/gestures.sh output-folder [--original|--previous|--suits|--tweed] [--orbit] [--fixed-neckwear] [--fit=closeFit|tailored|relaxedFit]}
mkdir -p "$out/frames"
nim c --path:src -d:release --nimcache:"$out/nimcache" -o:"$out/gestures" examples/outskirts/gestures.nim
"$out/gestures" "$out/frames" "${WIDTH:-400}" "${SPP:-9}" "${WORKERS:-12}" all "${@:2}"
inputs=()
slow=()
for id in 0 1 2; do
  inputs+=(-framerate 24 -i "$out/frames/${id}_%04d.ppm")
  slow+=(-framerate 12 -i "$out/frames/${id}_%04d.ppm")
done
encode=(-c:v libx264 -pix_fmt yuv420p -crf 13 -movflags +faststart)
ffmpeg -loglevel error -y "${inputs[@]}" -filter_complex \
  '[0:v][1:v][2:v]concat=n=3:v=1:a=0' "${encode[@]}" "$out/gestures.mp4"
ffmpeg -loglevel error -y "${slow[@]}" -filter_complex \
  '[0:v][1:v][2:v]hstack=inputs=3,fps=24'  "${encode[@]}" "$out/compare.mp4"
