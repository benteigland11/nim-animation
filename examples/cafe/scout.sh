#!/usr/bin/env bash
# Survey an unrendered screenplay using a prepared You Quit dialogue directory.
set -euo pipefail
if [[ $# != 3 && $# != 4 ]]; then
  echo "usage: bash examples/cafe/scout.sh WORK FRAME NEW_DIRECTORY [corin|tovin|vale]" >&2
  exit 2
fi
work=$(realpath "$1")
frame=$2
dest=$(realpath -m "$3")
if [[ ! -f $work/timing.json || ! -d $work/voices || -e $dest ]]; then
  echo 'Choose a prepared dialogue folder and a new survey destination' >&2
  exit 2
fi
cd "$(dirname "$0")/../.."
build=${SCULPT_SCOUT_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/nim/you_quit_scout}
mkdir -p "$build"
exec 9>"$build/lock"
flock 9
nim c --hints:off --threads:on -d:release -d:sculptDevelopment -d:quitCameraPlan -d:quitStory \
    -d:quitService -d:animWithGl --passC:-march=native --parallelBuild:12 \
    --nimcache:"$build/cache" -o:"$build/play" examples/cafe/you_quit.nim
export SCULPT_GPU="${SCULPT_GPU:-7900 XTX}"
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
"$build/play" "$work" scout "${WORKERS:-12}" "$frame" "$dest" "${@:4}"
"$build/play" "$work" reading > "$dest/reading.json"
python3 -B examples/sculpt/scout.py "$dest" --title 'You Quit'
echo "$dest/survey.jpg"
