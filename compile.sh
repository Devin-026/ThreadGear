#!/bin/bash
# Sourced by build.sh and test.sh
set -eu
export MACOSX_DEPLOYMENT_TARGET=14.0
cache="$PWD/.build"
z="$cache/zstd-1.5.7"
mkdir -p "$cache"
if [ ! -e "$cache/zstd.tar.gz" ]; then
  curl --retry 3 -fLsS https://codeload.github.com/facebook/zstd/tar.gz/refs/tags/v1.5.7 -o "$cache/download.tmp"
  mv "$cache/download.tmp" "$cache/zstd.tar.gz"
fi
echo "37d7284556b20954e56e1ca85b80226768902e2edabd3b649e9e72c0c9012ee3  $cache/zstd.tar.gz" | shasum -a 256 -c -
if [ ! -e "$z/lib/libzstd.a" ]; then
  tar -C "$cache" -xzf "$cache/zstd.tar.gz"
  make -s -C "$z/lib" -j4 libzstd.a ZSTD_LEGACY_SUPPORT=0
fi
target="$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}"
xcrun clang -target "$target" -O2 -Wall -I"$z/lib" -c Reader.c -o "$cache/Reader.o"
compile_manager(){
  xcrun swiftc -target "$target" -parse-as-library -import-objc-header Reader.h "$cache/Reader.o" "$z/lib/libzstd.a" App.swift Review.swift Rules.swift Database.swift DailyBackup.swift Service.swift Engine.swift Actions.swift Sync.swift Menu.swift Native.swift Preferences.swift Tour.swift "$@"
}
