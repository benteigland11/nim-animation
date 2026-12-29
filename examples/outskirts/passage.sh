#!/usr/bin/env bash
# Run from the repository root. The profile preserves Solt's marks and timing.
set -euo pipefail
out=${1:?Usage: bash examples/outskirts/passage.sh output-folder}
mkdir -p "$out/wide" "$out/side"
nim c --path:src -d:release --nimcache:"$out/nimcache" -o:"$out/passage" examples/outskirts/passage.nim
"$out/passage" "$out/wide" "${WIDTH:-960}" "${SPP:-7}" "${WORKERS:-12}"
"$out/passage" "$out/side" "${SIDE_WIDTH:-768}" "${SIDE_SPP:-5}" "${WORKERS:-12}" profile
for view in wide side; do
  ffmpeg -loglevel error -y -framerate 24 -i "$out/$view/%04d.ppm" \
    -c:v libx264 -pix_fmt yuv420p -crf 13 -movflags +faststart "$out/$view.mp4"
done
# Keep both feet and the hands in view for side-by-side timing inspection.
ffmpeg -loglevel error -y -framerate 12 -i "$out/wide/%04d.ppm" \
  -framerate 12 -i "$out/side/%04d.ppm" -filter_complex \
  '[0:v]scale=960:540,crop=244:540:574:0,pad=248:540:0:0[a];[1:v]scale=960:540,crop=400:540:256:0[b];[a][b]hstack=inputs=2:shortest=1,fps=24' \
  -c:v libx264 -pix_fmt yuv420p -crf 13 -movflags +faststart "$out/slow.mp4"
