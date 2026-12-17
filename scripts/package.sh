#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
build="$(plutil -extract CFBundleVersion raw Resources/Info.plist)"
tag="${1:-v$version}"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ || "$tag" != "v$version" ]]; then
    echo "标签必须为 v主版本.次版本.修订号，且与 Info.plist 中的 v$version 一致。" >&2
    exit 2
fi
if [[ ! "$build" =~ ^[1-9][0-9]*$ ]]; then
    echo "CFBundleVersion 必须是正整数。" >&2
    exit 2
fi

bash scripts/bundle.sh release
cd build
archive="Lyra-$version-macOS-universal.zip"
ditto -c -k --keepParent Lyra.app "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
shasum -a 256 -c "$archive.sha256"
