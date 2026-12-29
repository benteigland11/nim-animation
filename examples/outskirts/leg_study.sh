#!/usr/bin/env bash
# Run after passage.sh. The two profiles compare gait, the map isolates tissue.
set -euo pipefail
out=${1:?Usage: bash examples/outskirts/leg_study.sh passage-output}
before=${2:-evidence/tailoring/proportions/side.mp4}
mkdir -p "$out/map"
nim c --hints:off -d:release --path:src --nimcache:"$out/mapcache" -o:"$out/leg-study" examples/outskirts/leg_study.nim
"$out/leg-study" "$out/map" > "$out/travel.csv"
ffmpeg -loglevel error -y -framerate 24 -i "$out/map/%04d.ppm" \
  -c:v libx264 -crf 13 -pix_fmt yuv420p -movflags +faststart "$out/map.mp4"
# All sources start at frame zero. Duplicate each frame for half speed.
ffmpeg -loglevel error -y -i "$before" -framerate 24 -i "$out/side/%04d.ppm" \
  -framerate 24 -i "$out/map/%04d.ppm" -filter_complex "
  [0:v]scale=768:432,crop=336:432:200:0,setsar=1,pad=340:432:0:0:0x0b141e[a];
  [1:v]scale=768:432,crop=336:432:200:0,setsar=1,pad=340:432:0:0:0x0b141e[b];
  [2:v]scale=432:432,setsar=1[c];
  [a][b][c]hstack=inputs=3:shortest=1,pad=1112:518:0:48:0x0b141e,
  drawtext=text='Previous walk':fontsize=20:fontcolor=white:x=20:y=14,
  drawtext=text='Weight transfer + tissue':fontsize=20:fontcolor=white:x=360:y=14,
  drawtext=text='Tissue contribution':fontsize=20:fontcolor=white:x=700:y=14,
  drawtext=text='Solt   /   half speed':fontsize=16:fontcolor=0xb5c6d8:x=20:y=491,
  drawtext=text='Map compares identical joint paths':fontsize=16:fontcolor=0xb5c6d8:x=360:y=491,
  drawtext=text='0 mm':fontsize=16:fontcolor=0xb5c6d8:x=700:y=491,
  drawtext=text='1 mm':fontsize=16:fontcolor=0x42e0f1:x=840:y=491,
  drawtext=text='4 mm +':fontsize=16:fontcolor=0xffb359:x=1020:y=491,
  settb=1/24,setpts=2*N,fps=24,tpad=stop_mode=clone:stop=2,trim=end_frame=192" \
  -c:v libx264 -crf 13 -pix_fmt yuv420p -movflags +faststart "$out/compare.mp4"
