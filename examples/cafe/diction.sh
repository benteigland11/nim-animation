#!/usr/bin/env bash
# Compare articulation or dentition, on the original PCM clock.
set -euo pipefail
work=$(realpath "${1:?usage: diction.sh PREPARED_WORK NEW_OUTPUT [--encode|--dental|--encode-dental]}")
dir=$(realpath -m "${2:?provide a new output directory}")
cd "$(dirname "$0")/../.."
# Each excerpt starts and ends on the 24 fps grid of the uncut mix.
lines=(0 4 8)
starts=(45 664 1503)
ends=(129 692 1573)
baseline=(0)
left=Original
right=Expressive
case ${3:-} in
  --dental|--encode-dental) baseline=(1 --stock); left="Shared teeth"; right="Individual teeth and tongue" ;;
  ""|--encode) ;;
  *) echo "Unknown option $3" >&2; exit 2 ;;
esac
if [[ ${3:-} != --encode* ]]; then
  mkdir "$dir"
  nim c --hints:off -d:release -d:sculptDevelopment --threads:on \
    --nimcache:"$dir/cache" -o:"$dir/study" examples/cafe/diction_study.nim
  for i in "${!lines[@]}"; do
    bounds=("${lines[i]}" "${starts[i]}" "${ends[i]}")
    "$dir/study" "$work" "$dir/before" "${bounds[@]}" "${baseline[@]}"
    "$dir/study" "$work" "$dir/after" "${bounds[@]}" 1
  done
fi
inputs=()
filter=''
clips=''
for i in "${!lines[@]}"; do
  first=${starts[i]}
  past=${ends[i]}
  for side in before after; do
    inputs+=(-framerate 24 -start_number "$first" -i "$dir/$side/%04d.ppm")
    for ((f=first;f<past;f++)); do
      printf -v name '%04d.ppm' "$f"
      test -s "$dir/$side/$name" || { echo "Missing $side/$name" >&2; exit 1; }
    done
  done
  filter+="[$((i*2)):v][$((i*2+1)):v]hstack,trim=end_frame=$((past-first)),setpts=PTS-STARTPTS[v$i];"
  filter+="[$((2*${#lines[@]})):a]atrim=start_sample=$((first*2000)):end_sample=$((past*2000)),asetpts=PTS-STARTPTS[a$i];"
  clips+="[v$i][a$i]"
done
filter+="$clips concat=n=${#lines[@]}:v=1:a=1[pairs][audio];"
filter+="[pairs]pad=800:484:0:0:color=0x121519,drawbox=x=399:y=0:w=2:h=432:color=0x121519:t=fill,"
filter+="drawtext=font=Inter:text='$left':fontcolor=0xDEE0E4:fontsize=19:x=200-text_w/2:y=450,"
filter+="drawtext=font=Inter:text='$right':fontcolor=0xF6CB8D:fontsize=19:x=600-text_w/2:y=450[video]"
ffmpeg -y -v error -nostdin "${inputs[@]}" -i "$work/mix.wav" -filter_complex "$filter" \
  -map '[video]' -map '[audio]' -r 24 -c:v libx264 -crf 13 -pix_fmt yuv420p \
  -preset fast -c:a aac -b:a 224k -movflags +faststart "$dir/Mouth-study.mp4"
