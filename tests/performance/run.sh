#!/usr/bin/env bash
# Run from repository root. Use --screen for the complete A4 picture and sound pass.
set -euo pipefail
d=${1:?output directory}
case "${2:---check}" in
  --screen) screen=yes ;;
  --check) screen=no ;;
  *) echo 'Expected --screen or --check' >&2; exit 2 ;;
esac
mkdir -p "$d/review"
export XDG_CACHE_HOME="$d/cache"
python3 -B tests/performance/reference.py | tee "$d/reference.log"
bash tests/performance/compiler.sh "$d/check" | tee "$d/neg.log"
nim c -r -d:release --hints:off -o:"$d/speech" tests/performance/speech.nim | tee "$d/speech.log"
nim c -r -d:release --hints:off -o:"$d/action" tests/performance/action.nim "$d" | tee "$d/action.log"
nim c -d:release --hints:off -o:"$d/trace" examples/performance/trace.nim
"$d/trace" corin budget 1 >"$d/review/budget.json"
"$d/trace" corin building 2 >"$d/building.json"
if "$d/trace" corin building 3 >"$d/missing.log" 2>&1; then exit 1; fi
grep -q 'Missing spoken word' "$d/missing.log"
if [[ $screen == yes ]]; then
  bash tests/performance/screen.sh "$d"
  python3 -B tests/performance/review.py "$d" "$d/review" | tee "$d/review.log"
fi
nim c -d:release -d:nimAllocStats --hints:off -o:"$d/scale" tests/performance/scale.nim
/usr/bin/time -f 'peak KiB %M' "$d/scale" 2>&1 | tee "$d/scale.log"
