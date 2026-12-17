#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "用法：bash scripts/render-cask.sh <版本号> <sha256> [owner/repo]" >&2
    exit 2
fi

version="$1"
sha256="$2"
repo="${3:-mhaibaraai/Lyra}"
owner="${repo%%/*}"

if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "版本号必须为 主版本.次版本.修订号 格式，收到：$version" >&2
    exit 2
fi

if [[ ! "$sha256" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "sha256 必须为 64 位十六进制字符串，收到：$sha256" >&2
    exit 2
fi

sha256_lower="$(printf '%s' "$sha256" | tr '[:upper:]' '[:lower:]')"

cat <<EOF
cask "lyra" do
  version "${version}"
  sha256 "${sha256_lower}"

  url "https://github.com/${repo}/releases/download/v#{version}/Lyra-#{version}-macOS-universal.zip"
  name "Lyra"
  desc "Desktop lyrics for Apple Music and Spotify on macOS"
  homepage "https://github.com/${repo}"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Lyra.app"

  zap trash: [
    "~/Library/Application Support/Lyra",
    "~/Library/Caches/app.lyra.Lyra",
    "~/Library/Preferences/app.lyra.Lyra.plist",
  ]

  caveats <<~EOS
    Lyra is ad hoc signed and not notarized by Apple.
    If macOS blocks the app on first launch, run:
      xattr -dr com.apple.quarantine "/Applications/Lyra.app"
    Or install with:
      brew install --cask --no-quarantine ${owner}/tap/lyra
  EOS
end
EOF
