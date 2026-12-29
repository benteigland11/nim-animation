#!/usr/bin/env bash
# Build one take. Zero gives the original, 12 adds half a second at 24 fps.
set -euo pipefail
d=${1:?new output folder}
delay=${2:-0}
[[ "$delay" =~ ^(0|[1-9][0-9]*)$ ]] || { echo 'Enter extra frames as a nonnegative integer' >&2; exit 2; }
if [[ -e "$d" ]]; then echo 'Choose a new folder for this take' >&2; exit 2; fi
mkdir -p "$d"
export XDG_CACHE_HOME="$d/cache"
python3 -B tests/performance/reference.py
for target in rehearse manifest; do
  nim c -d:release -d:replyDelay="$delay" --hints:off -o:"$d/$target" "examples/performance/$target.nim"
done
count=$("$d/manifest" "$d")
for lane in 0 1 2 3; do
  "$d/rehearse" "$d/v1" 1 $(seq "$lane" 4 "$((count-1))") >"$d/$lane.log" 2>&1 &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done
python3 -B examples/performance/assemble.py "$d"
echo "$d/review/rehearsal.mp4"
