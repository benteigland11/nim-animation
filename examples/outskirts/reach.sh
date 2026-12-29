#!/usr/bin/env bash
# Build the gesture, matched displacement study and surface audits.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:?usage: bash examples/outskirts/reach.sh output-directory [workers]}
workers=${2:-10}
mkdir -p "$out"
if [[ -n ${REACH_FRAMES:-} ]]; then
  frames=$REACH_FRAMES
else
  frames="$out/frames"
  nim c -d:release --path:src -o:"$out/reach" examples/outskirts/reach.nim
  "$out/reach" "$frames/front" 600 11 "$workers"
  "$out/reach" "$frames/detail" 600 11 "$workers" --detail
  "$out/reach" "$frames/map" 600 6 "$workers" --map
  "$out/reach" "$frames/full" 450 8 "$workers" --elbow
  "$out/reach" "$frames/flat" 450 8 "$workers" --elbow --flat
  "$out/reach" --motors > "$out/joints.csv"
  "$out/reach" --folds > "$out/fold.csv"
  "$out/reach" --folds --flat > "$out/flat.csv"
  "$out/reach" --gaps > "$out/contact.csv"
  "$out/reach" --gaps --free > "$out/control.csv"
fi
codec=(-c:v libx264 -preset slow -crf 12 -pix_fmt yuv420p -movflags +faststart)
ffmpeg -loglevel error -y -framerate 24 -i "$frames/front/%04d.ppm" "${codec[@]}" "$out/solt.mp4"
ffmpeg -loglevel error -y -framerate 24 -i "$frames/front/%04d.ppm" -framerate 24 -i "$frames/map/%04d.ppm" \
  -filter_complex "[0][1]hstack=inputs=2,pad=1200:796:0:0:0x0f1924,
  drawtext=font='DejaVu Sans':fontsize=22:fontcolor=0xe9eef5:x=28:y=748:text='Hand and sleeve contact',
  drawtext=font='DejaVu Sans Mono':fontsize=17:fontcolor=0xabc0d0:x=457:y=751:text='Frame %{n}',
  drawtext=font='DejaVu Sans':fontsize=20:fontcolor=0xe9eef5:x=623:y=749:text='Cloth movement',
  drawbox=x=838:y=750:w=18:h=18:t=fill:color=0x33597d,
  drawtext=fontsize=17:fontcolor=white:x=865:y=751:text='0',
  drawbox=x=904:y=750:w=18:h=18:t=fill:color=0x38bec7,
  drawtext=fontsize=17:fontcolor=white:x=931:y=751:text='1',
  drawbox=x=970:y=750:w=18:h=18:t=fill:color=0xfcb63d,
  drawtext=fontsize=17:fontcolor=white:x=997:y=751:text='3',
  drawbox=x=1036:y=750:w=18:h=18:t=fill:color=0xf04a20,
  drawtext=fontsize=17:fontcolor=white:x=1063:y=751:text='6+ mm'" \
  "${codec[@]}" "$out/contact.mp4"
# Show every solver sample used for filming, held twice for close inspection.
python3 -B examples/outskirts/reach_plot.py < "$out/contact.csv" |
  ffmpeg -loglevel error -y -framerate 12 -i "$frames/front/%04d.ppm" \
    -framerate 12 -i "$frames/detail/%04d.ppm" \
    -f rawvideo -pixel_format rgba -video_size 1200x272 -framerate 12 -i - \
    -filter_complex "[0][1]hstack=inputs=2[views];[views][2]vstack=inputs=2,fps=24" \
    "${codec[@]}" "$out/response.mp4"

review_pair() {
  python3 -B examples/outskirts/joint_plot.py "$1" "$out" |
    ffmpeg -loglevel error -y -framerate 12 -i "$frames/$2/%04d.ppm" \
      -framerate 12 -i "$frames/$3/%04d.ppm" \
      -f rawvideo -pixel_format rgba -video_size "$4" -framerate 12 -i - \
      -filter_complex "[0][1]hstack=inputs=2[views];[views][2]vstack=inputs=2,fps=24" \
      "${codec[@]}" "$out/$1.mp4"
}
review_pair joints front detail 1200x318
review_pair cloth flat full 900x278
