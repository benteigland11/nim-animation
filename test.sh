#!/usr/bin/env bash
set -euo pipefail

# Root test runner for the Nim animation compiler (Ticket I).
# Supports --core (default, ZERO GL headers/libs) and --full (includes JSON Schema & SW+HW GL).
# Runs both debug and -d:release builds unless --debug-only or --release-only is passed.
# All binaries and nimcaches are placed under /tmp/nim_anim_build (never inside the repo).

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

PROFILE="core"
MODES=(debug release)
WITH_PROBES=0
WITH_G5=0
BUILD_ROOT="${ANIM_BUILD_ROOT:-/tmp/nim_anim_build}"

# Integrated ticket suites (updated incrementally by Ticket I as each gate lands)
INTEGRATED_CORE_SUITES=(clock output math inspection kernel reader author planner sampler reference indicator emitter layout)
INTEGRATED_FULL_SUITES=(device indicator)

# Integrated G5 suites (all 7 verified modules)
INTEGRATED_G5_CORE_SUITES=(media cache eval dsl mesh fields gpu_preview)
INTEGRATED_G5_FULL_SUITES=(fields gpu_preview)

usage() {
  cat >&2 <<'EOF'
usage: ./test.sh [--core|--full] [--debug-only|--release-only] [--with-probes] [--g5]
EOF
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --core) PROFILE="core"; shift ;;
    --full) PROFILE="full"; shift ;;
    --debug-only) MODES=(debug); shift ;;
    --release-only) MODES=(release); shift ;;
    --with-probes) WITH_PROBES=1; shift ;;
    --g5) WITH_G5=1; shift ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

mkdir -p "$BUILD_ROOT/bin" "$BUILD_ROOT/nimcache"

# Ensure python3 resolves to an interpreter with jsonschema when /usr/bin/python3 has it
if [[ -z "${PYTHON:-}" ]] && ! python3 -c 'import jsonschema' 2>/dev/null; then
  if [[ -x /usr/bin/python3 ]] && /usr/bin/python3 -c 'import jsonschema' 2>/dev/null; then
    mkdir -p "$BUILD_ROOT/pybin"
    ln -sf /usr/bin/python3 "$BUILD_ROOT/pybin/python3"
    export PATH="$BUILD_ROOT/pybin:$PATH"
    export PYTHON=/usr/bin/python3
  fi
fi

echo "=== Nim Animation Compiler Test Suite (profile=$PROFILE, modes=${MODES[*]}) ==="
nim --version | head -1

echo "--- Checking frozen contracts ---"
nim check --hints:off --mm:orc --path:. contracts/v1.nim
nim check --hints:off --mm:orc --path:. contracts/ports.nim

compile_nim_bin() {
  local label="$1"
  local src="$2"
  local mode="$3"
  local bin="$4"
  local extra_flags=()
  if [[ "$mode" == "release" ]]; then
    extra_flags+=(-d:release)
  fi
  if [[ "$PROFILE" == "full" ]]; then
    extra_flags+=(-d:animWithGl)
  fi
  local cache="$BUILD_ROOT/nimcache/${label}_${PROFILE}_${mode}"
  mkdir -p "$cache"
  rm -f -- "$bin"
  nim c --hints:off --mm:orc --path:. "${extra_flags[@]}" \
    --nimcache:"$cache" -o:"$bin" "$src"
}

run_nim_test() {
  local label="$1"
  local src="$2"
  local mode="$3"
  local bin="$BUILD_ROOT/bin/${label}_${PROFILE}_${mode}"
  echo "--- [$mode/$PROFILE] $label ($src) ---"
  compile_nim_bin "$label" "$src" "$mode" "$bin"
  "$bin"
}

run_gl_dual_test() {
  local label="$1"
  local src="$2"
  local mode="$3"
  local bin="$BUILD_ROOT/bin/${label}_${PROFILE}_${mode}"
  echo "--- [$mode/$PROFILE] $label (SW + HW GL) ($src) ---"
  compile_nim_bin "$label" "$src" "$mode" "$bin"
  echo "  -> SW GL (LIBGL_ALWAYS_SOFTWARE=1)"
  EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=1 "$bin"
  echo "  -> HW GL (LIBGL_ALWAYS_SOFTWARE=0)"
  EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=0 "$bin"
}

