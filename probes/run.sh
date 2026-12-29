#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  --core|"") ;;
  *) echo 'usage: probes/run.sh [--core]' >&2; exit 2 ;;
esac
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
build() {
  local name=$1
  shift
  nim c --hints:off --mm:orc --nimcache:"$d/cache-$name" -o:"$d/$name" "$@"
}
nim --version | head -1
nim check --hints:off contracts/ports.nim
for name in checkspaces motion transfer lifetime; do
  build "$name" "probes/$name.nim"
  "$d/$name"
done
build generate probes/shader.nim
"$d/generate" "$d/field.comp"
if build forbidden -d:badKernel probes/shader.nim >"$d/error" 2>&1; then
  echo 'unsupported division accepted' >&2; exit 1
fi
grep -Fq 'unsupported field operation' "$d/error" || { cat "$d/error"; exit 1; }
echo "unsupported AST correctly refused"
if [[ ${1:-} == --core ]]; then
  echo 'SKIP reflection, GL dispatch and JSON Schema checks (--core)'
  exit 0
fi
glslangValidator --version | head -1
glslangValidator -G "$d/field.comp" -o "$d/field.spv"
glslangValidator -V -l -q probes/block.vert -o "$d/block.spv" >"$d/reflection"
grep -Eq '^Scene.eye: offset 16,' "$d/reflection"
grep -Eq '^Scene.lights: offset 32,.*arrayStride 16,' "$d/reflection"
grep -Eq '^Scene: .*size 64,' "$d/reflection"
echo "std140 reflection: eye 16, lights 32, stride 16, total 64"
build dispatch -d:readback probes/shader.nim
EGL_PLATFORM=${EGL_PLATFORM:-surfaceless} LIBGL_ALWAYS_SOFTWARE=${LIBGL_ALWAYS_SOFTWARE:-1} "$d/dispatch"
python_bin=${PYTHON:-python3}
if [[ -z ${PYTHON:-} ]] && ! python3 -c 'import jsonschema' 2>/dev/null; then python_bin=/usr/bin/python3; fi
"$python_bin" - <<'PY'
import json, pathlib, jsonschema
def load(name):
    return json.loads(pathlib.Path("contracts",name+".json").read_text())
for key, field, bad in [("diagnostic","tick",-2), ("transfer","rate",[0,1])]:
    schema = load(key+".schema")
    v = jsonschema.Draft202012Validator
    v.check_schema(schema)
    validator = v(schema)
    sample = load("issue" if key == "diagnostic" else key)
    validator.validate(sample)
    for mutation in ({field:bad},{"unexpected":True}):
        if validator.is_valid({**sample,**mutation}):
            raise ValueError("bad record accepted")
    print(key,"schema: example accepted, 2 mutations rejected")
PY
"$python_bin" probes/handoff.py
echo "PASS (probe suite only)"
