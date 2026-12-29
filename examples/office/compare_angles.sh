#!/usr/bin/env bash
# Four simultaneous cameras on the same 24 fps office clip, without retiming.
set -euo pipefail
root=${1:-evidence/office}
output=${2:-"$root/walk-angles.mp4"}
views=(walk-side walk-reverse walk-quarter office-full)
labels=('PROFILE' 'HIGH REVERSE' 'THREE-QUARTER' 'HEAD-ON')
inputs=()
filters=""
for i in "${!views[@]}"; do
  path="$root/${views[i]}.mp4"
  info=$(ffprobe -v error -count_frames -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,duration,nb_read_frames -of csv=p=0 "$path")
  if [[ $info != '2304,960,24/1,5.000000,120' ]]; then
    echo "Expected 120 full delivery frames at 24 fps in $path, got $info" >&2
    exit 1
  fi
  inputs+=(-i "$path")
  # Leave the whole vertical gate visible so toes remain in frame.
  filters+="[$i:v]crop=1708:960,scale=1280:720:flags=lanczos,drawtext=font='DejaVu Sans':text='${labels[i]}':fontsize=21:fontcolor=0xfff2df:x=32:y=27:box=1:boxborderw=10:boxcolor=0x101318@0.65[p$i];"
done
filters+="[p0][p1][p2][p3]xstack=inputs=4:layout=0_0|w0_0|0_h0|w0_h0,drawbox=x=1278:y=0:w=4:h=ih:t=fill:color=0x101318,drawbox=x=0:y=718:w=iw:h=4:t=fill:color=0x101318[out]"
ffmpeg -v error -xerror -n "${inputs[@]}" -filter_complex "$filters" -map '[out]' \
  -frames:v 120 -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
  -c:v libx264 -threads 8 -pix_fmt yuv420p -crf 13 -movflags +faststart "$output"
