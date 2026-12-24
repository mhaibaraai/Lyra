<div align="center">

<img src="docs/images/app-icon.png" width="96" alt="Lyra icon">

# Lyra

**Native macOS desktop lyrics & floating mini card for Apple Music and Spotify**

**English** · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://github.com/mhaibaraai/Lyra)
[![Universal](https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-6366F1)](https://github.com/mhaibaraai/Lyra/releases)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![CI](https://img.shields.io/github/actions/workflow/status/mhaibaraai/Lyra/ci.yml?label=CI)](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/mhaibaraai/Lyra?color=38BDF8)](https://github.com/mhaibaraai/Lyra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-34D399.svg)](LICENSE)

</div>

<p align="center">
  <img src="docs/images/overlay-horizontal.png" width="540" alt="Lyra horizontal desktop overlay showing word-by-word karaoke sweep and Chinese translation">
</p>
<p align="center">
  <sub>Word-by-word karaoke · True vertical CJK · Adaptive mini lyric card · 9 concurrent sources · Pure Swift 6 & AppKit</sub>
</p>

---

## Features

- **Word-by-Word Karaoke & Smart Second Line** — Smooth progressive highlight with automatic line-sync fallback. Show translations, next-line previews, auto mode, or a single line; pauses hold softly dimmed, and long intros cue with three dots.
- **Standalone Mini Lyric Card (<kbd>⌘L</kbd>)** — Independent of the desktop overlay. Resizing dynamically shifts between a pure 1:1 album cover (hover for controls & scrubbable progress bar), a wide side-by-side split, and a tall sidebar with click-to-seek bilingual lyrics.
- **True Vertical CJK Typography** — Upright CJK/Hangul with clockwise-rotated Latin words, built-in Simplified / Traditional conversion (skipping Japanese Kana), click-through locking, and per-display coordinate memory for both orientations.
- **9 Concurrent Sources & Cross-Source Translation** — Queries 8 zero-login sources (AMLL TTML DB, Kugou, NetEase, QQ Music, Kuwo, LRCLIB, VIBE, and PetitLyrics) in parallel out of the box, plus an optional Apple Music official source (off by default) for exclusives and new releases. Automatically borrows aligned human translations when a word-synced match lacks one (**no machine translation**).
- **Precision Sync & Cross-Player Sharing** — Combine per-track tweaks (`±0.1s`) with per-audio-device latency calibration (`±10ms`). Apple Music and Spotify share cached lyrics and offsets automatically via a local recording index.
- **Native macOS Craft** — Built with Swift 6, AppKit, SwiftUI, CoreAnimation, and Sparkle 2. Full English & Simplified Chinese UI, 3 backdrops, 6 palettes + custom colors, hover control bar, and full-screen / screenshot auto-hide.

---

## Showcase

### Mini Lyric Card — Adaptive Layouts

Resize the card freely to fit your workspace; layout switches automatically across three forms:

<p align="center">
  <img src="docs/images/mini-card-horizontal.png" width="640" alt="Lyra Mini Lyric Card in recommended wide horizontal split layout with album cover on the left and scrolling bilingual karaoke lyrics on the right">
  <br>
  <sub><b>Wide Split (Recommended)</b> — Drag wider for side-by-side artwork and scrolling bilingual karaoke lyrics</sub>
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/mini-card-cover.png" width="240" alt="Lyra Mini Lyric Card in 1:1 compact cover mode with hover controls, progress bar, and top glass toolbar">
      <br><sub><b>Compact 1:1 Cover</b> — Pure artwork at rest; hover for playback controls, progress bar & toolbar</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/mini-card-vertical.png" width="200" alt="Lyra Mini Lyric Card in tall vertical split layout with cover on top and scrolling Chinese karaoke lyrics below">
      <br><sub><b>Tall Sidebar Split</b> — Drag taller for a slim companion alongside editors or browsers</sub>
    </td>
  </tr>
</table>

### True Vertical CJK Overlay

<table>
  <tr>
    <td align="center" width="26%">
      <img src="docs/images/overlay-vertical.png" width="76" alt="Lyra vertical CJK overlay with upright Chinese karaoke highlight and next-line preview">
      <br><sub>Vertical CJK · Karaoke</sub>
    </td>
    <td align="center" width="26%">
      <img src="docs/images/overlay-vertical-bilingual.png" width="76" alt="Lyra vertical bilingual overlay with clockwise-rotated English and upright Chinese translation">
      <br><sub>Vertical Bilingual</sub>
    </td>
    <td valign="middle" width="48%">
      <ul>
        <li><b>Upright CJK & Hangul</b> paired with clockwise-rotated Latin runs for natural vertical reading.</li>
        <li><b>Independent per-display anchors</b> remember horizontal and vertical coordinates separately on every monitor.</li>
        <li><b>Instant script conversion</b> between Simplified, Traditional, and Original Chinese while preserving Japanese Kana.</li>
      </ul>
    </td>
  </tr>
</table>

### Native Preferences

<p align="center">
  <img src="docs/images/settings-appearance.png" width="680" alt="Appearance preferences with live dark and light preview alongside orientation, typography, and palette controls">
  <br><sub><b>Appearance</b> — Live dark/light preview with orientation, backdrop, typography, and 6 curated palettes</sub>
</p>

<p align="center">
  <a href="docs/images/settings-general.png"><img src="docs/images/settings-general.png" width="48%" alt="General preferences with language switcher, Mini Lyric Card toggle, hover actions, display picker, and audio sync"></a>
  <a href="docs/images/settings-library.png"><img src="docs/images/settings-library.png" width="48%" alt="Library preferences with 9 toggleable and drag-to-reorder online lyric sources"></a>
  <br><sub><b>Left:</b> General (language, mini card, hover bar, display & audio sync) · <b>Right:</b> Library (9 drag-to-reorder sources & optional Apple Music connection)</sub>
</p>

### How Lyra Compares

| App | Focus & Positioning |
| --- | --- |
| **[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)** | Classic community-maintained app with broad player support, menu-bar lyrics, and widget/AI translation extensions. |
| **[Lyrimuse](https://github.com/Yudaotor/lyrimuse)** | All-in-one suite spanning 25+ players (including web), 16 sources, notch/Touch Bar modes, and Last.fm stats. |
| **Lyra** | Focused Swift 6 native app for Apple Music & Spotify desktop — word-by-word karaoke, true vertical CJK, adaptive mini card, human cross-source translations, and per-device audio sync out of the box. |

---

## Installation

**Requirements**: **macOS 14 (Sonoma)+** and the **Apple Music** or **Spotify desktop app** (web players are not supported).

### Homebrew (Recommended)

```bash
brew install --cask mhaibaraai/tap/lyra
```

> [!NOTE]
> Releases are ad hoc signed (not Apple-notarized). If Gatekeeper blocks first launch, pass `--no-quarantine` to Homebrew or run:
> ```bash
> xattr -dr com.apple.quarantine "/Applications/Lyra.app"
> ```

### Manual Download or Build from Source

- **GitHub Releases**: Download `Lyra-*-macOS-universal.zip` from [Latest Release](https://github.com/mhaibaraai/Lyra/releases/latest) and move `Lyra.app` into `/Applications`.
- **From Source** *(requires Swift 6)*:
  ```bash
  git clone https://github.com/mhaibaraai/Lyra.git && cd Lyra
  bash scripts/bundle.sh && open build/Lyra.app
  ```

### Quick Start

1. Launch Lyra, play a song in Apple Music or Spotify, and grant **Automation** permission when macOS prompts.
2. Click the menu bar note icon (or hover the overlay) to adjust timing, search/import lyrics, or unlock & drag the overlay.
3. Shortcuts (when Lyra is active): <kbd>⌘</kbd>+<kbd>L</kbd> Mini Lyric Card · <kbd>⌘</kbd>+<kbd>,</kbd> Settings · <kbd>⌘</kbd>+<kbd>Q</kbd> Quit.

Software updates are powered by Sparkle 2 (daily version checks against GitHub; manual confirmation before install; works with Homebrew installs too).

---

## Everyday Tips

| Situation | Solution |
| --- | --- |
| Wrong version, live, or cover matched | Open **Search & Select Lyrics…** (automatically relaxes version & duration filters when needed), compare bilingual previews & word-sync badges, then click **Use and Lock**. |
| Apple Music exclusives or brand-new releases | Connect your own Apple Music subscription under **Settings → Library → Apple Music Official Lyrics (Optional)** for official word-synced lyrics & translations. |
| Use a local lyric file | Choose **Import & Lock Lyrics…** (`LRC`, Enhanced LRC, `YRC`, `KRC`, `TTML`, up to 2 MB). |
| Single track slightly ahead or behind | Use **Earlier 0.1s** / **Later 0.1s** or **Reset Offset** in the menu. |
| Bluetooth headphones out of sync | Calibrate per output device under **Settings → General → Audio Sync** (`±10ms` steps; stacks with track offset). |
| Strictly offline / local-only mode | Pause playback, disable all sources under **Settings → Library**, and turn off auto update checks under **Settings → General**. |
| Stuck on "Waiting for Playback" | Allow Lyra under **System Settings → Privacy & Security → Automation** (local rebuilds may require re-granting). |

---

## Sources, Privacy & Local Storage

Lyra **never reads** local player accounts or your Safari/Chrome sessions and sends **no telemetry**. Lookup priority is: **Locked / Imported** → **Apple Music embedded lyrics** → **Local cache** → **9 concurrent online sources** (8 zero-login sources enabled by default + 1 optional Apple Music source; skipped once a local match hits).

- **Optional Apple Music source**: Disabled by default. Only when you explicitly sign in (via an isolated non-persistent in-app login window that clears web data immediately after sign-in) or paste your `media-user-token`, the token is stored strictly in your macOS Keychain, sent only to `amp-api.music.apple.com`, and removed on Disconnect.
- **Local files**: Stored in `~/Library/Application Support/Lyra/` (`lyrics/` for caches and locked copies; `recordings.json` for cross-player matching within ±1s duration). Clearing automatic cache preserves locked copies and offsets.
- **Album artwork**: Fetched only while the Mini Lyric Card is open — local embedded art for Apple Music; on-demand from Spotify's image CDN (`scdn.co`, `spotifycdn.com`) into a bounded in-memory cache (no cookies, no disk cache) when at least one online source is enabled.
- **Screenshot protection**: Enabled by default; requests capture exclusion from macOS and temporarily hides both windows when the system screenshot tool is detected.

<details>
<summary>View all 9 online sources, hosts, and query fields</summary>

| Source | Strengths | Hosts | Query Fields |
| --- | --- | --- | --- |
| Apple Music *(Optional, off by default)* | Official word-sync · Translations | `music.apple.com`, `amp-api.music.apple.com` | Title, artist, storefront, song ID, user Keychain token |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | Curated word-sync · Translations | `fastly.jsdelivr.net`, `cdn.jsdelivr.net`, `raw.githubusercontent.com`, `api.amll.dev` | Spotify ID, or local catalog match + lyric fetch |
| Kugou | KRC word-sync · Translations | `songsearch.kugou.com`, `krcs.kugou.com`, `lyrics.kugou.com` | Title, artist, duration, track hash, lyric ID |
| NetEase Cloud Music | YRC word-sync · Translations | `music.163.com` | Title, artist, track ID |
| QQ Music | QRC word-sync · Translations | `c.y.qq.com`, `shc.y.qq.com`, `i.y.qq.com` | Title, artist, track ID |
| Kuwo | LRCX word-sync · Translations | `search.kuwo.cn`, `kuwo.cn`, `mlyric.kuwo.cn` | Title, artist, track ID |
| LRCLIB | Western synced lyrics | `lrclib.net` | Title, artist, album, duration |
| VIBE | Korean synced lyrics | `apis.naver.com` | Title, artist, track ID |
| PetitLyrics | Japanese word-sync & synced | `p1.petitlyrics.com`, `p0.petitlyrics.com`, `on.petitlyrics.com` | Title, artist, duration, lyric ID |

</details>

---

## Development

```bash
swift test                                        # Run Swift unit tests
python3 -B -m unittest discover -s scripts        # Run release/script tests
bash scripts/bundle.sh                            # Build Universal .app (arm64 + x86_64)
bash scripts/check-live.sh com.apple.Music        # Live playback check (or com.spotify.client)
```

<details>
<summary>Release workflow</summary>

From a clean `main` branch, run `bash scripts/release.sh [patch|minor|major|X.Y.Z]` (supports `--dry-run`). Pushing the tag triggers GitHub Actions to sign the Universal archive and Sparkle `appcast.xml`, publish the GitHub Release, and update the Homebrew Cask tap when configured.

</details>

---

## License & Disclaimer

Released under the [MIT License](LICENSE). All lyrics belong to their respective copyright holders; Lyra is intended for personal study and desktop lyric display only.
