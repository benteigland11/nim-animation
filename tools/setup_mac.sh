#!/bin/bash
# setup_mac.sh: what the renderer needs on an Apple Silicon Mac, all inside build/mac.
#   tools/setup_mac.sh            fetch, check and build (about a minute)
# Nothing is installed anywhere else. Delete build/mac to undo it.
# It needs Apple's command line tools (xcode-select --install) and cmake.
# Pillow and NumPy go in build/mac/pythonX.Y, where ./sculpt looks.
set -euo pipefail
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || { echo "This is for Apple Silicon Macs." >&2; exit 64; }
command -v clang >/dev/null && command -v cmake >/dev/null || { echo "Install Apple's command line tools (xcode-select --install) and cmake first." >&2; exit 69; }
here="$(cd "$(dirname "$0")/.." && pwd)/build/mac"
mkdir -p "$here/get" "$here/lib" "$here/bin"
cd "$here/get"

fetch() {  # address, file, sha256
  [ -f "$2" ] || curl -fsSL --retry 3 -o "$2" "$1"
  [ "$(shasum -a 256 "$2" | cut -d' ' -f1)" = "$3" ] || { echo "$2 is not the file expected. Delete $here/get/$2 and try again." >&2; exit 65; }
}
python="$here/python$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
[ -d "$python/PIL" ] && [ -d "$python/numpy" ] || python3 -m pip install -q --disable-pip-version-check --target "$python" --upgrade pillow numpy
jobs=()
fetch https://github.com/RenderKit/embree/releases/download/v4.5.0/embree-4.5.0.arm64.macosx.zip embree.zip \
  3517a6a1bf643dad5539bf53a5eda3670083c33fa9766233f059f8e597d09353 & jobs+=($!)
fetch https://github.com/RenderKit/oidn/releases/download/v2.5.1/oidn-2.5.1.arm64.macos.tar.gz oidn.tar.gz \
  98e0aca8e7ab69e9f4f0191582a500fd8b0d9085d68662f18ab6469e934a6efd & jobs+=($!)
fetch https://github.com/KhronosGroup/glslang/releases/download/16.7.0/glslang-16.7.0-macos-universal-release.tar.gz glslang.tar.gz \
  acda3719606175cb4617ef6b510ddf5048d46b9106c7c4482c377b176cb43972 & jobs+=($!)
for job in "${jobs[@]}"; do wait "$job"; done

translator=41c2648  # SPIRV-Cross has no releases for the Mac. This commit is the one tested.
if [ ! -x "$here/bin/spirv-cross" ]; then
  [ -d SPIRV-Cross ] || git clone -q https://github.com/KhronosGroup/SPIRV-Cross.git
  git -C SPIRV-Cross checkout -q "$translator"
  cmake -S SPIRV-Cross -B SPIRV-Cross/build -DCMAKE_BUILD_TYPE=Release -DSPIRV_CROSS_ENABLE_TESTS=OFF >/dev/null
  cmake --build SPIRV-Cross/build -j "$(sysctl -n hw.ncpu)" --target spirv-cross >/dev/null
  cp SPIRV-Cross/build/spirv-cross "$here/bin/"
fi
rm -rf open && mkdir open
unzip -q embree.zip -d open
tar -xf oidn.tar.gz -C open
tar -xf glslang.tar.gz -C open
# Keep each library beside the ones it opens by its own folder.
find open -name '*.dylib' -path '*lib*' -exec cp -R {} "$here/lib/" \;
cp "$(find open -type f -name glslang -perm +111 | head -1)" "$here/bin/"
rm -rf open
[ -e "$here/lib/libembree4.4.dylib" ] && [ -e "$here/lib/libOpenImageDenoise.2.dylib" ] && "$here/bin/glslang" --version >/dev/null
echo "Ready: $here"
command -v nim >/dev/null || echo "Nim 2.4.4 is still needed: https://nim-lang.org/install.html"
command -v ffmpeg >/dev/null || echo "FFmpeg is still needed to make films: brew install ffmpeg"
