#!/usr/bin/env bash
# Assemble three matched GPU captures. Run from the project root.
set -euo pipefail
root=${1:?Pass the directory containing the three takes}
output=${2:?Pass a new output MP4 filename}
case ${3:-loads} in
  loads)
    variants=(intent-light intent-hot intent-heavy)
    labels=('ROOM TEMP   /   460 g' 'HOT   /   460 g' 'WEIGHTED   /   5 kg') ;;
  grips)
    variants=(intent-hot handle-coffee handle-broth)
    labels=('ORIGINAL' 'ONE HAND' 'HANDLE THEN CRADLE') ;;
  stance)
    variants=(handle-coffee aside-coffee aside-broth)
    labels=('PREVIOUS' 'SIDE REACH' 'SIDE REACH + SUPPORT')
    if [[ -d "$root/aside-front" ]]; then
      variants[0]=aside-front
      labels[0]='FRONT'
    fi ;;
  *) echo "Expected loads, grips or stance" >&2; exit 1 ;;
esac
inputs=()
for variant in "${variants[@]}"; do
  take="$root/$variant"
  cmp "$root/${variants[0]}/film/final.json" "$take/film/final.json"
  if [[ ${3:-loads} == stance ]]; then
    # Turning the stop moves the sole locations. Preserve event timing.
    python3 - "$root/${variants[0]}/foley.json" "$take/foley.json" <<'PYTHON'
import json, sys
def cues(path):
    with open(path) as stream:
        sheet = json.load(stream)
    return sheet["samples"], [(h["id"], h["tick"]) for h in sheet["impacts"]]
if cues(sys.argv[1]) != cues(sys.argv[2]):
    sys.exit("Contact cues differ")
PYTHON
  else
    cmp "$root/${variants[0]}/foley.json" "$take/foley.json"
  fi
  for n in {418..456}; do
    test -s "$take/film/0$n.ppm" || { echo "Missing frame $n of $variant" >&2; exit 1; }
  done
  inputs+=(-framerate 24 -start_number 418 -i "$take/film/%04d.ppm")
done
# Same crop for every take. Repeat the movement at half speed without interpolation.
ffmpeg -v error -n "${inputs[@]}" -filter_complex "
  [0:v]crop=2*round(iw*144/960):2*round(ih*168/400):(iw-ow)/2:round(ih*56/400)[a];
  [1:v]crop=2*round(iw*144/960):2*round(ih*168/400):(iw-ow)/2:round(ih*56/400)[b];
  [2:v]crop=2*round(iw*144/960):2*round(ih*168/400):(iw-ow)/2:round(ih*56/400)[c];
  [a][b][c]hstack=inputs=3,trim=end_frame=39,pad=iw:ih+76:0:44:color=0x151613,
    drawtext=text='${labels[0]}':fontsize=15:x=w/6-tw/2:y=14:fontcolor=0xfff3dc,
    drawtext=text='${labels[1]}':fontsize=15:x=w/2-tw/2:y=14:fontcolor=0xfff3dc,
    drawtext=text='${labels[2]}':fontsize=15:x=w*5/6-tw/2:y=14:fontcolor=0xfff3dc,
    split[r][s];
  [r]drawtext=text='REAL TIME':fontsize=13:x=(w-tw)/2:y=h-21:fontcolor=0xd8c9ae[m];
  [s]setpts=2*PTS,fps=24,drawtext=text='HALF SPEED':fontsize=13:x=(w-tw)/2:y=h-21:fontcolor=0xd8c9ae[n];
  [m][n]concat=n=2:v=1:a=0[out]" -map '[out]' -c:v libx264 -pix_fmt yuv420p -crf 14 -movflags +faststart "$output"
