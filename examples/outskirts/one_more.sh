#!/usr/bin/env bash
# Rebuild the photo booth short or recut an existing film and print directory.
set -euo pipefail
out=${1:?usage: bash examples/outskirts/one_more.sh DIRECTORY [--cut]}
case ${2:-} in
  '') mkdir -p "$(dirname "$out")"; mkdir "$out" ;;
  --cut) test -d "$out/.build/film" && test -d "$out/.build/print" || exit 1 ;;
  *) echo 'Expected --cut or no second argument' >&2; exit 2 ;;
esac
out=$(cd "$out" && pwd)
work="$out/.build"
mkdir -p "$work"
cd "$(dirname "$0")/../.."
export OPENBLAS_NUM_THREADS=1
nimargs=(--hints:off --threads:on --parallelBuild:8 -d:release --path:src)
nim c -r "${nimargs[@]}" --nimcache:"$work/soundcache" -o:"$work/foley" examples/outskirts/booth_sound.nim "$work"
python3 -B examples/outskirts/booth_mix.py "$work"
if [[ ${2:-} != --cut ]]; then
  nim c "${nimargs[@]}" --passC:-march=native --passC:-ffp-contract=off \
    --nimcache:"$work/cache" -o:"$work/booth" examples/outskirts/one_more.nim
  mapfile -t photos < <(python3 -c 'import sys,json
for e in json.load(open(sys.argv[1]))["impacts"]:
    if e["id"] == "shutter": print(e["tick"]//2000)' "$work/events.json")
  PRINT=1 SLICES=1 "$work/booth" "$work/print" 1920 9 "${photos[@]}"
  PRINT=0 SLICES=3 "$work/booth" "$work/film" 1920 2 {0..239}
fi
python3 -B examples/outskirts/booth_print.py "$work" "$out/One-More-Strip.png"
ffmpeg -v error -nostdin -y -framerate 24 -i "$work/film/%04d.ppm" -i "$work/mix.wav" \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' \
  -c:v libx264 -crf 14 -preset slow -profile:v high -g 48 -pix_fmt yuv420p \
  -colorspace bt709 -color_trc bt709 -color_primaries bt709 -movflags +faststart \
  -c:a aac -b:a 256k -metadata title="One More" "$out/One-More.mp4"
python3 -B examples/outskirts/booth_review.py "$out"
