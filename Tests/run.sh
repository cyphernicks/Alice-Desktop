#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
scratch="$(mktemp -d "$PWD/build/test.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
sources=()
for file in Sources/*.swift; do
    [[ "$file" == Sources/Desktop.swift ]] || sources+=("$file")
done
swiftc -swift-version 5 -target arm64-apple-macosx15.0 -module-cache-path "$scratch/cache" "${sources[@]}" Tests/Check.swift -o "$scratch/check"
"$scratch/check"
