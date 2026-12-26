#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash build.sh
app="Codex Profile Manager.app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/$app"
ln -s /Applications "$stage/Applications"
file="Codex-Profile-Manager-$version-$(uname -m).dmg"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "Codex Profile Manager" -srcfolder "$stage" "$file"
hdiutil verify "$file" >/dev/null
shasum -a 256 "$file"
