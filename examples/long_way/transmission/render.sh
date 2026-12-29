#!/usr/bin/env bash
# Rebuild this variation with the original Nim terrain gallery.
set -euo pipefail
destination=${1:?usage: render.sh OUTPUT_DIR TERRAIN_GALLERY [--cut]}
source=$(realpath "${2:?missing terrain directory}")
case ${3:-} in
  '') mkdir -p "$(dirname "$destination")"; mkdir "$destination" ;;
  --cut) test -d "$destination/.work/film" ;;
  *) echo 'Expected --cut or no second argument' >&2; exit 1 ;;
esac
out=$(realpath "$destination")
work=$out/.work
cd "$(dirname "$0")/../../.."
export OPENBLAS_NUM_THREADS=1
scene=examples/long_way/transmission
if [[ ${3:-} != --cut ]]; then
  python3 -B "$scene/worlds.py" "$work" "$source"
  nim c --hints:off -d:release -d:transmission --threads:on --parallelBuild:12 --passC:-march=native \
    --nimcache:"$work/cache" -o:"$work/journey" examples/long_way/journey.nim
  "$work/journey" "$work" 5 19 {84..479}
fi
python3 -B "$scene/radio.py" "$work" "$source" "$out"
ffmpeg -y -v error -nostdin -framerate 24 -i "$work/film/%04d.ppm" -i "$work/mix.wav" \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' \
  -c:v libx264 -crf 14 -profile:v high -pix_fmt yuv420p -preset slow -g 48 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart \
  -c:a aac -b:a 256k -metadata title='The Last Second' "$out/The-Last-Second.mp4"
python3 -B "$scene/finish.py" "$out"
