#!/usr/bin/env bash
# Reuse the untouched Thermal exposures, including their original cut points.
set -euo pipefail
if [[ $# != 5 ]]; then
  echo 'usage: bash examples/market/continuous.sh roving lead gossamer thermal-edit fresh-directory' >&2
  exit 2
fi
wide=$(realpath "$1")
portrait=$(realpath "$2")
silk=$(realpath "$3")
previous=$(realpath "$4")
mkdir -- "$5"
out=$(realpath "$5")
cd -- "$(dirname -- "$0")/../.."
nim c -d:thermal -d:continuous -d:release --threads:on --path:src --hints:off --nimcache:"$out/cache" \
  -o:"$out/render" examples/market/leeward.nim
"$out/render" "$out/new"
"$out/render" "$out/flight" lead
"$out/render" "$out/new" film {179..195} {231..263} {334..359} | tee "$out/render.log"
"$out/render" "$out/replay" film 359 184 239 263 244
for i in {0162..0178} {0196..0230} {0264..0333}; do
  ln -s "$(realpath -e "$previous/$i.ppm")" "$out/new/$i.ppm"
done
for i in {0162..0239}; do ln -s "$out/new/$i.ppm" "$out/flight/$i.ppm"; done
python3 -B examples/market/loom_cut.py --lead "$wide" "$portrait" "$silk" "$out/flight" "$out/lead"
python3 -B examples/market/thermal_cut.py --continuous "$out/lead" "$out/new" "$out/edit"
