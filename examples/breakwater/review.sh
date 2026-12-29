#!/usr/bin/env bash
set -euo pipefail
dir=${1:?Pass the film output directory}
mode=${2:-full}
if [[ "$mode" != full && "$mode" != pump && "$mode" != lift ]]; then echo 'Expected full, pump or lift' >&2; exit 2; fi
if (( $# > 2 )); then echo "The story cut has no insert. Use pump for a separate inspection." >&2; exit 2; fi
# Rehearsal and the player use the same named half-open ranges.
read -r frames first past marks < <(python3 - "$dir" "$mode" <<'RANGES'
import json, sys
from pathlib import Path
folder, mode = Path(sys.argv[1]), sys.argv[2]
timeline = json.loads((folder/"edit.json").read_text())
if (mode=="pump") != (timeline["mode"]=="pump"):
    raise SystemExit("Rehearse with the pump argument only for a separate inspection")
samples = json.loads((folder/"sounds.json").read_text())["samples"]
first,past = timeline["grille" if mode=="pump" else "lift"]
if timeline["fps"] != 24 or samples%2000 or not 0 <= first < past <= samples//2000:
    raise SystemExit("Invalid rehearsal ranges")
print(samples//2000,first,past,"+".join(f"eq(n,{n})" for n in timeline["marks"]))
RANGES
)
nim c -r -d:release --hints:off --nimcache:"$dir/mix-cache" -o:"$dir/mix" examples/breakwater/mix.nim "$dir"
python3 -B examples/breakwater/mix.py "$dir"
source_frames=print
count=$((past-first))
if [[ "$mode" == full ]]; then lo=0; hi=$((frames-1))
else lo=$first; hi=$((past-1)); fi
nim c -r -d:release --hints:off --nimcache:"$dir/print-cache" -o:"$dir/print-film" \
  examples/breakwater/print_pump.nim "$dir/film" "$dir/$source_frames" "$lo" "$hi"
cd "$dir"
encode() {
  ffmpeg -v error -xerror -y -framerate 24 -start_number 0 -i "$source_frames/%04d.ppm" -i rescue.wav \
    -vf "scale=$1:out_color_matrix=bt709:out_range=tv:flags=lanczos,setsar=1" \
    -frames:v "$frames" -c:v libx264 -threads 10 -crf "$2" -pix_fmt yuv420p \
    -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
    -movflags +faststart -c:a aac -b:a 192k "$3"
  ffmpeg -v error -xerror -i "$3" -f null -
  ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames,duration,width,height:format=size "$3"
}
if [[ "$mode" == full ]]; then
  encode iw:ih 15 Breakwater.mp4
  encode 1008:432 19 Breakwater-Mobile.mp4
fi
encode_range() {
  local fade
  fade=$(awk -v n="$count" 'BEGIN {printf "%.8f",n/24-0.05}')
  ffmpeg -v error -xerror -y -framerate 24 -start_number "$first" -i "$source_frames/%04d.ppm" -i rescue.wav \
    -frames:v "$count" -threads 8 \
    -af "atrim=start_sample=$((first*2000)):end_sample=$((past*2000)),asetpts=PTS-STARTPTS,volume=0.8,afade=t=in:d=0.01,afade=t=out:st=$fade:d=0.05" \
    -vf "scale=$1:out_color_matrix=bt709:out_range=tv:flags=lanczos,setsar=1" \
    -colorspace bt709 -color_trc bt709 -color_primaries bt709 -c:v libx264 -crf "$2" -pix_fmt yuv420p \
    -c:a aac -b:a 192k -movflags +faststart "$3"
}
if [[ "$mode" == pump ]]; then
  encode_range 1680:720 15 Breakwater-Mechanism.mp4
  encode_range iw:ih 13 Breakwater-Mechanism-Master.mp4
  ffmpeg -v error -xerror -y -i Breakwater-Mechanism.mp4 \
    -vf "select='eq(n,0)+eq(n,11)+eq(n,17)+eq(n,22)+eq(n,28)+eq(n,39)+eq(n,48)+eq(n,60)+eq(n,71)',scale=448:192,tile=3x3:padding=4:color=black" \
    -frames:v 1 -q:v 2 preview.jpg
else
  encode_range 1680:720 16 Breakwater-Lift.mp4
  ffmpeg -v error -xerror -y -i Breakwater-Lift.mp4 \
    -vf "select='not(mod(n,12))+eq(n,$((count-1)))',scale=490:210,tile=2x5:padding=3:color=black" -frames:v 1 -q:v 2 lift.jpg
fi
if [[ "$mode" == full ]]; then
  ffmpeg -v error -xerror -y -i Breakwater.mp4 \
  -vf "select='$marks',scale=560:240,tile=3x3:padding=4:color=black" \
  -frames:v 1 -q:v 2 preview.jpg
fi
python3 - "$mode" "$frames" "$count" <<'PY'
import sys
import subprocess
import numpy as np

movies = []
if sys.argv[1] == "pump":
    movies.append("Breakwater-Mechanism.mp4")
if sys.argv[1] != "pump":
    movies.append("Breakwater-Lift.mp4")
if sys.argv[1] == "pump":
    movies.append("Breakwater-Mechanism-Master.mp4")
elif sys.argv[1] == "full":
    movies.extend(["Breakwater.mp4", "Breakwater-Mobile.mp4"])
for movie in movies:
    frames = int(sys.argv[3] if "-" in movie and "Mobile" not in movie else sys.argv[2])
    expected = frames * 2000
    def decode(*options):
        return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", movie, *options, "-"])
    images = decode("-vf", "scale=168:72", "-pix_fmt", "gray", "-f", "rawvideo")
    stride = 168*72
    unique = len({images[i:i+stride] for i in range(0, len(images), stride)})
    if len(images) != frames*stride or unique != frames:
        raise ValueError(f"{movie} has missing or repeated frames")
    sound = np.frombuffer(decode("-ar", "48000", "-ac", "2", "-f", "f32le"), dtype="<f4")
    peak = np.max(abs(sound))
    if not expected <= len(sound)//2 < expected+1024 or not 0 < peak < 1:
        raise ValueError(f"{movie} failed audio length or peak check")
    print(f"{movie} decoded {unique} unique frames, audio peak {peak:.3f}")
PY
