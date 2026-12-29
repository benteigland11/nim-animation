#!/usr/bin/env bash
set -euo pipefail
dir=${1:?Pass the chime_player output folder}
python3 -B examples/cafe/chime_sound.py "$dir"
cd "$dir"
test "$(find film -name '*.ppm' | wc -l)" -eq 200
ffmpeg -v error -xerror -y -framerate 24 -i 'film/%04d.ppm' -i machine.wav \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' -c:v libx264 -crf 15 \
  -pix_fmt yuv420p -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
  -movflags +faststart -c:a aac -b:a 192k The-last-bell.mp4
ffmpeg -v error -xerror -i The-last-bell.mp4 -f null -
ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames,duration,width,height:format=size The-last-bell.mp4
