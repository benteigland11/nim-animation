#!/usr/bin/env bash
# From repository root, pass the parent of gentle/ and brisk/.
set -euo pipefail
dir=${1:?Pass the render folder}
python3 -B examples/cafe/brake_sound.py "$dir/brisk" "$dir/gentle"
cd "$dir"
common=(-v error -y -xerror)
encode=(-c:v libx264 -crf 16 -pix_fmt yuv420p -colorspace bt709 -color_trc bt709
        -color_primaries bt709 -movflags +faststart -c:a aac -b:a 160k)
matrix='out_color_matrix=bt709:out_range=tv,setsar=1'
for take in gentle brisk; do
  test "$(find "$take/film" -name '*.ppm' | wc -l)" -eq 116
done
ffmpeg "${common[@]}" -framerate 24 -i 'brisk/film/%04d.ppm' -i brisk/tray.wav \
  -vf "scale=iw:ih:$matrix" "${encode[@]}" Last-orders.mp4
label="drawtext=font=Sans:fontcolor=white:fontsize=23:box=1:boxborderw=10:boxcolor=0x15181e@0.83:x=26:y=26"
ffmpeg "${common[@]}" -framerate 24 -i 'gentle/film/%04d.ppm' -framerate 24 \
  -i 'brisk/film/%04d.ppm' -i brisk/tray.wav -filter_complex \
  "[0:v]scale=960:540:$matrix,$label:text='Gentle stop'[a];[1:v]scale=960:540:$matrix,$label:text='Hard stop'[b];[a][b]vstack[out]" \
  -map '[out]' -map 2:a "${encode[@]}" Braking-comparison.mp4
for movie in Last-orders.mp4 Braking-comparison.mp4; do
  ffmpeg -v error -xerror -i "$movie" -f null -
  ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames,duration,width,height:format=size "$movie"
done
