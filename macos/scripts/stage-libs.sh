#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
place() {
    local d="work/build/leno_module/Leno$1/lib/mac"
    mkdir -p "$d"
    cp "work/lib/$2.dylib" "$d/"
}
place Music miniaudio
place Crypto crypto_native
place Image image_native
place SDL3 sdl3_native
place Zlib zlib_native
for lib in SDL3 SDL3_ttf; do
    cp -L "work/sdl/lib/lib$lib.dylib" "work/lib/$lib.dylib"
    chmod u+w "work/lib/$lib.dylib"
    install_name_tool -id "@rpath/$lib.dylib" "work/lib/$lib.dylib"
done
ttf=work/lib/SDL3_ttf.dylib
dep=$(otool -L "$ttf" | awk '$1 ~ /\/libSDL3\.[0-9.]*dylib$/ {print $1}')
[[ -n "$dep" ]]
install_name_tool -change "$dep" @loader_path/SDL3.dylib "$ttf"
place SDL3 SDL3
place SDL3 SDL3_ttf
mkdir -p work/app/mac
cp work/lib/LenoMac.dylib work/app/mac/
