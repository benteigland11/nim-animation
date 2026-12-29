#!/usr/bin/env bash
# Run from the repository or source kit root.
set -euo pipefail
d=${1:?new output folder}
width=${WIDTH:-624}
spp=${SPP:-14}
workers=${WORKERS:-5}
lanes=${LANES:-4}
for value in "$width" "$spp" "$workers" "$lanes"; do
  [[ "$value" =~ ^[1-9][0-9]*$ ]] || { echo 'Expected positive integers' >&2; exit 2; }
done
(( width % 24 == 0 && lanes <= 360 )) || { echo 'Use a multiple of 24 for width and at most 360 lanes' >&2; exit 2; }
mkdir "$d"
mkdir "$d/v1"
voice=()
case ${VOICE:-performed} in
  performed) voice=(-d:performed) ;;
  note) voice=(-d:performed -d:directorNote) ;;
  both) voice=(-d:performed -d:directorNote -d:hearHerOut) ;;
  listen) voice=(-d:performed -d:hearHerOut) ;;
  prosody) voice=(-d:performed -d:voiceOnly) ;;
  directed) voice=(-d:performed -d:directedGestures) ;;
  scratch) ;;
  *) echo "Choose VOICE=performed, note, listen, both, prosody, directed or scratch" >&2; exit 2 ;;
esac
nim c -d:release "${voice[@]}" --hints:off --nimcache:"$d/cache" -o:"$d/stage" examples/performance/budget.nim
"$d/stage" "$d" "$width" "$spp" "$workers"
pids=()
for ((lane=0;lane<lanes;lane++)); do
  "$d/stage" "$d/v1" "$width" "$spp" "$workers" $(seq "$lane" "$lanes" 359) >"$d/lane-$lane.log" 2>&1 &
  pids+=("$!")
done
failed=0
for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
if (( failed )); then echo "Check $d/lane-*.log" >&2; exit 1; fi
python3 -B examples/performance/assemble.py "$d" --room
