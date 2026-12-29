#!/usr/bin/env bash
set -euo pipefail
dest=${1:?usage: quit.sh OUTPUT_DIR [SOURCE_OR_MODE [FIRST PAST]]}
# A prepared edit with no mode uses the same frozen player as --ray-query.
if [[ $# == 1 ]]; then set -- "$dest" --ray-query; fi
mode=${2:?supply the voice_you_quit_gemini directory, --resume, --cut, --final, --native, --gpu, --gpu-preview, --resident, --pipeline, --hero, --detail, --adaptive, --uncertainty, --ray-query, --wavefront, --compact-rays or --gpu-deform}
mkdir -p "$dest"
out=$(realpath "$dest")
work=$out/.work
if [[ -f $work/inputs.sha256 ]]; then
  echo 'Use --final, --native, --gpu, --gpu-preview, --resident, --pipeline, --hero, --detail, --adaptive, --uncertainty, --ray-query, --wavefront, --compact-rays or --gpu-deform from the parent café output directory' >&2
  exit 2
fi
if [[ $mode == --gpu ]]; then
  if [[ -x $out/gpu/.work/play ]]; then
    echo "Resuming the frozen hybrid GPU preview. Use --ray-query for fused delivery." >&2
  else
    mode=--ray-query
  fi
fi
if [[ $mode != --* ]]; then source_dir=$(realpath "$mode"); fi
cd "$(dirname "$0")/../.."
export OPENBLAS_NUM_THREADS=1
scene=examples/cafe
camera=${SCULPT_CAMERA:-original}
# Use the Hero sensor and encoder, with a separate frozen lens plan.
delivery=${mode#--}
if [[ $mode == --gpu-preview ]]; then mode=--gpu; fi
if [[ $mode == --detail || $mode == --adaptive || $mode == --uncertainty || $mode == --ray-query || $mode == --wavefront || $mode == --compact-rays || $mode == --gpu-deform ]]; then
  camera=${SCULPT_CAMERA:-film}
  [[ $camera =~ ^(booth|film|story)$ ]] || { echo "Use $mode with booth, film or story." >&2; exit 2; }
  mode=--hero
fi
cafe=${SCULPT_CAFE:-daylight}
case $cafe in
  daylight) ;;
  service)
    if [[ ! $camera =~ ^(booth|film|story)$ || ! $mode =~ ^--(native|gpu|resident|pipeline|hero)$ ]]; then
      echo 'SCULPT_CAFE=service needs SCULPT_CAMERA=booth, film or story and a development delivery mode' >&2
      exit 2
    fi ;;
  *) echo 'SCULPT_CAFE must be daylight or service' >&2; exit 2 ;;
esac
camera_flags=()
case $camera in
  original) ;;
  booth) camera_flags=(-d:quitCameraPlan) ;;
  film|story)
    if [[ ! $mode =~ ^--(native|gpu|resident|pipeline|hero)$ ]]; then
      echo "SCULPT_CAMERA=$camera requires a development delivery using a prepared dialogue folder." >&2
      exit 2
    fi
    camera_flags=(-d:quitCameraPlan)
    if [[ $camera == story ]]; then camera_flags+=(-d:quitStory); else camera_flags+=(-d:quitFilm); fi ;;
  *) echo 'SCULPT_CAMERA must be original, booth, film or story' >&2; exit 2 ;;
esac
check_camera() {
  local frozen=original
  if [[ -f $work/camera ]]; then frozen=$(<"$work/camera"); fi
  [[ $frozen == "$camera" ]] || { echo "Camera edit is frozen as $frozen. Use a fresh output for $camera." >&2; exit 2; }
}
# Each tier inherits the preceding sensor and sampling choices.
case $delivery in
  compact-rays) camera_flags+=(-d:sculptCompactRays) ;&
  wavefront|gpu-deform)
    if [[ $delivery != gpu-deform ]]; then camera_flags+=(-d:sculptWavefront)
    else camera_flags+=(-d:sculptGpuDeform); fi ;&
  ray-query) camera_flags+=(-d:sculptRayQuery) ;&
  uncertainty) camera_flags+=(-d:quitUncertainty) ;&
  adaptive) camera_flags+=(-d:quitAdaptive) ;&
  detail) camera_flags+=(-d:quitHoldFocus) ;;
