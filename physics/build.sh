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
if [[ "$sha" != "$pin" ]]; then out=$dest/candidate-$sha; fi
"${NIM_PHYSICS_COMPILER:-nim}" c --threads:on --hints:off -d:release --parallelBuild:10 \
  --passC:-ffp-contract=off -d:sourceRevision="$sha" --path:"$tree/src" --path:"$tree" \
  --nimcache:"$dest/cache-$sha" -o:"$out" "$here/bake.nim"
echo "$sha -> $out"
