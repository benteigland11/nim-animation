#!/usr/bin/env bash
# Run from the repo root. Deliver to a separate folder and check both files.
set -euo pipefail
work=${1:?render folder}
dest=${2:?delivery folder}
mkdir -p "$dest"
read -r fps frames < <(python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); print(e["fps"],e["frames"])' "$work/cues.json")
nim c -d:release --hints:off --warnings:off -d:sculptDevelopment --nimcache:"$work/printCache" -o:"$work/print" examples/breakwater/print_pump.nim
video=(-map 0:v -map 1:a -c:v libx264 -threads 8 -pix_fmt yuv420p -colorspace bt709 -color_trc bt709 -color_primaries bt709 -movflags +faststart -c:a aac -ar 48000)
"$work/print" "$work/film" - 0 "$((frames-1))" | ffmpeg -loglevel error -xerror -y -framerate "$fps" -f image2pipe -c:v ppm -i - -i "$work/mix.wav" \
  "${video[@]}" -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv:flags=lanczos,setsar=1' -crf 15 -b:a 224k "$dest/Switchback.mp4" \
  "${video[@]}" -vf 'scale=1176:504:out_color_matrix=bt709:out_range=tv:flags=lanczos,setsar=1' -crf 21 -b:a 160k "$dest/Switchback-Mobile.mp4"
python3 examples/crossing/verify.py "$work/cues.json" "$dest/Switchback.mp4" "$dest/Switchback-Mobile.mp4"
