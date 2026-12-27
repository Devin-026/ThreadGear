#!/bin/bash
# A valid plist alone does not guarantee that Launch Services can run the binary.
set -euo pipefail
app=${1:-ThreadGear.app}
declared=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
actual=$(xcrun otool -l "$app/Contents/MacOS/ThreadGear" | awk '$1 == "minos" {print $2}')
if [[ "$declared" != "14.0" || "$actual" != "$declared" ]]; then
  echo "Expected macOS 14.0, Info.plist=$declared, Mach-O minos=$actual" >&2
  exit 1
fi
echo "PASS: Info.plist and Mach-O both target macOS $actual"
