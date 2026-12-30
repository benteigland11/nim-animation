#!/usr/bin/env bash
# deliver.sh WORK NAME : encode the frames with the mix, then decode the result and
# count what came back.
set -euo pipefail
work=${1:?render folder}
name=${2:?name of the film}
read -r fps frames < <(python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); print(e["fps"],e["frames"])' "$work/cues.json")
test "$(find "$work/film" -name '*.ppm' | wc -l)" = "$frames"
color=(-pix_fmt yuv420p -colorspace bt709 -color_trc bt709 -color_primaries bt709 -movflags +faststart)
ffmpeg -loglevel error -xerror -y -framerate "$fps" -i "$work/film/%04d.ppm" -i "$work/mix.wav" -map 0:v -map 1:a \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv:flags=lanczos,setsar=1' \
  -c:v libx264 -threads 8 -crf 15 "${color[@]}" -c:a aac -ar 48000 -b:a 224k "$work/$name.mp4"
got=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$work/$name.mp4")
test "$got" = "$frames"
echo "$work/$name.mp4: $got frames at $fps fps"
