#!/usr/bin/env bash
# Three synchronized single-angle player clips. Use the same moving crop
# for all three so differences in weight and posture survive the framing.
set -euo pipefail
root=${1:?Path to the stern, settled and antsy render directories}
out=${2:-"$root/temperaments.mp4"}
inputs=()
filters=""
panels=""
titles=""
i=0
for role in stern settled antsy; do
  film="$root/$role/film"
  cmp "$root/stern/film/final.json" "$film/final.json"
  for f in {453..572}; do
    frame=$(printf '%s/%04d.ppm' "$film" "$f")
    [[ -s "$frame" ]] || { echo "Missing $frame" >&2; exit 1; }
  done
  inputs+=(-framerate 24 -start_number 453 -i "$film/%04d.ppm")
  filters+="[$i:v]crop=2*round(iw*152/960):ih:x='round(iw/960*(129+408*clip((n-10)/81,0,1)))':y=0[p$i];"
  panels+="[p$i]"
  titles+=",drawtext=font='DejaVu Sans\:style=Bold':text=${role^^}:fontsize=16:fontcolor=0xffecce:x=w*$((1+2*i))/6-text_w/2:y=15"
  i=$((i+1))
done
# Lift the dark suit equally across readings for this review.
filters+="$panels hstack=inputs=3,format=yuv444p,eq=gamma=1.18,pad=iw:ih+44:0:44:color=0x171a20"
for edge in 1 2; do
  filters+=",drawbox=x=iw*$edge/3-1:y=0:w=2:h=ih:color=0x171a20:t=fill"
done
ffmpeg -v error -n "${inputs[@]}" -filter_complex "$filters$titles[out]" -map '[out]' \
  -frames:v 120 -c:v libx264 -crf 13 -pix_fmt yuv420p -movflags +faststart "$out"
