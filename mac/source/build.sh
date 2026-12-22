#!/bin/bash
# Збирає mac/Konvi.app з вихідного коду (потрібні Xcode Command Line Tools).
# ffmpeg і ffprobe (universal, macOS 12+) покладіть у mac/ffmpeg-bin/ — у git вони не зберігаються.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=Konvi.app; SRC=source
rm -rf build && mkdir -p build
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos12 "$SRC/main.swift" -o build/Konvi-$arch
done
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create build/Konvi-arm64 build/Konvi-x86_64 -output "$APP/Contents/MacOS/Konverter"
cp "$SRC/Info.plist" "$APP/Contents/Info.plist"
cp "$SRC/convert.sh" "$APP/Contents/Resources/convert.sh"; chmod +x "$APP/Contents/Resources/convert.sh"
cp "$SRC/Konvi.icns" "$APP/Contents/Resources/Konvi.icns"
rm -f "$APP/Contents/Resources/droplet.icns" "$APP/Contents/Resources/Assets.car"
if [ -d ffmpeg-bin ]; then cp ffmpeg-bin/ffmpeg ffmpeg-bin/ffprobe ffmpeg-bin/ffmpeg-LICENSE.txt "$APP/Contents/Resources/"; fi
cp ../LICENSE "$APP/Contents/Resources/LICENSE.txt" 2>/dev/null || true
codesign --force --deep -s - "$APP"
rm -rf build
echo "Готово: mac/$APP"
