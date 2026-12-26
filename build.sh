#!/bin/bash
set -eu
cd "$(dirname "$0")"
app='Codex Profile Manager.app'
mkdir -p "$app/Contents/"{MacOS,Resources}
source ./compile.sh
rm -f "$app/Contents/Resources/scan.cjs"
cp "$z/LICENSE" "$app/Contents/Resources/Zstandard-LICENSE.txt"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.codexprofile.manager</string>
<key>CFBundleExecutable</key><string>Manager</string>
<key>CFBundleName</key><string>Codex Profile Manager</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>100</string>
<key>CFBundleIconFile</key><string>Manager.icns</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
mkdir -p .build/Manager.iconset
xcrun swift Icon.swift .build/Manager.iconset
iconutil --convert icns .build/Manager.iconset -o "$app/Contents/Resources/Manager.icns"
compile_manager -O -whole-module-optimization -o "$app/Contents/MacOS/Manager"
codesign --force --sign - "$app"
