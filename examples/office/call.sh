#!/usr/bin/env bash
# Build the alternate take with the locked readings. No voice service required.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:?Choose a new output folder}
mkdir -p "$(dirname "$out")"
mkdir "$out"
df -h "$out"
export SCULPT_LOAD=call SCULPT_VALE=stern
export SCULPT_GPU="${SCULPT_GPU:-7900 XTX}"
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
nim c --hints:off --threads:on -d:release -d:sculptDevelopment -d:animWithGl \
  --nimcache:"$out/cache" -o:"$out/player" examples/office/player.nim
"$out/player" "$out/take" film
nim c -r --hints:off -d:release --nimcache:"$out/soundcache" -o:"$out/foley" \
  examples/office/call_foley.nim "$out/take"
python3 -B examples/office/call_mix.py "$out/take"
./sculpt audio-check "$out/take/mix.wav"
python3 -B examples/office/call_export.py "$out/take" "$out/at-the-gate.mp4"
# The export validates frame count, duration and both clocks before cleanup.
find "$out/take/film" -maxdepth 1 -type f -name '[0-9]*.ppm' -delete
