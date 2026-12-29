#!/usr/bin/env bash
# Render every exposure again and use the approved mix from the 18-second edit.
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "usage: bash examples/market/social_native.sh social fresh-directory" >&2
  exit 2
fi
social=$(realpath "$1")/.build
mkdir -- "$2"
out=$(realpath "$2")
cd -- "$(dirname -- "$0")/../.."
work="$out/.build"
mkdir -p "$work/frames" "$work/insert"
cp "$social"/{silk.wav,events.json,mix.json} "$work/"
nim c -r --hints:off --path:src --nimcache:"$work/clockcache" -o:"$work/clock" examples/market/pacing.nim >"$work/map"
cmp "$social/map" "$work/map"
for name in upstream leeward spindle gossamer; do
  nim c --threads:on --path:src -d:release -d:thermal -d:continuous -d:marketWidth=1920 \
    --passC:-march=native --passC:-ffp-contract=off --hints:off --parallelBuild:12 \
    --nimcache:"$work/cache-$name" -o:"$work/$name" "examples/market/$name.nim"
done
"$work/spindle" --bloom "$work/frames" overcrank {0..43}
"$work/upstream" --lead "$work/frames" overcrank {44..119}
"$work/gossamer" "$work/insert" film {90..161}
"$work/leeward" "$work/frames" paced {192..431}
python3 -B examples/market/social_cut.py --native "$out"
