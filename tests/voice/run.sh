#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p "${1:?provide a scratch folder}"
d=$(cd "$1" && pwd)
paths=(--path:cg/modeling_glottal_pulse_nim/src --path:cg/modeling_acoustic_tube_nim/src --path:cg/bp_tract_voice_nim/src)
for suite in modeling_glottal_pulse_nim modeling_acoustic_tube_nim bp_tract_voice_nim; do
  nim c -r -d:release --hints:off "${paths[@]}" -o:"$d/$suite" cg/"$suite"/tests/test_*.nim
done
nim c -r -d:release --hints:off -o:"$d/controls" tests/voice/controls.nim
reject() {
  if nim check -d:"$1" tests/voice/reject.nim >"$d/$1.log" 2>&1; then
    echo "Compiler accepted $1" >&2
    exit 1
  fi
  grep -m 1 "$2" "$d/$1.log"
}
reject duplicate 'duplicate voice key'
reject malformed 'expected key name'
reject backwards 'non-increasing sample'
reject invalidArea 'invalid area'
reject invalidSeal 'invalid gesture'
nim c -r -d:release --hints:off -o:"$d/impulse" tests/voice/impulse.nim "$d"
python3 -B tests/voice/resonance.py "$d"
nim c -r -d:release --hints:off -o:"$d/render" examples/voice/render.nim "$d"
# Run in an empty working directory without external speech executables.
other=$(mktemp -d "$d/isolated.XXXXXX")
(cd "$other" && PATH='' "$d/render" .)
cmp "$d/controls.wav" "$other/controls.wav"
cmp "$d/budget.wav" "$other/budget.wav"
python3 -B tests/voice/measure.py "$d"
