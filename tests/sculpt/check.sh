#!/usr/bin/env bash
# Run the dynamics solver alone without an Embree runtime, or the whole studio.
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
resolve_tmpdir() {
  if [[ -n ${TMPDIR:-} && -d ${TMPDIR:-} && -w ${TMPDIR:-} ]]; then
    printf '%s\n' "$TMPDIR"
    return
  fi
  local avail_kb use_pct
  avail_kb=$(df -Pk /tmp 2>/dev/null | awk 'NR==2 {print $4}')
  use_pct=$(df -Pk /tmp 2>/dev/null | awk 'NR==2 {gsub(/%/,"",$5); print $5}')
  if [[ -n $avail_kb && -n $use_pct ]] && (( avail_kb >= 1048576 && use_pct < 70 )); then
    printf '/tmp\n'
  else
    mkdir -p "$PWD/build/ci_tmp"
    printf '%s\n' "$PWD/build/ci_tmp"
  fi
}

export TMPDIR="$(resolve_tmpdir)"

run_catalog() {
  ./sculpt check --nim
  python3 -B -m unittest discover -s tests -p test_sculpt_finder.py
  python3 -B -m unittest discover -s tests/sculpt -p test_harness_links.py -v
  python3 -B -m unittest discover -s cg/universal_bm25_rank_python/tests
}

format_ms() {
  local ms=$1
  printf '%d.%03ds' $((ms / 1000)) $((ms % 1000))
}

case ${1:-all} in
  all) suites=(brawl ragdoll mocap roadwreck sparks drivebank suspension passwake resonance platesound candle candlesound voicetake dynamics face_sphere folds run backplate cinematic optical_print finalrender production stability direction transport bridge replay story screenplay filmmaking feature camerawork surface wake power anatomy portrait eyewear vault optics outskirts lighting portlight stride walk_suit human_compiler skeletal_dynamics recovery inertia regain dynamic_walk stride_posture arm_motion upper_arm girdle unified_human body_first last_light route_pickup stage_office stage_mug stage_pass round_past step_response body_acting stage_loads stage_cast handling_move set_marks planted round_dance gait leg_tissue records acting expressions ocular eye_light epidermis lids follicles salon hair_rest audition casting casting_call facialfit facialtissue cheeks coupling feedback complexion skinfinish dermis creases subtext delivery diction speech_sync recorded_scene dual_surface render_device dental-identity speechmotion prosody actorplan sightlines ensemble followthrough reflex screen_cues embodiment laughter tailoring costume fit_profiles outfits separates seasons fitted_cast shaping daywear bodices fold_response shirt_layers sleeve_layers field_collar collars necks neckwear shoulders reach_span shoulder_support torso_drape coat_contact sleeve_response finger_torque portraitcast contacts foley backlight textile alpine flight pelt ground_marks motorist citycar wicker bouquet grasp snatch rolling sliding_loads rigid_replay powered_hinge landinggear folding gearwork industrial impact_reaction) ;;
  --catalog)
    run_catalog
    exit 0 ;;
  --ci)
    ci_start=$(date +%s%3N)
    echo "=== Tier-1 CI: catalog ==="
    t0=$(date +%s%3N)
    run_catalog
    t1=$(date +%s%3N)
    echo "PASS catalog ($(format_ms $((t1 - t0))))"
    echo "=== Tier-1 CI: cli_ux ==="
    t0=$(date +%s%3N)
    python3 -B -m unittest discover -s tests/sculpt -p test_sculpt_cli_ux.py
    t1=$(date +%s%3N)
    echo "PASS cli_ux ($(format_ms $((t1 - t0))))"
    suites=(spectral optics_p3 living_p4 calibrate_p5 optical_print armorclearance assemblyaudit rescuedeck foley room_dsl spatial_grammar environment actionscore scene_stage prop_affordance fracture_vfx stage_affordance world_scene_bridge grounded_rig morph_plan ironclad compose class_a_surface auto_body ford_gt ux_core_ergonomics palette_ergonomics compose_unified surface_network mech_kit preflight realism facelight lamp_glow many_lights saltflat dunes canyon raceway duststorm chasecam shutterblur rows spread clay clayclothes stars crest_edge storm_sun standout shadow_world shapes plating chaindrive lamp_drift idle_life default_people openair natural buildings livedin story_plan momentum_choreo studio_pipeline aov_comp gpu_fallback_tier gpu_volumetrics_compile scene_cli_and_cues dual_surface_relief cavity_ao_wear hdr_optics_camera_rig aov_lpe_vectorblur world_physics_cohesion) ;;
  --gpu|--gl-only|--ray-query|--wavefront|--compact-rays|--gpu-deform)
    flags=()
    if [[ $1 == --gl-only ]]; then flags+=(-d:sculptGlOnly)
    elif [[ $1 != --gpu ]]; then flags+=(-d:sculptRayQuery); fi
    if [[ $1 == --compact-rays ]]; then flags+=(-d:sculptCompactRays); fi
    if [[ $1 == --wavefront || $1 == --compact-rays ]]; then flags+=(-d:sculptWavefront); fi
    if [[ $1 == --gpu-deform ]]; then flags+=(-d:sculptGpuDeform); fi
    build=$(mktemp -d "${TMPDIR:-/tmp}/sculpt-device.XXXXXXXX")
    for suite in dual_surface render_device many_lights eye_light epidermis candle; do
      nim c --hints:off --threads:on -d:release -d:sculptDevelopment -d:animWithGl "${flags[@]}" --path:src \
        --nimcache:"$build/cache-$suite" -o:"$build/$suite" "tests/sculpt/$suite.nim"
      "$build/$suite" "${2:?provide a discrete GPU model}" "${@:3}"
    done
    exit 0 ;;
  --physics) suites=(dynamics face_sphere folds sliding_loads rigid_replay powered_hinge landinggear folding gearwork industrial) ;;
  --foley)
    suites=(foley)
    python3 -B -m unittest discover -s tests -p test_motion_audio.py
    python3 -B -m unittest discover -s cg/universal_motion_foley_python/tests ;;
  --contacts) suites=(contacts) ;;
  *) echo 'usage: bash tests/sculpt/check.sh [--ci|--physics|--contacts|--catalog|--foley|--gpu MODEL [--hip]|--gl-only MODEL [--hip]|--ray-query MODEL [--hip]|--wavefront MODEL [--hip]|--compact-rays MODEL [--hip]|--gpu-deform MODEL [--hip]]' >&2; exit 2 ;;