verify_cli_smoke() {
  local mode="$1"
  local bin
  bin="$("$ROOT_DIR/build.sh" "--$PROFILE" "--$mode")"
  echo "--- [$mode/$PROFILE] CLI smoke ($bin) ---"

  if [[ "$PROFILE" == "core" ]]; then
    if ldd "$bin" | grep -qiE 'lib(EGL|GL)'; then
      echo "FAIL: --core binary unexpectedly linked GL/EGL:" >&2
      ldd "$bin" >&2
      exit 1
    fi
  fi

  local smoke_dir
  smoke_dir="$(mktemp -d "$BUILD_ROOT/cli_smoke_XXXXXX")"
  trap 'rm -rf -- "$smoke_dir"' RETURN

  # doctor --json
  local doc_out
  doc_out="$("$bin" doctor --json --out "$smoke_dir/doctor out" 2>"$smoke_dir/doctor.err")"
  [[ "$doc_out" == *'"command":"doctor"'* && "$doc_out" == *'"status":"ok"'* ]] || {
    echo "FAIL: unexpected doctor output: $doc_out" >&2; exit 1
  }

  # check, plan, sample on canonical transfer.json
  local chk_out
  chk_out="$("$bin" check contracts/transfer.json --profile transfer --out "$smoke_dir/check out" 2>"$smoke_dir/check.err")"
  [[ "$chk_out" == *'"status":"ok"'* ]] || { echo "FAIL: check failed: $chk_out" >&2; exit 1; }

  local plan_out
  plan_out="$("$bin" plan contracts/transfer.json --profile transfer --out "$smoke_dir/plan out" 2>"$smoke_dir/plan.err")"
  [[ "$plan_out" == *'"status":"ok"'* && -f "$smoke_dir/plan out/plan.json" ]] || { echo "FAIL: plan failed: $plan_out" >&2; exit 1; }

  local samp_out
  samp_out="$("$bin" sample contracts/transfer.json --frame 114 --out "$smoke_dir/f114 out" 2>"$smoke_dir/f114.err")"
  [[ "$samp_out" == *'"status":"ok"'* && -f "$smoke_dir/f114 out/frames/000114.json" ]] || { echo "FAIL: sample failed: $samp_out" >&2; exit 1; }

  # Edit B check must fail with exit 3 and TIME003
  sed 's/\["contact","start",36\]/["contact","start",42]/; s/\["lift","locked",2\]/["lift","start",44]/' \
    contracts/transfer.json > "$smoke_dir/edit_b.json"
  set +e
  local eb_out
  eb_out="$("$bin" check "$smoke_dir/edit_b.json" --profile transfer --out "$smoke_dir/edit b out" 2>"$smoke_dir/eb.err")"
  local eb_rc=$?
  set -e
  if [[ "$eb_rc" -ne 3 ]]; then
    echo "FAIL: expected exit 3 for Edit B, got $eb_rc ($eb_out)" >&2; exit 1
  fi

  # kernel sphere --dump --backend cpu
  local kern_out
  kern_out="$("$bin" kernel sphere --dump --backend cpu --out "$smoke_dir/kernel cpu" 2>"$smoke_dir/kernel.err")"
  [[ "$kern_out" == *'"status":"ok"'* && "$kern_out" == *'"backend":"cpu"'* ]] || {
    echo "FAIL: unexpected kernel cpu output: $kern_out" >&2; exit 1
  }
  [[ -f "$smoke_dir/kernel cpu/kernels/graph.txt" && -f "$smoke_dir/kernel cpu/kernels/shader.comp" ]] || {
    echo "FAIL: missing dumped kernel artifacts" >&2; exit 1
  }

  # render -> inspect -> compare live G2 CLI smoke
  local ren_out
  ren_out="$("$bin" render contracts/transfer.json --frames 114:116 --size 320x180 --backend cpu --profile transfer --out "$smoke_dir/render out" 2>"$smoke_dir/render.err")"
  [[ "$ren_out" == *'"status":"ok"'* && -f "$smoke_dir/render out/frames/000114.ppm" ]] || {
    echo "FAIL: render failed: $ren_out" >&2; exit 1
  }
  local insp_out
  insp_out="$("$bin" inspect "$smoke_dir/render out" --profile transfer --out "$smoke_dir/inspect out" 2>"$smoke_dir/inspect.err")"
  [[ "$insp_out" == *'"status":"ok"'* ]] || { echo "FAIL: inspect failed: $insp_out" >&2; exit 1; }
  local cmp_out
  cmp_out="$("$bin" compare "$smoke_dir/render out" "$smoke_dir/render out" --edit identical --out "$smoke_dir/compare out" 2>"$smoke_dir/compare.err")"
  [[ "$cmp_out" == *'"status":"ok"'* ]] || { echo "FAIL: compare failed: $cmp_out" >&2; exit 1; }

  # unsupported render backend must exit 4 (CAP001, never silent fallback)
  set +e
  "$bin" render contracts/transfer.json --frames 0:1 --backend gl --out "$smoke_dir/render gl out" >/dev/null 2>&1
  local ren_gl_rc=$?
  set -e
  if [[ "$ren_gl_rc" -ne 4 ]]; then
    echo "FAIL: expected exit 4 for unsupported render backend gl, got $ren_gl_rc" >&2; exit 1
  fi

  if [[ "$PROFILE" == "core" ]]; then
    set +e
    "$bin" kernel sphere --dump --backend gl --out "$smoke_dir/kernel gl" >/dev/null 2>&1
    local kgl_rc=$?
    set -e
    if [[ "$kgl_rc" -ne 4 ]]; then
      echo "FAIL: expected exit 4 for kernel gl in core build, got $kgl_rc" >&2; exit 1
    fi
  else
    # Full profile: run kernel sphere --backend gl on BOTH SW and HW GL + validate JSON schemas
    EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=1 \
      "$bin" kernel sphere --dump --backend gl --out "$smoke_dir/kernel gl sw" >/dev/null 2>"$smoke_dir/kgl_sw.err"
    EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=0 \
      "$bin" kernel sphere --dump --backend gl --prefer-hw --out "$smoke_dir/kernel gl hw" >/dev/null 2>"$smoke_dir/kgl_hw.err"

    local py_bin="${PYTHON:-python3}"
    if [[ -z "${PYTHON:-}" ]] && ! "$py_bin" -c 'import jsonschema' 2>/dev/null; then
      py_bin=/usr/bin/python3
    fi
    "$py_bin" - "$smoke_dir/edit b out/issues.jsonl" "$smoke_dir/render gl out/issues.jsonl" <<'PY'
import json, pathlib, sys, jsonschema
schema = json.loads(pathlib.Path("contracts/diagnostic.schema.json").read_text())
validator = jsonschema.Draft202012Validator(schema)
total = 0
for p in sys.argv[1:]:
    lines = pathlib.Path(p).read_text().splitlines()
    assert len(lines) >= 1, f"expected issues in {p}"
    for line in lines:
        validator.validate(json.loads(line))
        total += 1
print(f"JSON Schema OK: {total} CLI issue(s) validated against contracts/diagnostic.schema.json")
PY
  fi

  # bad invocation must exit 2
  set +e
  "$bin" badcmd >/dev/null 2>&1
  local bad_rc=$?
  set -e
  if [[ "$bad_rc" -ne 2 ]]; then
    echo "FAIL: expected exit 2 for bad command, got $bad_rc" >&2; exit 1
  fi

  if [[ "$WITH_G5" -eq 1 ]]; then
    # G5-OUT: PNG + compact sidecars + native pure-Nim contact sheet
    local g5_ren_out
    g5_ren_out="$("$bin" render contracts/transfer.json --frames 0:8 --size 320x180 --backend cpu --format png --compact --contact-sheet --out "$smoke_dir/g5 png out" 2>"$smoke_dir/g5_ren.err")"
    [[ "$g5_ren_out" == *'"status":"ok"'* \
       && -f "$smoke_dir/g5 png out/frames/000000.png" \
       && -f "$smoke_dir/g5 png out/frames/000000.ids.rle" \
       && -f "$smoke_dir/g5 png out/frames/000000.depth.z" \
       && -f "$smoke_dir/g5 png out/review/contact_sheet.png" ]] || {
      echo "FAIL: G5 render --format png --compact --contact-sheet failed: $g5_ren_out" >&2; exit 1
    }

    # G5-CACHE: anim cache
    local g5_cache_out
    g5_cache_out="$("$bin" cache --out "$smoke_dir/g5 cache out" 2>"$smoke_dir/g5_cache.err")"
    [[ "$g5_cache_out" == *'"status":"ok"'* && -f "$smoke_dir/g5 cache out/cache_report.json" ]] || {
      echo "FAIL: G5 anim cache failed: $g5_cache_out" >&2; exit 1
    }

    # G5-EVAL: anim eval
    local g5_eval_out
    g5_eval_out="$("$bin" eval --out "$smoke_dir/g5 eval out" 2>"$smoke_dir/g5_eval.err")"
    [[ "$g5_eval_out" == *'"status":"ok"'* \
       && "$g5_eval_out" == *'"allBriefsPassed":true'* \
       && -f "$smoke_dir/g5 eval out/eval_report.json" \
       && -f "$smoke_dir/g5 eval out/eval_report.md" ]] || {
      echo "FAIL: G5 anim eval failed: $g5_eval_out" >&2; exit 1
    }

    # G5-DSL: anim api-index
    local g5_api_out
    g5_api_out="$("$bin" api-index --out "$smoke_dir/g5 api out" 2>"$smoke_dir/g5_api.err")"
    [[ "$g5_api_out" == *'"status":"ok"'* \
       && -f "$smoke_dir/g5 api out/LLM_API_INDEX.md" \
       && -f "$smoke_dir/g5 api out/llm_api_index.json" ]] || {
      echo "FAIL: G5 anim api-index failed: $g5_api_out" >&2; exit 1
    }

    # G5-KERN: anim fields (CPU in both profiles; + GL in full)
    local g5_fld_out
    g5_fld_out="$("$bin" fields pulsing_disk_gpu --dump --benchmark --backend cpu --out "$smoke_dir/g5 fields cpu" 2>"$smoke_dir/g5_fld.err")"
    [[ "$g5_fld_out" == *'"status":"ok"'* \
       && -f "$smoke_dir/g5 fields cpu/fields/graph.txt" \
       && -f "$smoke_dir/g5 fields cpu/fields/shader.comp" \
       && -f "$smoke_dir/g5 fields cpu/fields/experiment.md" ]] || {
      echo "FAIL: G5 anim fields cpu failed: $g5_fld_out" >&2; exit 1
    }

    # G5-MESH: anim mesh
    local g5_mesh_out
    g5_mesh_out="$("$bin" mesh --size 160x90 --out "$smoke_dir/g5 mesh out" 2>"$smoke_dir/g5_mesh.err")"
    [[ "$g5_mesh_out" == *'"status":"ok"'* \
       && -f "$smoke_dir/g5 mesh out/mesh/scene.gltf" \
       && -f "$smoke_dir/g5 mesh out/mesh/pbr_showcase.png" ]] || {
      echo "FAIL: G5 anim mesh failed: $g5_mesh_out" >&2; exit 1
    }

    # G5-GPU: anim preview (CAP001/exit 4 in --core; SW+HW GL in --full)
    if [[ "$PROFILE" == "core" ]]; then
      set +e
      "$bin" preview contracts/transfer.json --frames 0:2 --out "$smoke_dir/g5 prev cap" >/dev/null 2>&1
      local g5_prev_rc=$?
      set -e
      if [[ "$g5_prev_rc" -ne 4 ]]; then
        echo "FAIL: expected exit 4 for anim preview in --core, got $g5_prev_rc" >&2; exit 1
      fi
    else
      local g5_prev_sw
      g5_prev_sw="$(EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=1 \
        "$bin" preview contracts/transfer.json --frames 0:4 --size 320x180 --backend software-gl --style reference --indicator --format png --compact --contact-sheet --out "$smoke_dir/g5 prev sw" 2>"$smoke_dir/g5_prev_sw.err")"
      [[ "$g5_prev_sw" == *'"status":"ok"'* \
         && -f "$smoke_dir/g5 prev sw/frames/000000.png" \
         && -f "$smoke_dir/g5 prev sw/review/contact_sheet.png" ]] || {
        echo "FAIL: G5 anim preview SW failed: $g5_prev_sw" >&2; exit 1
      }
      local g5_prev_hw
      g5_prev_hw="$(EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=0 \
        "$bin" preview contracts/transfer.json --frames 0:4 --size 320x180 --backend hardware-gl --style studio-pbr --indicator --format png --out "$smoke_dir/g5 prev hw" 2>"$smoke_dir/g5_prev_hw.err")"
      [[ "$g5_prev_hw" == *'"status":"ok"'* && -f "$smoke_dir/g5 prev hw/frames/000000.png" ]] || {
        echo "FAIL: G5 anim preview HW failed: $g5_prev_hw" >&2; exit 1
      }
      EGL_PLATFORM="${EGL_PLATFORM:-surfaceless}" LIBGL_ALWAYS_SOFTWARE=0 \
        "$bin" fields pulsing_disk_gpu --backend hardware-gl --dump --out "$smoke_dir/g5 fields hw" >/dev/null 2>"$smoke_dir/g5_fld_hw.err"
    fi
    echo "PASS G5 CLI smoke (all 7 G5 modules, $mode/$PROFILE)"
  fi

  echo "PASS CLI smoke ($mode/$PROFILE)"
}

