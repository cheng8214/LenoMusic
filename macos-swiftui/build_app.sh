#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ARCH="${ARCH:-$(uname -m)}"
OUT_APP="${OUT_APP:-$SCRIPT_DIR/LenoMusic.app}"
cd "$SCRIPT_DIR"

echo "==> Building LenoMusic ($ARCH release)..."
mkdir -p "$SCRIPT_DIR/.build/cache" "$SCRIPT_DIR/.build/out"
export CLANG_MODULE_CACHE_PATH="$SCRIPT_DIR/.build/cache"
BIN_PATH="$SCRIPT_DIR/.build/out/LenoMusic"
SOURCES=$(find "$SCRIPT_DIR/Sources/LenoMusic" -name '*.swift' | sort)
swiftc -O -parse-as-library \
    -target "${ARCH}-apple-macosx13.0" \
    -module-cache-path "$SCRIPT_DIR/.build/cache" \
    -framework AppKit \
    -framework SwiftUI \
    -framework AVFoundation \
    -framework CoreGraphics \
    -framework ImageIO \
    -lz \
    $SOURCES \
    -o "$BIN_PATH"

echo "==> Generating AppIcon.icns..."
ICON_PNG="$SCRIPT_DIR/.build/icon_1024.png"
ICONSET="$SCRIPT_DIR/.build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
swift -module-cache-path "$SCRIPT_DIR/.build/cache" "$SCRIPT_DIR/generate_icon.swift" "$ICON_PNG"

for sz in 16 32 128 256 512; do
    sips -z $sz $sz "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z $sz2 $sz2 "$ICON_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done

ICNS_PATH="$SCRIPT_DIR/.build/AppIcon.icns"
python3 - "$ICONSET" "$ICNS_PATH" << 'PY'
import struct, os, sys
d, out_path = sys.argv[1], sys.argv[2]
entries = [
    (b"icp4", "icon_16x16.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for tag, name in entries:
    data = open(os.path.join(d, name), "rb").read()
    chunks += tag + struct.pack(">I", len(data) + 8) + data
out = b"icns" + struct.pack(">I", len(chunks) + 8) + chunks
open(out_path, "wb").write(out)
PY

echo "==> Assembling $OUT_APP..."
rm -rf "$OUT_APP"
mkdir -p "$OUT_APP/Contents/MacOS" "$OUT_APP/Contents/Resources"

cp "$BIN_PATH" "$OUT_APP/Contents/MacOS/LenoMusic"
chmod +x "$OUT_APP/Contents/MacOS/LenoMusic"
cp "$ICNS_PATH" "$OUT_APP/Contents/Resources/AppIcon.icns"

cat > "$OUT_APP/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>LenoMusic</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lenomusic.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LenoMusic</string>
    <key>CFBundleDisplayName</key>
    <string>LenoMusic</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.13</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$OUT_APP"

echo "==> Done! Built: $OUT_APP"
ls -lh "$OUT_APP/Contents/MacOS/LenoMusic" "$OUT_APP/Contents/Resources/AppIcon.icns"
