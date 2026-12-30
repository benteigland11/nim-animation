#!/usr/bin/env bash
# Remux only. Run from repo root against the rendered film and its own cues.
set -euo pipefail
film=${1:-build/underdog-film}
out=${2:-evidence/underdog}
src="$film/Underdog.mp4"
cues="$film/cues.json"
test -s "$src" && test -s "$cues" || { echo "Need $src and $cues" >&2; exit 1; }
mkdir -p "$out"
dest="$out/Underdog-Overdrive"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
nim c -d:release --threads:on -d:sculptDevelopment --hints:off --warnings:off \
    --nimcache:"$tmp/cache" -o:"$tmp/voices" examples/rematch/voices.nim
"$tmp/voices" "$cues" "$tmp/stems" --action examples/underdog/foley
python3 examples/underdog/mix.py "$cues" "$tmp/stems" "$dest.wav"
./sculpt audio-check "$dest.wav"
ffmpeg -y -v error -xerror -i "$src" -i "$dest.wav" -map 0:v:0 -map 1:a:0 \
    -c:v copy -c:a aac -b:a 320k -movflags +faststart "$dest.mp4"
ffmpeg -v error -xerror -i "$dest.mp4" -f null -
ffmpeg -v error -y -i "$dest.wav" -codec:a libmp3lame -q:a 2 "$dest.mp3"
ffmpeg -v error -xerror -i "$dest.mp3" -f null -
picture_hash() {
    ffmpeg -v error -i "$1" -map 0:v:0 -c:v copy -f hash -hash sha256 -
}
hash=$(picture_hash "$src")
test "$hash" = "$(picture_hash "$dest.mp4")"
echo "Original picture preserved $hash"
python3 - "$dest.mp4" "$cues" <<'PY'
import json, subprocess, sys
from fractions import Fraction
def streams(path):
    return json.loads(subprocess.check_output(
        ['ffprobe','-v','error','-of','json','-show_streams',path]))['streams']
v, a = streams(sys.argv[1])
c = json.load(open(sys.argv[2]))
assert int(v['nb_frames']) == c['frames'] and Fraction(v['avg_frame_rate']) == c['fps']
assert a['channels'] == 2 and a['sample_rate'] == '48000'
assert abs(float(a['duration']) - c['frames']/c['fps']) < 1/48000
print(v['nb_frames'], 'frames,', a['duration'], 'seconds, stereo', a['sample_rate'], 'Hz')
PY
