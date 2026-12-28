#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="$PWD/work/package/LenoMusic.app"
tree="$bundle/Contents"
res="$tree/Resources"
lib="$tree/Frameworks"
mkdir -p "$PWD/work/package"
if [[ -d "$bundle" ]]; then
    mv "$bundle" "$(mktemp -d "$PWD/work/package/previous.XXXXXX")/"
fi
mkdir -p "$tree/MacOS" "$res/Licenses" "$lib"
cp work/build/leno_vm "$tree/MacOS/LenoMusic"
cp work/app/musicdl_gui.lenb "$res/"
cp -R work/app/images "$res/"
cp work/lib/{SDL3,SDL3_ttf,sdl3_native,image_native,crypto_native,zlib_native,miniaudio,LenoMac}.dylib "$lib/"
cp ../LICENSE "$res/Licenses/LenoMusic.txt"
cp src/LenoLang/LICENSE "$res/Licenses/LenoLang.txt"
sdl=src/port-reference/native-src/upstream/build/leno_module/LenoSDL3/src
cp "$sdl/sdl3/LICENSE.txt" "$res/Licenses/SDL3.txt"
cp "$sdl/sdl3_ttf/LICENSE.txt" "$res/Licenses/SDL3_ttf.txt"
cp native/FTL.TXT "$res/Licenses/FreeType.txt"
cp "$sdl/sdl3_ttf/external/harfbuzz/COPYING" "$res/Licenses/HarfBuzz.txt"
cat > "$res/Licenses/Source.txt" <<'TXT'
LenoMusic https://github.com/cheng8214/LenoMusic
LenoLang 0.5.3 https://github.com/cheng8214/LenoLang
macOS native bridges, font support, SDL and HTTP compatibility changes
https://github.com/jarodHAN/LenoMusic-macos (9105624)
miniaudio and stb_vorbis from LenoLang 44d187c, public domain option.
stb_image and stb_image_write by Sean Barrett and contributors, public domain option.
TXT
cp scripts/Info.plist "$tree/Info.plist"
version=$(awk -F'"' '/^version[[:space:]]*=/{print $2; exit}' ../leno.toml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
plutil -replace CFBundleShortVersionString -string "$version" "$tree/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$tree/Info.plist"
plutil -lint "$tree/Info.plist"
icons=work/AppIcon.iconset
mkdir -p "$icons"
for edge in 16 32 128 256 512; do
    for factor in 1 2; do
        tail=""
        if [[ $factor == 2 ]]; then tail=@2x; fi
        px=$((edge * factor))
        sips -z "$px" "$px" work/app/images/index.png --out "$icons/icon_${edge}x${edge}${tail}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$res/AppIcon.icns"
for f in "$lib/"*.dylib "$tree/MacOS/LenoMusic"; do
    lipo "$f" -verify_arch x86_64
    otool -L "$f"
    otool -L "$f" | awk 'NR > 1 && $1 !~ /^(@loader_path\/|@rpath\/|\/usr\/lib\/|\/System\/Library\/)/ {print "未知外部库", $1; exit 1}'
    codesign --force --sign - --timestamp=none "$f"
done
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --deep --strict --verbose=2 "$bundle"
