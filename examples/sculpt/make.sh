#!/usr/bin/env bash
# Render to a fresh directory. Keep lossless frames for review.
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "usage: bash examples/sculpt/make.sh flower|silk|alloy new-directory" >&2
  exit 2
fi
case "$1" in
  flower) frames=192 width=1920 spp=12 slices=3 title=Heliotrope ;;
  silk)   frames=144 width=1920 spp=8 slices=3 title=Vermilion ;;
  alloy)  frames=144 width=1280 spp=12 slices=1 title=Confluence ;;
  *) echo "unknown shot: $1" >&2; exit 2 ;;
esac
mkdir -- "$2"
target=$(cd -- "$2" && pwd)
src=$(cd -- "$(dirname -- "$0")" && pwd)
nim c -d:release --hints:off --nimcache:"$target/cache" -o:"$target/render" "$src/render.nim"
"$target/render" "$1" "$target/frames" 0 "$((frames + 1))" "${WIDTH:-$width}" "${SPP:-$spp}" "${WORKERS:-12}" "${SLICES:-$slices}"
cmp "$target/frames/0000.ppm" "$target/frames/$(printf %04d "$frames").ppm"
ffmpeg -n -v error -framerate 24 -i "$target/frames/%04d.ppm" -frames:v "$frames" \
  -c:v libx264 -threads 10 -preset fast -crf 15 -pix_fmt yuv420p -movflags +faststart "$target/$title.mp4"
ffprobe -v error -show_entries stream=width,height,nb_frames,duration,avg_frame_rate "$target/$title.mp4"
