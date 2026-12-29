#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=${1:?provide an output folder}
mkdir -p "$d/frames"
nim c -r -d:release --hints:off -o:"$d/render" examples/voice/render.nim "$d"
nim c -d:release --hints:off -o:"$d/portrait" examples/voice/portrait.nim
for part in 0 1 2; do
  "$d/portrait" "$d/frames" $(seq "$part" 3 71) >"$d/frames-$part.log" 2>&1 &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done
bash examples/voice/encode.sh "$d"
