#!/bin/bash
# Builds "build/Lax Pen.app" as a universal (Apple Silicon + Intel) app and signs it.
# Signing identity: $NIB_SIGN_IDENTITY, else the first "Apple Development" identity in the keychain,
# else ad-hoc (works, but macOS asks for permissions again after every rebuild).
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${NIB_VERSION:-1.1.0}"
BUILD="$(date +%Y%m%d%H%M)"
APP="build/Lax Pen.app"

echo "==> Building universal binary"
swift build -c release --arch arm64 --arch x86_64 --product NibApp
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/NibApp"
lipo -info "$BIN"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LaxPen"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" packaging/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Icon"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "==> Signing"
IDENTITY="${NIB_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
fi
if [ -n "$IDENTITY" ]; then
  echo "    identity ${IDENTITY:0:8}…"
  codesign --force --sign "$IDENTITY" --identifier local.laxpen.app --timestamp=none "$APP"
else
  echo "    no signing identity found, signing ad-hoc"
  codesign --force --sign - --identifier local.laxpen.app "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"
echo "==> Done: $APP ($VERSION build $BUILD)"
