#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=27.0
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target}"
OUT="${OUT:-$PWD/build}"
APP="$OUT/Dársena.app"
mkdir -p "$APP/Contents/"{MacOS,Resources}
cargo build --release --locked
cp Mac/Info.plist "$APP/Contents/Info.plist"
if [ -f Mac/AppIcon.icns ]; then cp Mac/AppIcon.icns "$APP/Contents/Resources/"; fi
xcrun swiftc -swift-version 5 -O -parse-as-library -import-objc-header Mac/Bridge.h -target arm64-apple-macos27.0 Mac/*.swift "$CARGO_TARGET_DIR/release/libdarsena.a" -o "$APP/Contents/MacOS/Darsena"
codesign --force --sign - --identifier dev.darsena.local "$APP"
echo "$APP"
