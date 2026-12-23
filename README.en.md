<div align="center">

<img src="docs/images/app-icon.png" width="112" alt="Lyra icon">

# Lyra

**Native macOS desktop lyrics for Apple Music & Spotify**

[简体中文](README.md) · **English**

[![Platform](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://github.com/mhaibaraai/Lyra)
[![Architecture](https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-6366F1)](https://github.com/mhaibaraai/Lyra/releases)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![CI](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml/badge.svg)](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/mhaibaraai/Lyra?color=38BDF8)](https://github.com/mhaibaraai/Lyra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-34D399.svg)](LICENSE)

</div>

<p align="center">
  <img src="docs/images/lyrics.png" width="660" alt="Lyra horizontal desktop lyrics with word-by-word karaoke highlight and English translation underneath">
</p>

<p align="center">
  <sub>Built with Swift 6 & native macOS frameworks · Word-by-word karaoke · Horizontal & vertical CJK · 8 concurrent sources</sub>
</p>

Lyra floats the current line effortlessly over your macOS desktop as you listen. Words illuminate smoothly in time with the vocals when word-level timing is available, and fall back gracefully to line-by-line sync otherwise. The second line automatically shows a translation when present, or previews the next line so you can sing along. Pause and the overlay holds the current line softly dimmed without animation; missing lyrics and idle playback stay clearly indicated; seek and it snaps right back; during long intros or instrumental breaks it steps out of the way and cues the vocals with three gentle dots.

---

## Highlights

- **Pure Native & Bilingual**: Written in Swift 6 using AppKit, SwiftUI, and CoreAnimation — with Sparkle 2 for software updates. Ships as a lightweight Universal binary for Apple Silicon and Intel, with full English and Simplified Chinese UI (automatically follows your macOS language or switches live under Settings → General).
- **Word-by-Word Karaoke & Smart Second Line**: Smooth progressive word highlight; configure the second line as Auto, Next Line, Translation, or Single Line.
- **Horizontal & True Vertical CJK Layout**: Drag anywhere, lock to let clicks pass through, and remember horizontal and vertical coordinates independently per display. Vertical mode keeps CJK and Hangul upright while rotating Latin words clockwise, with built-in Simplified / Traditional / Original Chinese conversion (automatically skipping Japanese Kana).
- **Standalone Mini Lyric Card**: Toggle from the menu bar or press <kbd>⌘</kbd> + <kbd>L</kbd> while Lyra is active. The card works independently of the desktop overlay. Rests as a clean 1:1 album cover and reveals playback controls, a scrubbable progress bar, and toolbar on cover hover; dragging the window taller or wider dynamically reveals scrolling bilingual lyrics with click-to-seek.
- **8 Concurrent Sources + Cross-Source Translation Alignment**: Queries AMLL TTML DB, Kugou (KRC), NetEase (YRC), QQ Music (QRC), Kuwo (LRCX), LRCLIB, VIBE, and PetitLyrics in parallel, ranking candidates by metadata accuracy, timing precision, word sync, and translations. When a word-timed lyric lacks a Chinese translation, Lyra aligns matching lines from another source while preserving original word timing (**no machine translation**).
- **Precision Sync & Per-Device Latency**: Fine-tune individual tracks in `±0.1 s` steps, and calibrate each audio output device in `±10 ms` steps (ideal when switching between Bluetooth headphones and speakers). Both offsets combine automatically.
- **Cross-Player Sharing & Local Lock**: A local recording index lets Apple Music and Spotify share cached lyrics and offsets for the same track. Manually search with bilingual previews and lock your pick, or import local LRC, Enhanced LRC, YRC, KRC, or TTML files (up to 2 MB).
- **Thoughtful Desktop Etiquette**: Automatically hides in full-screen apps and during screenshots (enabled by default). Choose Dark Glass, System Adaptive Glass, or Borderless with adjustable text shadow, plus 6 curated palettes and custom colors. Configure hover behavior (Show Control Bar / Fade Out / None), and even hide the menu bar icon while keeping full control via the hover bar.

### How Lyra Compares to LyricsX & Lyrimuse

| App | Focus & Strengths |
| --- | --- |
| **[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)** | A long-standing classic (now maintained via community forks) offering broad player support, menu-bar lyrics, and extensions like desktop widgets and AI translation. |
| **[Lyrimuse](https://github.com/Yudaotor/lyrimuse)** | A feature-rich all-in-one suite supporting 25+ players (including web players), 16 sources, 5 display surfaces (lyrics window, notch capsule, Touch Bar, etc.), and Last.fm scrobbling/stats. |
| **Lyra** | **Focused, lightweight, native overlay**: built with Swift 6 exclusively for Apple Music & Spotify desktop apps, prioritizing smooth word-by-word karaoke, **true vertical CJK typography**, cross-source human translation alignment (no machine translation), per-output-device latency sync, and unobtrusive full-screen/screenshot hiding. |

---

## Screenshots

### Live Desktop Overlay: Horizontal & Vertical

<table>
  <tr>
    <td align="center" width="66%">
      <img src="docs/images/lyrics_live.png" width="460" alt="Lyra live capture: horizontal bilingual lyrics in Sky Blue on Apple Music">
      <br><sub>Horizontal bilingual: Sky Blue palette + aligned Chinese translation (live capture)</sub>
    </td>
    <td align="center" width="17%">
      <img src="docs/images/vertical_live.png" width="68" alt="Lyra Nebula Violet vertical word-by-word Chinese lyrics">
      <br><sub>Vertical word-sync</sub>
    </td>
    <td align="center" width="17%">
      <img src="docs/images/vertical.png" width="68" alt="Lyra vertical bilingual lyrics with upright Chinese and clockwise-rotated English">
      <br><sub>Vertical bilingual</sub>
    </td>
  </tr>
</table>

### Settings: Live Preview & Fine-Grained Control

<p align="center">
  <img src="docs/images/appearance.png" width="720" alt="Appearance settings with live light/dark preview alongside layout, font, and palette controls">
</p>
<p align="center">
  <sub>Appearance: live preview on dark & light backgrounds alongside orientation, second-line, typography, and 6 color palettes</sub>
</p>

<p align="center">
  <a href="docs/images/general.png"><img src="docs/images/general.png" width="48%" alt="General settings for hover behavior, full-screen hide, screenshot hide, display picker, and audio sync"></a>
  <a href="docs/images/library.png"><img src="docs/images/library.png" width="48%" alt="Library settings with 8 toggleable and reorderable lyrics sources"></a>
</p>
<p align="center">
  <sub>Left: General — language, hover actions, full-screen & screenshot hiding, multi-display & audio sync · Right: Library — 8 toggleable, drag-to-reorder sources</sub>
</p>

---

## Installation & Getting Started

**Requirements**: **macOS 14 (Sonoma) or later**, and the **Apple Music** or **Spotify desktop app** (web players are not supported).

### Option 1: Homebrew (Recommended)

```bash
brew install --cask mhaibaraai/tap/lyra
```

> [!NOTE]
> Builds are ad hoc signed and not notarized by Apple. If macOS Gatekeeper blocks the first launch, clear the quarantine attribute on Lyra:
> ```bash
> xattr -dr com.apple.quarantine "/Applications/Lyra.app"
> ```
> Or pass `--no-quarantine` when installing with Homebrew.

### Option 2: Download from GitHub Releases

1. Grab `Lyra-*-macOS-universal.zip` (Apple Silicon & Intel) from [Latest Release](https://github.com/mhaibaraai/Lyra/releases/latest).
2. Unzip and move `Lyra.app` into `/Applications`.
3. If blocked on first launch, run `xattr -dr com.apple.quarantine "/Applications/Lyra.app"`.

### Option 3: Build from Source

Requires Xcode or Command Line Tools with Swift 6:

```bash
git clone https://github.com/mhaibaraai/Lyra.git
cd Lyra
bash scripts/bundle.sh
open build/Lyra.app
```

### First Run

1. Launch Lyra and play a song in Apple Music or Spotify. When macOS prompts, grant Automation permission so Lyra can read playback info.
2. Click the music note icon in the menu bar. Press <kbd>⌘</kbd> + <kbd>,</kbd> for Settings and <kbd>⌘</kbd> + <kbd>Q</kbd> to quit.
3. To reposition lyrics, uncheck Lock Position, drag the overlay where you like, and lock it again to restore click-through.

### Software Updates

Choose Check for Updates… from the menu bar, or configure options under Settings → General → Software Updates. By default, Lyra checks GitHub once a day for stable releases without sending any playback or personal data. Automatic download and install on quit is off by default and requires your confirmation. Homebrew installations also support in-app updates; older versions without an update menu only need one manual upgrade.

> [!TIP]
> **Prefer strictly local / offline lyrics?** Pause playback before opening Lyra, go to Settings → Library to disable all online sources, and turn off automatic update checks under Settings → General → Software Updates. Disabling all online sources also stops Spotify cover downloads. Local Apple Music artwork remains available. All 8 sources are enabled by default. See [Privacy & Local Storage](#privacy--local-storage).

---

## Everyday Scenarios & Troubleshooting

| Situation | What to do |
| --- | --- |
| Matched a cover, live, or wrong version | Open Search & Select Lyrics…. Edit the title or artist, compare albums, word-sync badges, and bilingual previews, then click Use and Lock. |
| You have a better local lyric file | Choose Import & Lock Lyrics…. Supports LRC, Enhanced LRC, YRC, KRC, and TTML up to 2 MB; Lyra keeps a local copy. |
| Want automatic matching back | Choose Unlock & Fetch Again. For unlocked tracks, Fetch Lyrics Again bypasses the automatic cache. |
| One track is slightly ahead or behind | Use Earlier 0.1s or Later 0.1s in the menu, or Reset Offset. |
| Every track is off on Bluetooth headphones | Go to Settings → General → Audio Sync and tune the output device in 10 ms steps (positive delays, negative advances). Combines with per-track offset. |
| Stuck on "Waiting for Playback" | Check System Settings → Privacy & Security → Automation. Rebuilding with a new local ad hoc signature may require re-granting permission. |

---

## How Matching Works

Lyra checks sources in this order and skips online lyric queries whenever a local match hits during normal playback:

1. **Manually locked / imported local copy** (highest priority)
2. **Embedded synced lyrics from Apple Music** (note: scrolling lyrics visible inside Music.app are not always exposed to external apps)
3. **Automatic local cache** (shared across Apple Music & Spotify)
4. **8 concurrent online sources** (Spotify tracks can look up AMLL community lyrics directly by Spotify ID)

When querying online, Lyra scores candidates on metadata accuracy, timing coverage, word-level sync, and translation quality, using your Library order to break close ties. Recognized podcasts, ads, and instrumental tracks are skipped automatically, and automatic matches containing only an instrumental notice are hidden.

---

## Privacy & Local Storage

Lyra **never reads** player accounts or browser sessions and **sends no telemetry or analytics**. Online sources receive only the minimal track metadata required for lookup; changing source settings cancels in-flight requests immediately.

<details>
<summary>View all 8 online sources, hosts, and lookup fields</summary>

| Source | Strengths | Hosts | Lookup Fields |
| --- | --- | --- | --- |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | Curated word-sync · Translations | `fastly.jsdelivr.net`, `cdn.jsdelivr.net`, `raw.githubusercontent.com`, `api.amll.dev` | Spotify track ID, or catalog download followed by local match and lyric file fetch |
| Kugou | KRC word-sync · Translations | `songsearch.kugou.com`, `krcs.kugou.com`, `lyrics.kugou.com` | Title, artist, duration, track hash, lyric ID |
| NetEase Cloud Music | YRC word-sync · Translations | `music.163.com` | Title, artist, track ID |
| QQ Music | QRC word-sync · Translations | `c.y.qq.com`, `shc.y.qq.com`, `i.y.qq.com` | Title, artist, track ID |
| Kuwo | LRCX word-sync · Translations | `search.kuwo.cn`, `kuwo.cn`, `mlyric.kuwo.cn` | Title, artist, track ID |
| LRCLIB | Western synced lyrics | `lrclib.net` | Title, artist, album, duration |
| VIBE | Korean synced lyrics | `apis.naver.com` | Title, artist, track ID |
| PetitLyrics | Japanese word-sync & synced | `p1.petitlyrics.com`, `p0.petitlyrics.com`, `on.petitlyrics.com` | Title, artist, duration, lyric ID |

Third-party endpoints may change over time. Toggle individual sources, drag to reorder, or restore defaults anytime under Settings → Library.

</details>

- **Local Storage**: Lives under `~/Library/Application Support/Lyra/`. `lyrics/` stores automatic caches, locked copies, and unmatched track records; `recordings.json` shares lyrics and offsets between Apple Music and Spotify when title, artist, and edition tags match within 1 second of duration.
- **Clear Automatic Cache**: Removes only auto-downloaded lyrics while preserving locked copies, local imports, offsets, and unmatched records. The AMLL catalog index is stored separately in the system caches directory.
- **Mini Lyric Card & Album Artwork**: Artwork is fetched on demand only while the Mini Lyric Card window is open. For Apple Music, Lyra reads embedded artwork directly from the local app without network requests. For Spotify, when at least one online lyric source is enabled, Lyra downloads the cover image from Spotify's official image CDN (`scdn.co`, `spotifycdn.com`) into a bounded in-memory cache (no cookies, no disk cache).
- **Hide During Screenshots**: Enabled by default. Lyra asks macOS to exclude lyric windows from capture. It temporarily hides both the overlay and the Mini Lyric Card while it detects the system screenshot tool. Third-party capture or screen-sharing tools may still record them — toggle off Show Lyrics and Mini Lyric Card when privacy is critical.

---

## Development & Releases

```bash
# Run offline unit tests
swift test
python3 -B -m unittest discover -s scripts

# Build release binary
swift build -c release

# Bundle universal .app (Apple Silicon + Intel)
bash scripts/bundle.sh
```

**Live playback verification**: Enable lyrics and play a synced section with at least two lines in ~12 seconds, then run for your active player:

```bash
bash scripts/check-live.sh com.apple.Music
bash scripts/check-live.sh com.spotify.client
```

**CI & One-Command Release**: On pull requests, pushes to `main`, and manual runs, the [CI workflow](.github/workflows/ci.yml) validates `swift format`, shell scripts, and `Info.plist`, runs offline tests, and builds a universal archive. From a clean `main` branch:

```bash
bash scripts/release.sh                 # Interactive version bump & release
bash scripts/release.sh patch           # Bump patch (also supports minor / major / current / X.Y.Z)
bash scripts/release.sh 0.1.0 --dry-run # Dry run without modifying git history or pushing
```

Pushing a `vX.Y.Z` tag triggers GitHub Actions to verify the previous appcast, sign and verify both the archive and the new `appcast.xml` with the `SPARKLE_PRIVATE_KEY` repository secret (paired with `SUPublicEDKey` in `Info.plist`), and publish the GitHub Release; when `HOMEBREW_TAP_TOKEN` is configured, it also updates `Casks/lyra.rb` in `mhaibaraai/homebrew-tap`. Published release assets should not be overwritten — bump both version and build number for any follow-up fix.

---

## Disclaimer

All lyrics are the property and copyright of their respective owners. Lyra is intended for personal study and desktop lyric display only.
