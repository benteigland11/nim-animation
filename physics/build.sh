#!/usr/bin/env bash
# Compile only the committed tree. Candidate builds get a separate name.
set -euo pipefail
repo=${1:?Pass a checkout of benteigland11/nim-physics}
dest=${2:?Pass a build directory}
here=$(cd "$(dirname "$0")" && pwd)
pin=$(cat "$here/revision")
ref=${3:-$pin}
sha=$(git -C "$repo" rev-parse --verify "$ref^{commit}")
mkdir -p "$dest"
dest=$(realpath "$dest")
tree=$(mktemp -d "$dest/source.XXXXXXXX")
trap 'rm -rf -- "$tree"' EXIT
git -C "$repo" archive "$sha" src cg | tar -x -C "$tree"
out=$dest/bake
fighters=$dest/ragdoll
cars=$dest/drive
if [[ "$sha" != "$pin" ]]; then out=$dest/candidate-$sha; fighters=$dest/candidate-ragdoll-$sha; cars=$dest/candidate-drive-$sha; fi
compile() {
  "${NIM_PHYSICS_COMPILER:-nim}" c --threads:on --hints:off -d:release --parallelBuild:10 \
    --passC:-ffp-contract=off -d:sourceRevision="$sha" --path:"$tree/src" --path:"$tree" \
    --nimcache:"$dest/cache-$3$sha" -o:"$2" "$here/$1.nim"
  echo "$sha -> $2"
}
# bake replays props and hinges. ragdoll drives jointed fighters with muscles.
# drive puts a car on real tyres.
case "${4:-all}" in
  bake) compile bake "$out" "" ;;
  ragdoll) compile ragdoll "$fighters" ragdoll- ;;
  drive) compile drive "$cars" drive- ;;
  all) compile bake "$out" ""; compile ragdoll "$fighters" ragdoll-; compile drive "$cars" drive- ;;
  *) echo "Expected bake, ragdoll, drive or all" >&2; exit 2 ;;
esac
