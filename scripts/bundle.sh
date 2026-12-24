#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

config="${1:-release}"
case "$config" in
    release) args=(-c release --arch arm64 --arch x86_64 -Xswiftc -warnings-as-errors) ;;
    debug) args=(-c debug) ;;
    *) echo "用法：bash scripts/bundle.sh [debug|release]" >&2; exit 2 ;;
esac

args+=(-Xlinker -rpath -Xlinker "@executable_path/../Frameworks")
app="build/Lyra.app"
plutil -lint Resources/Info.plist Sources/Lyra/Resources/*.lproj/*.strings
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/Lyra"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin" "$app/Contents/MacOS/Lyra"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
for locale in en zh-Hans; do
    ditto "Sources/Lyra/Resources/${locale}.lproj" "$app/Contents/Resources/${locale}.lproj"
    for table in Localizable.strings InfoPlist.strings; do
        if [[ ! -f "$app/Contents/Resources/${locale}.lproj/${table}" ]]; then
            echo "缺少本地化资源：${locale}.lproj/${table}" >&2
            exit 1
        fi
    done
done
ditto "$(dirname "$bin")/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"

sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for component in Sparkle Autoupdate Updater.app XPCServices/Downloader.xpc XPCServices/Installer.xpc; do
    if [[ ! -e "$sparkle/$component" ]]; then
        echo "Sparkle.framework 缺少必需组件：$component" >&2
        exit 1
    fi
done
otool -l "$app/Contents/MacOS/Lyra" | grep -F "@executable_path/../Frameworks" >/dev/null
otool -L "$app/Contents/MacOS/Lyra" | grep -F "@rpath/Sparkle.framework/" >/dev/null
if strings "$app/Contents/MacOS/Lyra" | grep -E "unable to find bundle named Lyra_Lyra|could not load resource bundle:" >/dev/null; then
    echo "检测到生产二进制引用了 SwiftPM Bundle.module，打包后的 .app 不含 Lyra_Lyra.bundle 会在启动时崩溃。请改用 Bundle.main 优先的安全资源查找。" >&2
    exit 1
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$config" == release ]]; then
    for binary in "$app/Contents/MacOS/Lyra" "$sparkle/Sparkle"; do
        archs="$(lipo -archs "$binary")"
        for arch in arm64 x86_64; do
            if [[ " $archs " != *" $arch "* ]]; then
                echo "$binary 缺少 $arch 架构，实际构建为 $archs。" >&2
                exit 1
            fi
        done
    done
fi
echo "已生成 $app"
