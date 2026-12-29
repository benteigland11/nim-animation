#!/usr/bin/env bash
set -euo pipefail
destination=${1:?usage: render.sh OUTPUT_DIR [--resume|--cut]}
case ${2:-} in
  '') mkdir -p "$(dirname "$destination")"; mkdir -p "$destination" ;;
  --resume) test -x "$destination/.work/play" && test -f "$destination/.work/timing.json" || exit 1 ;;
  --cut) test -d "$destination/.work/film" ;;
  *) echo 'Expected --resume, --cut or no second argument' >&2; exit 1 ;;
esac
out=$(realpath "$destination")
work=$out/.work
cd "$(dirname "$0")/../.."
export OPENBLAS_NUM_THREADS=1
scene=examples/cafe
if [[ -z ${2:-} ]]; then
  python3 -B "$scene/score.py" "$work"
  nim c --hints:off -d:release --threads:on --parallelBuild:12 --passC:-march=native \
    --nimcache:"$work/cache" -o:"$work/play" "$scene/thursday.nim"
fi
if [[ ${2:-} != --cut ]]; then
  pending=()
  for frame in {0..1980}; do
    printf -v file '%s/film/%04d.ppm' "$work" "$frame"
    # P6 header plus three bytes per pixel. A killed write may leave a partial file.
    if [[ ! -f $file || $file -ot $work/play ]] || [[ $(stat -c %s "$file") != 1658896 ]]; then
      pending+=("$frame")
    fi
  done
  if (( ${#pending[@]} )); then
    "$work/play" "$work" 4 "${WORKERS:-24}" "${pending[@]}"
  fi
fi
python3 -B "$scene/room.py" "$out"
ffmpeg -y -v error -nostdin -framerate 24 -i "$work/film/%04d.ppm" -i "$work/mix.wav" \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' \
  -c:v libx264 -crf 14 -profile:v high -pix_fmt yuv420p -preset slow -g 48 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart \
  -c:a aac -b:a 256k -metadata title='You Quit' "$out/You-Quit.mp4"
python3 -B "$scene/finish.py" "$out"
