#!/usr/bin/env bash
# Rebuild the principal cast reel, or cut existing frame sequences.
set -euo pipefail
dest=${1:?usage: bash examples/outskirts/ensemble.sh DIRECTORY [--cut]}
shots=(professor archivist)
if [[ ${LIBRARY_ONLY:-0} != 1 ]]; then shots+=(director); fi
case ${2:-} in
  '') mkdir -p "$(dirname "$dest")"
      mkdir "$dest"
      dest=$(cd "$dest" && pwd)
      cd "$(dirname "$0")/../.."
      nim c --path:src -d:release --nimcache:"$dest/cache" -o:"$dest/ensemble" examples/outskirts/ensemble.nim
      for name in "${shots[@]}"; do
        "$dest/ensemble" "$dest" "${WIDTH:-704}" "${SPP:-16}" "${WORKERS:-18}" "$name"
      done ;;
  --cut) ;;
  *) echo "Expected --cut or no second argument" >&2; exit 1 ;;
esac
cd "$dest"
encode=(-c:v libx264 -preset slow -crf 11 -pix_fmt yuv420p -movflags +faststart)
for name in "${shots[@]}"; do
  frames=54
  if [[ "$name" == archivist ]]; then frames=72; fi
  for ((i=0; i<frames; ++i)); do
    printf -v image '%s/%04d.ppm' "$name" "$i"
    [[ -s "$image" ]] || { echo "Missing $image" >&2; exit 1; }
  done
  ffmpeg -v error -y -framerate 24 -i "$name/%04d.ppm" -frames:v "$frames" "${encode[@]}" "Ensemble-$name.mp4"
done
if [[ ${LIBRARY_ONLY:-0} == 1 ]]; then
  ffmpeg -v error -y -framerate 24 -i professor/%04d.ppm -framerate 24 -i archivist/%04d.ppm \
    -filter_complex '[0:v]trim=end_frame=54[a];[1:v]trim=end_frame=72[b];[a][b]concat=n=2:v=1:a=0' \
    "${encode[@]}" Vale-Corin.mp4
  exit 0
fi
ffmpeg -v error -y -framerate 24 -i professor/%04d.ppm -framerate 24 -i archivist/%04d.ppm \
  -framerate 24 -i director/%04d.ppm -filter_complex \
  '[0:v]trim=end_frame=54[a];[1:v]trim=end_frame=72[b];[2:v]trim=end_frame=54[c];[a][b][c]concat=n=3:v=1:a=0' \
  "${encode[@]}" Ensemble.mp4
