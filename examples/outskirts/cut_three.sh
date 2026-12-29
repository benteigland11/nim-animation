#!/usr/bin/env bash
# Make a straight cut from the three complete, independently rendered sequences.
set -euo pipefail
cd "${1:?usage: bash examples/outskirts/cut_three.sh FRAME_DIRECTORY}"
encode=(-c:v libx264 -preset slow -crf 11 -pix_fmt yuv420p -movflags +faststart)
for name in call trim orbit; do
  frames=60
  if [[ "$name" == trim ]]; then frames=48; fi
  for ((i=0; i<frames; ++i));do
    printf -v image '%s/%04d.ppm' "$name" "$i"
    [[ -s "$image" ]] || { echo "Missing $image" >&2; exit 1; }
  done
  ffmpeg -v error -y -framerate 24 -i "$name/%04d.ppm" -frames:v "$frames" "${encode[@]}" "Tovin-$name.mp4"
done
ffmpeg -v error -y -framerate 24 -i call/%04d.ppm -framerate 24 -i trim/%04d.ppm \
  -framerate 24 -i orbit/%04d.ppm -filter_complex \
  '[0:v]trim=end_frame=60[a];[1:v]trim=end_frame=48[b];[2:v]trim=end_frame=60[c];[a][b][c]concat=n=3:v=1:a=0' \
  "${encode[@]}" Tovin-three-scenes.mp4