esac
# Named GL comparisons retain their original backend and manifest identity.
case $delivery in
  gpu|gpu-preview|resident|pipeline|hero|detail|adaptive|uncertainty)
    camera_flags+=(-d:sculptGlOnly) ;;
esac
corin=${SCULPT_CORIN_MOOD:-profile}
tovin=${SCULPT_TOVIN_MOOD:-profile}
vale=${SCULPT_VALE_MOOD:-profile}
corin_state=${SCULPT_CORIN_STATE:-neutral}
tovin_state=${SCULPT_TOVIN_STATE:-neutral}
vale_state=${SCULPT_VALE_STATE:-neutral}
states="$corin_state $tovin_state $vale_state"
for mood in "$corin" "$tovin" "$vale"; do
  case "$mood" in
    profile|settled|antsy|stern) ;;
    *) echo "Unknown temperament '$mood'. Choose profile, settled, antsy or stern." >&2; exit 2 ;;
  esac
done
for state in "$corin_state" "$tovin_state" "$vale_state"; do
  case "$state" in
    neutral|nervous|angry|sad|relieved) ;;
    *) echo "Unknown scene state '$state'. Choose neutral, nervous, angry, sad or relieved." >&2; exit 2 ;;
  esac
done
temperaments="$corin $tovin $vale"
if [[ "${temperaments//profile/settled}" != "settled settled settled" || "$states" != "neutral neutral neutral" ]]; then
  if [[ ! $camera =~ ^(booth|film|story)$ || ! $mode =~ ^--(native|gpu|resident|pipeline|hero)$ ]]; then
    echo 'Acting presets require a development render with SCULPT_CAMERA=booth, film or story.' >&2
    exit 2
  fi
fi
export SCULPT_PIPELINE=0 SCULPT_HERO=0
if [[ $mode == --pipeline || $mode == --hero || $mode == --resident ]]; then
  if [[ $mode == --hero ]]; then export SCULPT_HERO=1; fi
  if [[ $mode == --pipeline || $mode == --hero ]]; then
    export SCULPT_PIPELINE=1
    export SCULPT_HIP=1
  fi
  mode=--gpu
  export SCULPT_RESIDENT=1
  oidn="$PWD/build/oidn-2.5.1.x86_64.linux/lib"
  if [[ -f $oidn/libOpenImageDenoise.so.2 ]]; then
    export LD_LIBRARY_PATH="$oidn${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
  export SHOT_JOBS=${SHOT_JOBS:-1}
elif [[ $mode == --gpu ]]; then
  export SCULPT_RESIDENT=0
