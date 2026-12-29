#!/usr/bin/env bash
# From the repository root. Optional output folder and width (a multiple of 32).
set -euo pipefail
cd "$(dirname "$0")/../.."
work=${1:-build/last_light}
width=${2:-704}
mkdir -p "$work/frames" "$work/tmp" "$work/cache"
work=$(cd "$work" && pwd)
export TMPDIR="$work/tmp" XDG_CACHE_HOME="$work/cache"
export OIDN_NUM_THREADS=${OIDN_NUM_THREADS:-8}
if (( width<=0 || width%32!=0 )); then echo "Use a positive multiple of 32" >&2; exit 2; fi
for name in last_light light_foley; do
  nim c --path:src --path:. -d:release -d:sculptDevelopment --parallelBuild:10 \
    --nimcache:"$work/cache-$name" -o:"$work/bin-$name" "examples/outskirts/$name.nim"
done
"$work/bin-light_foley" "$work"
python3 -B examples/outskirts/light_sound.py "$work"
# Each take integrates from zero. Only complete rendered frames are reusable.
"$work/bin-last_light" "$work/frames" "$width" "${WORKERS:-16}"
ffmpeg -nostdin -v error -y -framerate 24 -i "$work/frames/%04d.ppm" -i "$work/surf.wav" \
  -map 0:v -map 1:a -c:v libx264 -threads 8 -crf 15 -pix_fmt yuv420p -t 25 \
  -c:a aac -b:a 192k -movflags +faststart -metadata title="Last Light" "$work/last-light.mp4"
python3 -B examples/outskirts/verify_light.py "$work/last-light.mp4"
