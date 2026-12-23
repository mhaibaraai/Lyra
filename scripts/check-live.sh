#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    com.spotify.client|com.apple.Music) export LYRA_LIVE_PLAYER="$1" ;;
    *) echo "请输入 com.spotify.client 或 com.apple.Music" >&2; exit 2 ;;
esac
swift test --disable-automatic-resolution -Xswiftc -warnings-as-errors --filter verifyLivePlayback
