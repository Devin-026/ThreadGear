#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
source ./compile.sh
compile_manager -D TEST Integration.swift Tests.swift -o "$tmp/test"
sandbox-exec -p '(version 1)(allow default)(deny network-outbound)' "$tmp/test" "$@"
