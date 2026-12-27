#!/bin/bash
set -eu
cd "$(dirname "$0")"
app='ThreadGear.app'
mkdir -p "$app/Contents/"{MacOS,Resources}
source ./compile.sh
cp "$z/LICENSE" "$app/Contents/Resources/Zstandard-LICENSE.txt"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<!-- Preserve the preference domain for existing presets, locks and account rules. -->
<key>CFBundleIdentifier</key><string>local.codexprofile.manager</string>
<key>CFBundleExecutable</key><string>ThreadGear</string>
<key>CFBundleDisplayName</key><string>ThreadGear</string>
<key>CFBundleName</key><string>ThreadGear</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>141</string>
<key>CFBundleIconFile</key><string>ThreadGear.icns</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleShortVersionString</key><string>1.4.1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
mkdir -p .build/ThreadGear.iconset
xcrun swift Icon.swift .build/ThreadGear.iconset
iconutil --convert icns .build/ThreadGear.iconset -o "$app/Contents/Resources/ThreadGear.icns"
compile_manager -O -whole-module-optimization -o "$app/Contents/MacOS/ThreadGear"
bash check-macos.sh "$app"
codesign --force --sign - "$app"
