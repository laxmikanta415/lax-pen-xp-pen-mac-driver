#!/bin/bash
# Packs "build/Lax Pen.app" into build/LaxPen.dmg with an Applications shortcut, for installing on another Mac.
set -euo pipefail

cd "$(dirname "$0")/.."
[ -d "build/Lax Pen.app" ] || { echo "build/Lax Pen.app missing, run scripts/build-app.sh first" >&2; exit 1; }

STAGE="build/dmg-stage"
rm -rf "$STAGE" build/LaxPen.dmg
mkdir -p "$STAGE"
cp -R "build/Lax Pen.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Lax Pen" -srcfolder "$STAGE" -format UDZO -ov build/LaxPen.dmg >/dev/null
rm -rf "$STAGE"
hdiutil verify build/LaxPen.dmg >/dev/null
echo "==> Done: build/LaxPen.dmg ($(du -h build/LaxPen.dmg | cut -f1))"
