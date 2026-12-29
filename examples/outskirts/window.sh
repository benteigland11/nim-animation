#!/usr/bin/env bash
# Run at the repo root. A new directory keeps control and treatment separate.
set -euo pipefail
out=${1:?Usage: bash examples/outskirts/window.sh NEW_DIRECTORY}
mkdir "$out"
nim c --hints:off -d:release --nimcache:"$out/cache" -o:"$out/window" examples/outskirts/window.nim
"$out/window" "$out/frames" "${WIDTH:-640}" "${SPP:-14}" "${WORKERS:-12}"
ffmpeg -v error -framerate 24 -i "$out/frames/%04d.ppm" -an -c:v libx264 \
  -preset slow -crf 13 -pix_fmt yuv420p -movflags +faststart "$out/window.mp4"