for mode in "${MODES[@]}"; do
  run_nim_test "ports_check" "tests/integration/ports_check.nim" "$mode"
  run_nim_test "g1_test" "tests/integration/g1_test.nim" "$mode"
  run_nim_test "g2_test" "tests/integration/g2_test.nim" "$mode"
  run_nim_test "example_transfer_edit" "examples/transfer_edit.nim" "$mode"
  if [[ "$PROFILE" == "core" ]]; then
    run_nim_test "g4_test" "tests/integration/g4_test.nim" "$mode"
  fi
  verify_cli_smoke "$mode"

  for owner in "${INTEGRATED_CORE_SUITES[@]}"; do
    if [[ "$PROFILE" == "full" && "$owner" == "indicator" ]]; then
      continue
    fi
    run_nim_test "suite_${owner}" "tests/${owner}/run.nim" "$mode"
  done

  if [[ "$PROFILE" == "full" ]]; then
    for owner in "${INTEGRATED_FULL_SUITES[@]}"; do
      run_gl_dual_test "suite_${owner}" "tests/${owner}/run.nim" "$mode"
    done
    run_gl_dual_test "g3_test" "tests/integration/g3_test.nim" "$mode"
    run_gl_dual_test "g4_test" "tests/integration/g4_test.nim" "$mode"
  fi

  if [[ "$WITH_G5" -eq 1 ]]; then
    run_nim_test "example_dsl_showcase" "examples/dsl_showcase.nim" "$mode"
    if [[ "$PROFILE" == "core" ]]; then
      run_nim_test "g5_test" "tests/integration/g5_test.nim" "$mode"
    fi
    for owner in "${INTEGRATED_G5_CORE_SUITES[@]}"; do
      if [[ "$PROFILE" == "full" && ( "$owner" == "fields" || "$owner" == "gpu_preview" ) ]]; then
        continue
      fi
      run_nim_test "g5_${owner}" "tests/${owner}/run.nim" "$mode"
    done
    if [[ "$PROFILE" == "full" ]]; then
      for owner in "${INTEGRATED_G5_FULL_SUITES[@]}"; do
        run_gl_dual_test "g5_${owner}" "tests/${owner}/run.nim" "$mode"
      done
      run_gl_dual_test "g5_test" "tests/integration/g5_test.nim" "$mode"
    fi
  fi
done

if [[ "$WITH_PROBES" -eq 1 ]]; then
  echo "--- Running baseline probes (profile=$PROFILE) ---"
  if [[ "$PROFILE" == "core" ]]; then
    bash probes/run.sh --core
  else
    bash probes/run.sh
  fi
fi

echo "=== PASS (profile=$PROFILE, modes=${MODES[*]}) ==="
