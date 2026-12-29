#!/usr/bin/env bash
set -euo pipefail
d=${1:?build folder}
mkdir -p "$d"
src=tests/performance/reject.nim
nim c -r --expandMacro:performance -o:"$d/small" "$src" >"$d/macro.log" 2>&1
sed -n '/expanded macro:/,/ExpandMacro/p' "$d/macro.log" >"$d/expansion.txt"
reject() {
  if nim check -d:"$1" "$src" >"$d/$1.log" 2>&1; then exit 1; fi
  grep -m 1 "$2" "$d/$1.log"
}
reject duplicate 'Duplicate mark, first at'
reject cycle 'Cyclic mark'
reject dangling 'Unresolved mark'
reject wrongActor 'type mismatch'
reject wrongLane 'type mismatch'
reject overrun 'Invalid curve'
reject badStrength 'Invalid curve'
reject conflict 'Exclusive writers'
reject negative 'Mark outside performance'
