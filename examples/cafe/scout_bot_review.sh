#!/usr/bin/env bash
set -euo pipefail
dir=${1:?Pass the scout_bot_player output folder}

atom_dir=""
if [ -d "departments/sound-design/foley_lib/mech" ]; then
  atom_dir="departments/sound-design/foley_lib/mech"
elif [ -d ".cartograph/departments/sound-design/foley_lib/mech" ]; then
  atom_dir=".cartograph/departments/sound-design/foley_lib/mech"
fi

if [ -n "$atom_dir" ] && command -v nim >/dev/null 2>&1; then
  mixer_bin="$dir/.kestrel_foley_mixer"
  nim c -d:release --hints:off -p:cg/universal_foley_sampler_nim/src \
    -o:"$mixer_bin" examples/sfx/transformers_hybrid_showcase.nim
  "$mixer_bin" --motors-json "$atom_dir" "$dir/motors.json" "$dir/motors.wav"
  rm -f "$mixer_bin"
else
  python3 -B examples/cafe/scout_bot_mix.py "$dir"
fi

cd "$dir"
test "$(find film -name '*.ppm' | wc -l)" -eq 168
ffmpeg -v error -xerror -y -framerate 24 -i 'film/%04d.ppm' -i motors.wav \
  -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' -c:v libx264 -crf 15 \
  -pix_fmt yuv420p -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
  -movflags +faststart -c:a aac -b:a 192k Kestrel.mp4
ffmpeg -v error -xerror -i Kestrel.mp4 -f null -
ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames,duration,width,height:format=size Kestrel.mp4
