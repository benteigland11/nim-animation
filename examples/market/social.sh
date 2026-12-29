#!/usr/bin/env bash
# Rebuild The Dyer's Pass from Continuous and the three original listener takes.
set -euo pipefail
if [[ $# != 5 ]]; then
  echo "usage: bash examples/market/social.sh roving lead gossamer continuous fresh-directory" >&2
  exit 2
fi
wide=$(realpath "$1")
lead=$(realpath "$2")
insert=$(realpath "$3")
continuous=$(realpath "$4")
mkdir -- "$5"
out=$(realpath "$5")
cd -- "$(dirname -- "$0")/../.."
work="$out/.build"
mkdir -p "$work/film"
for shot in spindle upstream leeward; do
  nim c --threads:on --path:src -d:release -d:thermal -d:continuous --hints:off \
    --nimcache:"$work/cache-$shot" -o:"$work/$shot" examples/market/"$shot".nim
done
nim c -r --hints:off --path:src --nimcache:"$work/clockcache" -o:"$work/clock" examples/market/pacing.nim >"$work/map"
nim c -d:release --hints:off --nimcache:"$work/voice-cache" -o:"$work/voice" examples/voice/sigh.nim
python3 -B examples/market/social_mix.py "$wide" "$lead" "$insert" "$continuous" "$work"
"$work/spindle" --bloom "$work/film" overcrank {0..43}
"$work/upstream" --lead "$work/film" overcrank {44..119}
"$work/leeward" "$work/film" paced {220..279} {366..431}
python3 -B examples/market/social_cut.py "$continuous/edit" "$out"
ffmpeg -nostdin -v error -n -i "$work/film/0060.ppm" -vf 'crop=576:576:254:0,scale=1080:1080:flags=lanczos' \
  -frames:v 1 "$out/The-Dyers-Pass-Cover.png"