fi
case $mode in
  --final|--native|--gpu)
    if [[ $# != 2 && $# != 4 ]]; then
      echo 'usage: quit.sh OUTPUT_DIR --final|--native|--gpu|--gpu-preview|--resident|--pipeline|--hero|--detail|--adaptive|--uncertainty|--ray-query|--wavefront|--compact-rays|--gpu-deform [FIRST PAST]' >&2
      exit 2
    fi
    preview=$work
    channel=production
    build=-d:sculptProduction
    if [[ $mode == --native || $mode == --gpu ]]; then
      channel=development
      build=-d:sculptDevelopment
    fi
    flags=("$build" "${camera_flags[@]}")
    if [[ $cafe == service ]]; then flags+=(-d:quitService); fi
    if [[ $camera =~ ^(booth|film|story)$ && $channel == development ]]; then
      flags+=("-d:corinMood=$corin" "-d:tovinMood=$tovin" "-d:valeMood=$vale")
      flags+=("-d:corinState=$corin_state" "-d:tovinState=$tovin_state" "-d:valeState=$vale_state")
    fi
    if [[ $mode == --gpu ]]; then flags+=(-d:animWithGl); fi
    out=$out/$delivery
    work=$out/.work
    mkdir -p "$out"
    exec 9>"$out/.lock"
    flock -n 9 || { echo "Final render is already running" >&2; exit 1; }
    if [[ ! -e $work ]]; then
      # Snapshot the dialogue and player once. A later preview build cannot
      # change a partially rendered final. Publish only a complete snapshot.
      stage=$(mktemp -d "$out/.build.XXXXXXXX")
      cp -r "$preview"/{voices,timing.json,mix.wav} "$stage/"
      nim c --hints:off -d:release "${flags[@]}" --threads:on --parallelBuild:14 --passC:-march=native \
        --nimcache:"$stage/cache" -o:"$stage/play" "$scene/you_quit.nim"
      "$stage/play" "$stage" cuts >"$stage/cuts.json"
      printf '%s\n' "$channel" > "$stage/channel"
      printf '%s\n' "$camera" > "$stage/camera"
      printf '%s\n' "$temperaments" > "$stage/temperaments"
      printf '%s\n' "$states" > "$stage/states"
      printf '%s\n' "$cafe" > "$stage/cafe"
      (cd "$stage" && sha256sum play timing.json mix.wav cuts.json channel camera temperaments states cafe voices/*.wav > inputs.sha256)
      mv -T "$stage" "$work"
    fi
    (cd "$work" && sha256sum --quiet -c inputs.sha256)
    check_camera
    frozen_cafe=daylight
    if [[ -f $work/cafe ]]; then frozen_cafe=$(<"$work/cafe"); fi
    [[ "$frozen_cafe" == "$cafe" ]] || { echo "Café set is frozen as $frozen_cafe. Use a fresh output." >&2; exit 2; }
    if [[ $camera =~ ^(booth|film|story)$ && $channel == development ]]; then
      frozen="settled settled settled"
      if [[ -f $work/temperaments ]]; then frozen=$(<"$work/temperaments"); fi
      frozen_states="neutral neutral neutral"
      if [[ -f $work/states ]]; then
        frozen_states=$(<"$work/states")
      else
        # Snapshots predating cast profiles used settled as the default.
        temperaments=${temperaments//profile/settled}
      fi
      if [[ "$temperaments" != "$frozen" ]]; then
        echo "Frozen temperaments (Corin Tovin Vale) are $frozen. Repeat those settings or use a fresh folder." >&2
        exit 2
      fi
      if [[ "$states" != "$frozen_states" ]]; then
        echo "Frozen states (Corin Tovin Vale) are $frozen_states. Repeat those settings or use a fresh folder." >&2
        exit 2
      fi
    fi
    if [[ -f $work/channel ]]; then
      [[ $(<"$work/channel") == "$channel" ]] || { echo 'Wrong render channel for this snapshot' >&2; exit 2; }
      echo "Sculpt $channel build  $out"
    else
      echo "Resuming a legacy snapshot without channel metadata  $out" >&2
    fi
    if [[ $mode == --native ]]; then
      python3 -B "$scene/quit_shots.py" "$work" "${WORKERS:-22}" "${@:3}"
    elif [[ $mode == --gpu ]]; then
      python3 -B "$scene/quit_shots.py" --gpu "$work" "${WORKERS:-22}" "${@:3}"
    else
      "$work/play" "$work" final "${WORKERS:-22}" "${@:3}"
    fi
    # A proof range may leave holes. Never encode it as a complete film.
    if [[ $# == 4 ]]; then exit 0; fi
    ;;
  --resume|--cut) test -x "$work/play" && test -s "$work/timing.json" || exit 1; check_camera ;;
  --*) echo "Unknown option $mode" >&2; exit 2 ;;
  *)
    python3 -B "$scene/quit_score.py" "$source_dir" "$work"
    nim c --hints:off -d:release "${camera_flags[@]}" --threads:on --parallelBuild:14 --passC:-march=native \
      --nimcache:"$work/cache" -o:"$work/play" "$scene/you_quit.nim"
    printf '%s\n' "$camera" > "$work/camera"
    "$work/play" "$work" pitch >"$work/pitch"
    ;;
esac
if [[ $mode != --cut && $mode != --final && $mode != --native && $mode != --gpu ]]; then
  python3 -B "$scene/quit_frames.py" "$work"
fi
python3 -B "$scene/quit_finish.py" "$out" --captions
quality=(-crf 14)
if [[ $SCULPT_HERO == 1 ]]; then quality=(-crf 10 -tune grain); fi
ffmpeg -y -v error -nostdin -framerate 24 -i "$work/film/%04d.ppm" -i "$work/mix.wav" \
  -map 0:v:0 -map 1:a:0 -vf 'scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1' \
  -c:v libx264 "${quality[@]}" -profile:v high -pix_fmt yuv420p -preset slow -g 48 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -movflags +faststart \
  -c:a aac -b:a 256k -metadata title='You Quit' "$out/You-Quit.mp4"
python3 -B "$scene/quit_finish.py" "$out"
