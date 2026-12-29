#!/usr/bin/env bash
# Run from any directory. Keep rendered frames separate from the paddock study.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=${GT_WORK:-build/gt_live}
out=evidence/ford_gt/Live
src=examples/ford_gt
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
mkdir -p "$work/master" "$out"
df -h "$work"
compile() {
  nim c --threads:on --hints:off -d:release -d:sculptDevelopment --path:src --path:. \
    --nimcache:"$work/cache" -o:"$work/$1" "${@:2}" "$src/$1.nim"
}
case "${1:-render}" in
  render)
    compile reel -d:animWithGl -d:sculptRayQuery
    "$work/reel" --inspect --frames=0,78,151,159,164,168,179,211,299 >"$work/preflight.log"
    "$work/reel" "$work/master" film
    nim c --threads:on --hints:off -d:release -d:sculptDevelopment -d:animWithGl -d:sculptRayQuery \
      -d:gtStandingStudy --path:src --path:. --nimcache:"$work/study-cache" -o:"$work/locked-reel" "$src/reel.nim"
    mkdir -p "$work/locked"
    "$work/locked-reel" --inspect --frames=204,211,230,252,274,299 >"$work/locked.log"
    GT_WIDTH=1600 "$work/locked-reel" "$work/locked" film
    ;;
  finish) ;; # Use a completed render after a sound or encoding change.
  *) echo "usage: race.sh [render|finish]" >&2; exit 2 ;;
esac
compile check_race
"$work/check_race" "$work/master" | tee "$out/contacts.txt"
# One audit on the 48 Hz clock, interleaved across CPU workers.
compile check_clearance
mkdir -p "$work/clearance"
jobs=()
for ((i=0;i<8;i++)); do
  "$work/check_clearance" "$work/master" "$i" 598 8 >"$work/clearance/$i.log" &
  jobs+=("$!")
done
status=0
for pid in "${jobs[@]}"; do wait "$pid" || status=1; done
sort -k2,2n "$work"/clearance/[0-7].log >"$out/clearance.txt"
if ((status)); then
  grep '^crossing' "$out/clearance.txt" >&2 || true
  exit 1
fi
awk '$1!="sample" || $2!=NR-1 || $5!=0 {exit 1} END {if (NR!=599) exit 1}' "$out/clearance.txt"
compile apex_sound -d:gtRace
"$work/apex_sound" "$work"
python3 "$src/apex_mix.py" "$work"
python3 departments/sound-design/validate.py "$work/apex_gt.wav"
cp "$work/sound-audit.json" "$out/"
python3 "$src/publish_race.py" "$work" "$out"
if [[ ${1:-render} == render ]]; then
  # publish_race verified both streams and saved the selected stills.
  for ((frame=0; frame<300; frame++)); do
    printf -v image '%04d.ppm' "$frame"
    unlink "$work/master/film/$image"
    if ((frame>=204)); then unlink "$work/locked/film/$image"; fi
  done
fi
