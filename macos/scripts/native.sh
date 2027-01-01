#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
ref=src/port-reference/native-src
mac=src/LenoLang/build/leno_module
out=work/lib
mkdir -p "$out"
build_lib() {
    local lib="$1"
    shift
    clang -arch "$LENO_MAC_ARCH" -dynamiclib -O2 -install_name "@rpath/$lib.dylib" -o "$out/$lib.dylib" "$@"
}
# LenoLang 0.5.6 把 curl 变参包装、回调收集与标题栏补丁放在各模块的 native/macos 下，统一链进 sdl3_native。
build_lib sdl3_native "$ref/LenoSDL3/src/sdl3_native.c" \
    "$mac/LenoSDL3/native/macos/callback_wx_workarounds.c" \
    "$mac/LenoSDL3/native/macos/hidpi_titlebar.c" \
    "$mac/LenoWeb/native/macos/curl_variadic_wrappers.c"
build_lib crypto_native -fvisibility=hidden "$ref/LenoCrypto/src/crypto_native.c"
build_lib image_native -fvisibility=hidden "$ref/LenoImage/src/image_native.c"
build_lib zlib_native native/zlib_native.c -lz
build_lib miniaudio native/history/miniaudio_dll.c -lpthread -framework CoreAudio -framework AudioToolbox -framework CoreFoundation
build_lib LenoMac -fobjc-arc native/desktop.m -framework AppKit
