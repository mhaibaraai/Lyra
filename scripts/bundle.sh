#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

config="${1:-release}"
case "$config" in
    release) args=(-c release --arch arm64 --arch x86_64 -Xswiftc -warnings-as-errors) ;;
    debug) args=(-c debug) ;;
    *) echo "用法：bash scripts/bundle.sh [debug|release]" >&2; exit 2 ;;
esac

app="build/Lyra.app"
plutil -lint Resources/Info.plist
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/Lyra"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Lyra"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
if [[ "$config" == release ]]; then
    archs="$(lipo -archs "$app/Contents/MacOS/Lyra")"
    for arch in arm64 x86_64; do
        if [[ " $archs " != *" $arch "* ]]; then
            echo "缺少 $arch 架构，实际构建为 $archs。" >&2
            exit 1
        fi
    done
fi
echo "已生成 $app"
