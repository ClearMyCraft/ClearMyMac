#!/bin/bash
# Builds build/ClearMyMac.app from the Swift package.
#
#   ./build_app.sh                 # release build for this Mac's architecture
#   ./build_app.sh debug           # debug build
#   UNIVERSAL=1 ./build_app.sh     # universal (arm64 + x86_64) release build
#   VERSION=1.2.0 BUILD_NUMBER=42 ./build_app.sh   # stamp the version into Info.plist
#   SIGN_IDENTITY="Developer ID Application: …" ./build_app.sh   # real signature (default: ad-hoc)
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
APP="build/ClearMyMac.app"

ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c "$CONFIG" --disable-sandbox ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c "$CONFIG" --disable-sandbox ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/ClearMyMac"

mkdir -p build
# Icon and in-app logo come from Resources/LogoSource.png; rebuild them when it changes.
if [ ! -f build/AppIcon.icns ] || [ ! -f build/Logo.png ] || [ Resources/LogoSource.png -nt build/AppIcon.icns ] || [ Tools/MakeIcon.swift -nt build/AppIcon.icns ]; then
    swiftc -parse-as-library Tools/MakeIcon.swift -o build/makeicon
    build/makeicon Resources/LogoSource.png build/icon_1024.png build/Logo.png
    rm -rf build/AppIcon.iconset
    mkdir -p build/AppIcon.iconset
    for size in 16 32 128 256 512; do
        sips -z $size $size             build/icon_1024.png --out "build/AppIcon.iconset/icon_${size}x${size}.png"    >/dev/null
        sips -z $((size*2)) $((size*2)) build/icon_1024.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClearMyMac"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp build/Logo.png "$APP/Contents/Resources/Logo.png"
cp Resources/MenuBarIcon.svg "$APP/Contents/Resources/MenuBarIcon.svg"
cp Resources/LogoMark.png "$APP/Contents/Resources/LogoMark.png"
if [ -d Resources/Localizations ]; then
    cp -R Resources/Localizations/*.lproj "$APP/Contents/Resources/"
fi

if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER}" "$APP/Contents/Info.plist"
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
fi

echo "Built $APP"
