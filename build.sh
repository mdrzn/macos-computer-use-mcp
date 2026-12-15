#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p bin
swiftc -parse-as-library -O -module-cache-path "${TMPDIR:-/tmp}/macmcp-swift-$UID" Sources/*.swift -o bin/mac-use.new
codesign --force --sign - --identifier local.macuse.agent bin/mac-use.new
mv bin/mac-use.new bin/mac-use
swiftc -O -module-cache-path "${TMPDIR:-/tmp}/macmcp-swift-$UID" Menu/*.swift -o bin/mac-use-menu
app=bin/MacUseMenu.app
mkdir -p "$app/Contents/MacOS"
cp bin/mac-use-menu "$app/Contents/MacOS/mac-use-menu"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.macuse.menu</string>
<key>CFBundleName</key><string>Mac Use</string>
<key>CFBundleExecutable</key><string>mac-use-menu</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSMicrophoneUsageDescription</key><string>Registra su richiesta un comando vocale da trascrivere sul Mac.</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
