#!/usr/bin/env bash
# Compare two performances using the existing camera, eyeline and film machinery.
set -euo pipefail
prepared=$(realpath "${1:?pass a prepared café folder containing .work/mix.wav}")
work=$(realpath -m "${2:?pass a fresh comparison directory}")
cd "$(dirname "$0")/../../.."
test -f "$prepared/.work/mix.wav"
mkdir -p "$(dirname "$work")"
mkdir "$work" # Each variant owns its complete temporal history.
cp -r "$prepared/.work"/{mix.wav,voices,timing.json} "$work/"
export SCULPT_GPU="${SCULPT_GPU:-7900 XTX}" SCULPT_SPP=4 SCULPT_HERO=1
export SCULPT_PIPELINE=1 SCULPT_RESIDENT=1 SCULPT_HIP=1 SCULPT_OVERLAP=1
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
export OPENBLAS_NUM_THREADS=1
for name in door hold; do
  mkdir "$work/$name"
  ln -s ../timing.json ../voices "$work/$name/"
  flags=()
  if [[ $name == hold ]]; then flags+=(-d:holdLook); fi
  nim c -d:release --threads:on --hints:off --parallelBuild:14 --passC:-march=native \
    -d:sculptDevelopment -d:animWithGl -d:quitTell "${flags[@]}" --nimcache:"$work/cache" \
    -o:"$work/$name/play" examples/cafe/you_quit.nim
done
render_range() {
  "$work/$1/play" "$work/$1" gpu "${WORKERS:-12}" "$2" "$3" >>"$work/$1/gpu.log"
}
render_range door 255 441
render_range hold 309 441
render_range door 576 666
python3 -B examples/cafe/tell/showcase.py "$work"
