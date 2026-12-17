#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
SOURCES=()
while IFS= read -r file; do
    SOURCES+=("$file")
done < <(find Sources/Lyra -name '*.swift' ! -name 'LyraMain.swift' | sort)
swiftc -swift-version 6 -parse-as-library -lz "${SOURCES[@]}" Tests/Live/LiveSync.swift -o .build/check-live
.build/check-live "${1:?请输入 com.spotify.client 或 com.apple.Music}"