esac
build=$(mktemp -d "${TMPDIR:-/tmp}/sculpt-check.XXXXXXXX")
echo "Build directory $build"
if [[ ${1:-all} == --ci ]]; then
  trap 'rm -rf "$build"' EXIT
  echo "Running cg/modeling_spatial_grammar_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_spatial_grammar_nim/src \
    --nimcache:"$build/cache-cg-spatial-grammar" -o:"$build/cg-spatial-grammar" \
    cg/modeling_spatial_grammar_nim/tests/test_spatial_grammar.nim
  rm -rf "$build/cg-spatial-grammar" "$build/cache-cg-spatial-grammar"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_spatial_grammar_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/modeling_container_slosh_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_container_slosh_nim/src \
    --nimcache:"$build/cache-cg-container-slosh" -o:"$build/cg-container-slosh" \
    cg/modeling_container_slosh_nim/tests/test_container_slosh.nim
  rm -rf "$build/cg-container-slosh" "$build/cache-cg-container-slosh"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_container_slosh_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/modeling_fracture_shards_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_fracture_shards_nim/src \
    --nimcache:"$build/cache-cg-fracture-shards" -o:"$build/cg-fracture-shards" \
    cg/modeling_fracture_shards_nim/tests/test_fracture_shards.nim
  rm -rf "$build/cg-fracture-shards" "$build/cache-cg-fracture-shards"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_fracture_shards_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/universal_engine_acoustics_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/universal_engine_acoustics_nim/src \
    --nimcache:"$build/cache-cg-engine-acoustics" -o:"$build/cg-engine-acoustics" \
    cg/universal_engine_acoustics_nim/tests/test_engine_acoustics.nim
  rm -rf "$build/cg-engine-acoustics" "$build/cache-cg-engine-acoustics"
  t1=$(date +%s%3N)
  echo "PASS cg/universal_engine_acoustics_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/universal_foley_sampler_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/universal_foley_sampler_nim/src \
    --nimcache:"$build/cache-cg-foley-sampler" -o:"$build/cg-foley-sampler" \
    cg/universal_foley_sampler_nim/tests/test_foley_sampler.nim
  rm -rf "$build/cg-foley-sampler" "$build/cache-cg-foley-sampler"
  t1=$(date +%s%3N)
  echo "PASS cg/universal_foley_sampler_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/modeling_automotive_body_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_automotive_body_nim/src \
    --nimcache:"$build/cache-cg-automotive-body" -o:"$build/cg-automotive-body" \
    cg/modeling_automotive_body_nim/tests/test_automotive_body.nim
  rm -rf "$build/cg-automotive-body" "$build/cache-cg-automotive-body"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_automotive_body_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/modeling_surface_network_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_surface_network_nim/src \
    --nimcache:"$build/cache-cg-surface-network" -o:"$build/cg-surface-network" \
    cg/modeling_surface_network_nim/tests/test_surface_network.nim
  rm -rf "$build/cg-surface-network" "$build/cache-cg-surface-network"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_surface_network_nim ($(format_ms $((t1 - t0))))"
  echo "Running cg/modeling_momentum_choreo_nim"
  t0=$(date +%s%3N)
  nim c -r --hints:off -d:release --path:cg/modeling_momentum_choreo_nim/src \
    --nimcache:"$build/cache-cg-momentum-choreo" -o:"$build/cg-momentum-choreo" \
    cg/modeling_momentum_choreo_nim/tests/test_momentum_choreo.nim
  rm -rf "$build/cg-momentum-choreo" "$build/cache-cg-momentum-choreo"
  t1=$(date +%s%3N)
  echo "PASS cg/modeling_momentum_choreo_nim ($(format_ms $((t1 - t0))))"
fi
if [[ ${1:-all} == --foley ]]; then
  nim c -r --hints:off -d:release --path:cg/modeling_stopped_pendulum_nim/src \
    --nimcache:"$build/cache-pendulum" -o:"$build/pendulum" \
    cg/modeling_stopped_pendulum_nim/tests/test_stopped_pendulum.nim
fi
for test in "${suites[@]}"; do
  if [[ $test == production || $test == dental-identity ]]; then
    ./sculpt test "$test"
    continue
  fi
  echo "Running $test"
  if [[ ${1:-all} == --ci ]]; then
    t0=$(date +%s%3N)
    nim c -r --hints:off -d:release --path:src --path:. --nimcache:"$build/cache" -o:"$build/$test" "tests/sculpt/$test.nim"
    rm -f "$build/$test"
    t1=$(date +%s%3N)
    echo "PASS $test ($(format_ms $((t1 - t0))))"
  else
    nim c -r --hints:off -d:release --path:src --nimcache:"$build/cache-$test" -o:"$build/$test" "tests/sculpt/$test.nim"
  fi
done
if [[ ${1:-all} == --ci ]]; then
  ci_end=$(date +%s%3N)
  echo "=== Tier-1 CI PASSED ($(format_ms $((ci_end - ci_start)))) ==="
fi
