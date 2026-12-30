#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export PATH="$PWD/deps/venv/bin:$PATH"
# 部分新版 Command Line Tools 没把 SDK 的 libc++ 头目录加入默认搜索路径。
if ! printf '#include <cassert>\n' | xcrun c++ -E -x c++ - >/dev/null 2>&1; then
    cxx_include="$(xcrun --show-sdk-path)/usr/include/c++/v1"
    [[ -f "$cxx_include/cassert" ]] || { echo "找不到 Command Line Tools 的 libc++ 头文件"; exit 1; }
    export CPLUS_INCLUDE_PATH="$cxx_include${CPLUS_INCLUDE_PATH:+:$CPLUS_INCLUDE_PATH}"
fi
sdl_src="$PWD/src/port-reference/native-src/upstream/build/leno_module/LenoSDL3/src"
prefix="$PWD/work/sdl"
opts=(-G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_OSX_ARCHITECTURES=$LENO_MAC_ARCH" "-DCMAKE_INSTALL_PREFIX=$prefix" -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_SHARED_LINKER_FLAGS=-Wl,-headerpad_max_install_names)
cmake -S "$PWD/work/sdl3-macos" -B work/obj-sdl-macos "${opts[@]}" -DSDL_TESTS=OFF -DSDL_TEST_LIBRARY=OFF -DSDL_EXAMPLES=OFF -DSDL_STATIC=OFF -DSDL_SHARED=ON -DSDL_INSTALL=ON
cmake --build work/obj-sdl-macos --parallel 8
cmake --install work/obj-sdl-macos
cmake -S "$sdl_src/sdl3_ttf" -B work/obj-ttf "${opts[@]}" "-DCMAKE_PREFIX_PATH=$prefix" -DSDLTTF_VENDORED=ON -DSDLTTF_PLUTOSVG=OFF -DSDLTTF_HARFBUZZ=ON -DSDLTTF_SAMPLES=OFF -DSDLTTF_INSTALL=ON -DBUILD_SHARED_LIBS=ON
cmake --build work/obj-ttf --parallel 6
cmake --install work/obj-ttf
otool -L "$prefix"/lib/libSDL3{,_ttf}.dylib
