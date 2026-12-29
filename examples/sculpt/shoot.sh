#!/usr/bin/env bash
# One command for any standalone film() entry point, even outside the project.
set -euo pipefail
if [[ $# -lt 3 || $# -gt 4 || ! $3 =~ ^[1-9][0-9]{0,6}$ || ( $# == 4 && $4 != --loop ) ]]; then
  echo "usage: bash examples/sculpt/shoot.sh shot.nim new-directory frame-count [--loop]" >&2
  exit 2
fi
[[ -f "$1" ]] || { echo "shot file missing" >&2; exit 2; }
width=${WIDTH:-960}
if [[ ! $width =~ ^[1-9][0-9]{1,4}$ ]] || ((width % 32 != 0)); then
  echo "use a width divisible by 32 for 16:9 H.264" >&2
  exit 2
fi
root=$(cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -- "$2"
target=$(cd -- "$2" && pwd)
nim c -d:release --hints:off --path:"$root/src" --nimcache:"$target/cache" -o:"$target/render" "$1"
end=$3
if [[ $# == 4 ]]; then end=$((end+1)); fi
flags=()
if [[ ${PASSES:-0} == 1 ]]; then flags+=(--passes); fi
if [[ ${KEEP_LINEAR:-0} == 1 ]]; then flags+=(--linear); fi
"$target/render" "$target/frames" 0 "$end" "$width" "${SPP:-4}" "${WORKERS:-12}" "${SLICES:-1}" "${flags[@]}"
if [[ $# == 4 ]]; then
  cmp "$target/frames/0000.ppm" "$target/frames/$(printf %04d "$3").ppm"
fi
ffmpeg -n -v error -framerate 24 -i "$target/frames/%04d.ppm" -frames:v "$3" \
  -c:v libx264 -threads 10 -preset fast -crf 14 -pix_fmt yuv420p -movflags +faststart "$target/shot.mp4"
ffprobe -v error -show_entries stream=width,height,nb_frames,duration,avg_frame_rate "$target/shot.mp4"
