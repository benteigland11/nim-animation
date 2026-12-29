#!/usr/bin/env bash
# Fixed-head detail reel. Compare a real disabled render to the active rig.
set -euo pipefail
dest=${1:?usage: bash examples/outskirts/holds.sh DIRECTORY [--cut]}
names=(vale corin solt tovin)
case ${2:-} in
  '') mkdir -p "$(dirname "$dest")"
      mkdir "$dest"
      dest=$(cd "$dest" && pwd)
      cd "$(dirname "$0")/../.."
      nim c --path:src -d:release --nimcache:"$dest/cache" -o:"$dest/holds" examples/outskirts/holds.nim
      settings=("${WIDTH:-352}" "${SPP:-17}" "${WORKERS:-20}")
      FREEZE=1 "$dest/holds" "$dest/frozen" "${settings[@]}" 0 24
      FREEZE=0 "$dest/holds" "$dest/take" "${settings[@]}" ;;
  --cut) ;;
  *) echo "Expected --cut or no second argument" >&2; exit 1 ;;
esac
cd "$dest"
encode=(-c:v libx264 -preset slow -crf 10 -pix_fmt yuv420p -movflags +faststart)
grid=()
for name in "${names[@]}"; do
  cmp "frozen/$name/0000.ppm" "frozen/$name/0024.ppm"
  for ((i=0; i<72; i++)); do
    printf -v image 'take/%s/%04d.ppm' "$name" "$i"
    [[ -s "$image" ]] || { echo "Missing $image" >&2; exit 1; }
  done
  grid+=(-framerate 24 -i "take/$name/%04d.ppm")
  ffmpeg -v error -y -loop 1 -framerate 24 -i "frozen/$name/0000.ppm" \
    -framerate 24 -i "take/$name/%04d.ppm" -filter_complex \
    '[0:v][1:v]hstack=shortest=1,scale=iw*2:ih*2:flags=lanczos' \
    -frames:v 72 "${encode[@]}" "$name.mp4"
done
ffmpeg -v error -y "${grid[@]}" -filter_complex \
  '[0:v][1:v]hstack[a];[2:v][3:v]hstack[b];[a][b]vstack' \
  -frames:v 72 "${encode[@]}" Quiet-eyes.mp4
printf "file '%s.mp4'\n" "${names[@]}" > clips.txt
ffmpeg -v error -y -f concat -safe 1 -i clips.txt -c copy -movflags +faststart Quiet-eyes-comparison.mp4
