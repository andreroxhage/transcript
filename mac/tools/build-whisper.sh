#!/bin/zsh
# Builds the whisper-cli that ships inside the app: whisper.cpp at a pinned release, Metal shaders embedded,
# static libraries, no CPU features newer than the first Apple silicon Mac. Prints the binary's path.
# Built once per version in ~/Library/Developer/Transcript/whisper.cpp-<version>, then reused.
set -euo pipefail
source "${0:A:h:h}/app.env"
version=v1.9.5 commit=d1be6fde11ac6e0407606b4e42fe72d34add8037
dir="$HOME/Library/Developer/$name/whisper.cpp-$version"
bin="$dir/build/bin/whisper-cli"
if [[ ! -x "$bin" ]]; then
  command -v cmake >/dev/null || { echo "cmake is missing: brew install cmake" >&2; exit 1; }
  # A tag can move: the build is of the commit it named when it was pinned. An interrupted clone is started again.
  if [[ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" != "$commit" ]]; then
    rm -rf "$dir"
    git -c advice.detachedHead=false clone -q --depth 1 --branch "$version" https://github.com/ggml-org/whisper.cpp "$dir" >&2
    [[ "$(git -C "$dir" rev-parse HEAD)" == "$commit" ]] || { echo "whisper.cpp $version is no longer $commit" >&2; exit 1; }
  fi
  cmake -S "$dir" -B "$dir/build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF \
    -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF > "$dir/cmake.log" 2>&1 \
    || { tail -20 "$dir/cmake.log" >&2; exit 1; }
  cmake --build "$dir/build" --config Release --target whisper-cli -j > "$dir/build.log" 2>&1 \
    || { grep -E "error" "$dir/build.log" | head -20 >&2; exit 1; }
fi
echo "$bin"
