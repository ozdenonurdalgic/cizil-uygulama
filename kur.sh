#!/bin/bash
# Çizil'i derler ve /Applications (Uygulamalar) içine kurar. Güncellemek için yeniden çalıştırman yeterli.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/Çizil.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Cizil "$APP/Contents/MacOS/Cizil"
cp Info.plist "$APP/Contents/Info.plist"
cp Kaynaklar/Cizil.icns "$APP/Contents/Resources/Cizil.icns"
codesign --force --deep -s - "$APP"
HEDEF="/Applications"
pkill -x Cizil 2>/dev/null || true
rm -rf "$HEDEF/Çizil.app" "$HOME/Applications/Çizil.app"
cp -R "$APP" "$HEDEF/"
echo "Kuruldu: $HEDEF/Çizil.app"
