#!/usr/bin/env bash
# Four-actor reaction and an independent fifth face, all from the same stage.
set -euo pipefail
dest=${1:?usage: bash examples/outskirts/binding.sh DIRECTORY [--cut]}
names=(vale corin solt tovin)
case ${2:-} in
  '') mkdir -p "$(dirname "$dest")"
      mkdir "$dest"
      dest=$(cd "$dest" && pwd)
      cd "$(dirname "$0")/../.."
      nim c --path:src -d:release --nimcache:"$dest/cache" -o:"$dest/binding" examples/outskirts/binding.nim
      for name in "${names[@]}" understudy;do
        STILL=1 "$dest/binding" "$dest/fixed" 400 23 "${WORKERS:-20}" "$name" 0
      done
      for name in "${names[@]}";do
        STILL=0 "$dest/binding" "$dest/final" 352 14 "${WORKERS:-20}" "$name"
      done
      STILL=0 "$dest/binding" "$dest/final" 400 23 "${WORKERS:-20}" understudy 0 15 29 47 ;;
  --cut) ;;
  *) echo "Expected --cut or no second argument" >&2; exit 1 ;;
esac
cd "$dest"
grid=()
for name in "${names[@]}";do
  for ((i=0;i<48;i++));do
    printf -v image 'final/%s/%04d.ppm' "$name" "$i"
    [[ -s "$image" ]] || { echo "Missing $image" >&2; exit 1; }
  done
  grid+=(-framerate 24 -i "final/$name/%04d.ppm")
done
ffmpeg -v error -y "${grid[@]}" -filter_complex \
  '[0:v][1:v]hstack[a];[2:v][3:v]hstack[b];[a][b]vstack' -frames:v 48 \
  -c:v libx264 -preset slow -crf 10 -pix_fmt yuv420p -movflags +faststart Cast-binding.mp4
ffmpeg -v error -y -i final/understudy/0000.ppm -i final/understudy/0015.ppm \
  -i final/understudy/0029.ppm -i final/understudy/0047.ppm -filter_complex \
  '[0:v][1:v]hstack[a];[2:v][3:v]hstack[b];[a][b]vstack' -frames:v 1 Understudy.png
