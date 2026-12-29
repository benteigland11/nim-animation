#!/usr/bin/env bash
# Three cameras on one 48 kHz simulation. Refuse to mix old and new artifacts.
set -euo pipefail
if [[ $# != 2 && ! ( $# == 4 && $1 == cut ) ]]; then
  echo 'usage: bash examples/bell/render.sh wide|detail|compare|motion new-directory' >&2
  echo '       bash examples/bell/render.sh cut new-directory wide-directory detail-directory' >&2
  exit 2
fi
case "$1" in
  wide) options=(); width=704; spp=5; slices=2 ;;
  detail) options=(--detail); width=960; spp=8; slices=3 ;;
  compare|motion) options=() ;;
  cut)
    [[ $# == 4 ]] || { echo 'cut requires the wide and detail directories' >&2; exit 2; }
    wide=$(cd -- "$3" && pwd)
    detail=$(cd -- "$4" && pwd) ;;
  *) echo 'expected wide, detail, compare, motion or cut' >&2; exit 2 ;;
esac
mkdir -- "$2"
out=$(cd -- "$2" && pwd)
cd -- "$(dirname -- "$0")/../.."
nim c -d:release --path:src --hints:off --nimcache:"$out/cache" -o:"$out/render" examples/bell/bell.nim
if [[ $1 == compare ]]; then
  "$out/render" "$out/off" 896 12 2 0 82 143 --opaque --linear --fixed
  "$out/render" "$out/on" 896 12 2 0 82 143 --linear --fixed
elif [[ $1 == motion ]]; then
  "$out/render" "$out/fixed" 960 8 3 82 --detail --fixed
  "$out/render" "$out/adaptive" 960 8 3 82 --detail
  "$out/render" "$out/oracle" 960 4 24 82 --detail --fixed
else
  if [[ $1 == cut ]]; then
    # Keep the wide microphone through every cut so the ring decays continuously.
    python3 -B examples/bell/verify.py --pair "$wide" "$detail"
    cp "$wide"/{events.json,audit.json,bell.wav} "$out/"
    "$out/render" "$out/frames" 704 9 3 {38..63} --insert | tee "$out/render.log"
    for f in {0..37} {112..143}; do
      cp "$wide/frames/$(printf '%04d' "$f").ppm" "$out/frames/"
    done
    ffmpeg -n -v error -start_number 64 -i "$detail/frames/%04d.ppm" -frames:v 48 \
      -vf scale=704:396:flags=lanczos -start_number 64 "$out/frames/%04d.ppm"
  else
    "$out/render" "$out" events "${options[@]}"
    python3 -B examples/bell/sound.py "$out"
    "$out/render" "$out/frames" "$width" "$spp" "$slices" {0..143} "${options[@]}" | tee "$out/render.log"
  fi
  ffmpeg -n -v error -framerate 24 -i "$out/frames/%04d.ppm" -i "$out/bell.wav" \
    -c:v libx264 -crf 13 -preset slow -pix_fmt yuv420p -movflags +faststart \
    -c:a aac -b:a 256k "$out/evening-wind.mp4"
fi
python3 -B examples/bell/verify.py "$out"
