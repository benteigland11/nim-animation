#!/usr/bin/env bash
set -euo pipefail
d=${1:?output directory}
mkdir -p "$d"
nim c -d:release --hints:off -o:"$d/rehearse" examples/performance/rehearse.nim
# Split by parity to balance the more expensive multi-slice insert.
for version in 0 1; do
  for part in 0 1; do
    "$d/rehearse" "$d/v$version" "$version" $(seq "$part" 2 $((291+12*version))) >"$d/$version-$part.log" 2>&1 &
    pids+=("$!")
  done
done
for pid in "${pids[@]}"; do wait "$pid"; done
"$d/rehearse" "$d/v2" 2 $(seq 99 106)
