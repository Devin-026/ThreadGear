#!/bin/bash
set -eu
cd "$(dirname "$0")"
app='Codex Profile Manager.app'
mkdir -p "$app/Contents/"{MacOS,Resources}
cp scan.cjs "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.codexprofile.manager</string>
<key>CFBundleExecutable</key><string>Manager</string>
<key>CFBundleName</key><string>Codex Profile Manager</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.6.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swiftc -parse-as-library App.swift Rules.swift Database.swift Service.swift Engine.swift Actions.swift Sync.swift Menu.swift -o "$app/Contents/MacOS/Manager"
codesign --force --sign - "$app"
