#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -D TEST -parse-as-library App.swift Rules.swift Database.swift Service.swift Engine.swift Actions.swift Sync.swift Menu.swift Integration.swift Tests.swift -o "$tmp/test"
sandbox-exec -p '(version 1)(allow default)(deny network-outbound)' "$tmp/test" "$@"
