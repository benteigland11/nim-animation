#!/usr/bin/env bash
set -euo pipefail

# Root build script for the Nim animation compiler (Ticket I).
# All binaries and nimcaches stay strictly outside the source tree under /tmp/nim_anim_build.
# Default --core profile compiles with ZERO GL headers or libraries.
# The old OpenGL renderer was removed. --full still passes -d:animWithGl, but anim no longer links GL.
# Sculpt GPU builds still need -d:animWithGl.

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

PROFILE="core"
MODE="debug"
OUT_BIN=""
BUILD_ROOT="${ANIM_BUILD_ROOT:-/tmp/nim_anim_build}"

usage() {
  cat >&2 <<'EOF'
usage: ./build.sh [--core|--full] [--debug|--release] [--out <path>]
EOF
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --core) PROFILE="core"; shift ;;
    --full) PROFILE="full"; shift ;;
    --debug) MODE="debug"; shift ;;
    --release) MODE="release"; shift ;;
    --out)
      [[ $# -ge 2 ]] || usage
      OUT_BIN="$2"
      shift 2
      ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

NIM_FLAGS=(--mm:orc --path:. --hints:off)
if [[ "$MODE" == "release" ]]; then
  NIM_FLAGS+=(-d:release)
fi
if [[ "$PROFILE" == "full" ]]; then
  NIM_FLAGS+=(-d:animWithGl)
fi

NIMCACHE="$BUILD_ROOT/nimcache/anim_${PROFILE}_${MODE}"
if [[ -z "$OUT_BIN" ]]; then
  OUT_BIN="$BUILD_ROOT/bin/anim_${PROFILE}_${MODE}"
fi
mkdir -p "$(dirname "$OUT_BIN")" "$NIMCACHE"

nim c "${NIM_FLAGS[@]}" --nimcache:"$NIMCACHE" -o:"$OUT_BIN" src/anim.nim
echo "$OUT_BIN"
