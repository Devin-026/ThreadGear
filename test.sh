#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -D TEST -parse-as-library App.swift Rules.swift Tests.swift -o "$tmp/test"
"$tmp/test"
