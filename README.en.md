<h1 align="center">Lyra</h1>

<p align="center">Desktop lyrics for Apple Music and Spotify on macOS</p>
<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">
  <img src="docs/images/lyrics.png" width="656" alt="A floating lyric with words highlighted in green as they are sung and an English translation underneath">
</p>

Lyra floats the current line over your desktop. Words light up as you hear them when the lyrics include word timing. Otherwise, the display advances one line at a time. The second line shows a translation when available, or the next lyric so you can sing along.

Pause and the lyrics fade out. Seek and they follow. The last line stays visible through short breaks. During a longer intro or instrumental break, Lyra steps out of the way and shows three dots just before the vocals return.

## Get started

You'll need **macOS 14 or later** and the **Music or Spotify desktop app**. Web players aren't supported. Lyra uses Swift 6 and native macOS frameworks, with no third-party package dependencies. The app interface is in Simplified Chinese.

1. Install via Homebrew (recommended):

   ```bash
   brew install --cask mhaibaraai/tap/lyra
   ```

   Builds use an ad hoc signature and are not notarized by Apple. If macOS blocks the first launch, run `xattr -dr com.apple.quarantine "/Applications/Lyra.app"` or pass `--no-quarantine` when installing.

   Or build locally from source (requires Xcode or Command Line Tools with Swift 6):

   ```bash
   bash scripts/bundle.sh
   open build/Lyra.app
   ```

2. Play a song. When macOS asks, allow Lyra to read playback information from your player.
3. Click the music note in the menu bar. Use <kbd>⌘</kbd> + <kbd>,</kbd> for Settings (设置) and <kbd>⌘</kbd> + <kbd>Q</kbd> to quit.

> **Prefer local lyrics only?** Pause playback before opening Lyra. Under Settings → Library (设置 → 曲库), switch off every online source, then resume playback. All eight sources are enabled by default. [See what leaves your Mac](#privacy-and-storage).

## Make it fit your desktop

<table>
<tr>
<td width="17%" align="center"><img src="docs/images/vertical.png" width="92" alt="Vertical lyrics with upright Chinese characters and a rotated English translation"></td>
<td><img src="docs/images/appearance.png" width="740" alt="Appearance settings with a live preview alongside layout, alignment and font options"></td>
</tr>
</table>

- **Place the lyrics where you want them.** Turn off Lock Position (锁定位置), drag the lyrics, then lock them again to let clicks pass through. Lyra remembers horizontal and vertical positions separately for each display.
- **Choose how to read.** In Appearance (外观), adjust the direction, alignment, wrapping width, font and Chinese script. In vertical mode, Chinese and Korean stay upright while English words rotate clockwise. The second line can show a translation, the next lyric, switch automatically or stay off.
- **Match your wallpaper.** Preview six palettes or your own colors on light and dark backgrounds. Use a dark pill, follow the system appearance or remove the background and adjust the text shadow.
- **Keep controls nearby.** Under General (通用), hide lyrics in full screen or choose what happens on hover. If you hide the menu bar icon, hover over the lyrics to access the controls. When no lyrics are visible, reopen Lyra to reach Settings.

<p align="center">
  <a href="docs/images/general.png"><img src="docs/images/general.png" width="48%" alt="General settings for hover behavior, full screen, screenshots and displays"></a>
  <a href="docs/images/library.png"><img src="docs/images/library.png" width="48%" alt="Library settings with eight sources that can be reordered or switched off individually"></a>
</p>

These macOS window captures show Lyra running with sample lyrics in both orientations.

## Find the right version and timing

| What you hear | What to do |
| --- | --- |
| A cover or live version got matched instead | Open Search (搜索并选择歌词). Edit the title or artist, compare albums, timing and bilingual previews, then choose Use and Lock (使用并锁定). |
| You have a better file | Choose Import and Lock (导入并锁定歌词). Lyra saves a local copy of LRC, enhanced LRC, YRC, KRC or TTML files up to 2 MB. |
| You want automatic matching back | Choose Unlock and Fetch Again (解除锁定并重新获取). For an unlocked song, Fetch Again (重新获取歌词) skips the automatic cache. |
| One song is out of sync | Move that song's lyrics earlier (歌词提前) or later (歌词延后) in 0.1-second steps from the menu. |
| Every song is off after switching headphones | Under General → Audio Sync (通用 → 音频同步), adjust the output device in 10 ms steps. Positive values delay the lyrics, negative values advance them. This combines with the song offset. |
| Lyra keeps waiting for playback | Check System Settings → Privacy & Security → Automation. A new local ad hoc signature after a rebuild may require permission again. |

## How matching works

Lyra first checks your locked copy, then timed lyrics supplied by Music, then the automatic cache. A hit during normal playback avoids an online search. Music doesn't always expose the scrolling lyrics you see in its own app. For Spotify, Lyra can look up a track directly in the AMLL community catalog by Spotify ID.

When needed, Lyra queries enabled sources concurrently and compares metadata, timing, word synchronization and translations. Your source order breaks close ties. If a word-timed version lacks a Chinese translation, Lyra can align matching lines from another source and keep the original word timing. **Lyra does not generate translations.**

Lyra skips recognized podcasts, ads and instrumental tracks. Unmarked content may still be queried. Automatic matches containing only an instrumental notice are hidden.

## Privacy and storage

Lyra doesn't read player account details or browser sessions, and it sends no usage analytics. Online sources receive the information needed to look up a track. Changing sources stops the previous queries. Requests already sent cannot be recalled.

<details>
<summary>All eight sources, their hosts and the information sent</summary>

| Source | Hosts | Lookup information |
| --- | --- | --- |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | fastly.jsdelivr.net, cdn.jsdelivr.net, raw.githubusercontent.com, api.amll.dev | Spotify track ID, or a catalog download followed by a local match and a request for the selected file |
| Kugou | songsearch.kugou.com, krcs.kugou.com, lyrics.kugou.com | Title, artist, duration, track hash and lyric ID |
| NetEase Cloud Music | music.163.com | Title, artist and track ID |
| QQ Music | c.y.qq.com, shc.y.qq.com, i.y.qq.com | Title, artist and track ID |
| Kuwo | search.kuwo.cn, kuwo.cn, mlyric.kuwo.cn | Title, artist and track ID |
| LRCLIB | lrclib.net | Title, artist, album and duration |
| VIBE | apis.naver.com | Title, artist and track ID |
| PetitLyrics | p1.petitlyrics.com, p0.petitlyrics.com, on.petitlyrics.com | Title, artist, duration and lyric ID |

Third-party endpoints can change. In Library, switch individual sources off, drag to reorder them or restore the defaults.

</details>

- **Local data** lives in `~/Library/Application Support/Lyra/`. The `lyrics/` folder holds automatic downloads, locked copies and unmatched track records. The `recordings.json` index helps both players share lyrics and offsets when title, artist and edition tags match and durations differ by at most one second.
- **Clear Automatic Cache** removes automatic downloads only. It keeps imports, locked lyrics, offsets and unmatched records. Retry unmatched tracks in Library. The AMLL index is cached separately in the system caches directory.
- **Hide During Screenshots** is on by default. Lyra asks macOS to exclude lyrics and hover controls and hides them when it detects the system screenshot tool. Third-party capture, recording and sharing tools may still include them. Turn off Show Lyrics (显示歌词) before sharing if you need to keep them out of view.

## Development and verification

```bash
swift test
swift build -c release
```

For a live sync check, enable lyrics and play a section with at least two timed lines in about 12 seconds. Run the command for your player and keep playback running during the check.

```bash
bash scripts/check-live.sh com.apple.Music
bash scripts/check-live.sh com.spotify.client
```

## Checks and releases

On pull requests, pushes to `main` and manual runs, the [Lyra workflow](.github/workflows/ci.yml) checks Swift formatting, scripts and app metadata, runs offline tests and builds a universal archive for Apple silicon and Intel. Run both live player checks locally.

From a clean `main` working tree, run the all-in-one release script to bump [Info.plist](Resources/Info.plist), update `CHANGELOG.md`, run checks and local packaging, commit, tag and push:

```bash
bash scripts/release.sh                 # Interactive version prompt
bash scripts/release.sh patch           # Bump patch (also supports minor / major / current / X.Y.Z)
bash scripts/release.sh 0.1.0 --dry-run # Dry run without modifying git history or pushing
```

Once a `vMAJOR.MINOR.PATCH` tag is pushed, GitHub Actions verifies the build, publishes the GitHub Release with notes from `CHANGELOG.md`, and updates `Casks/lyra.rb` in `mhaibaraai/homebrew-tap` when `HOMEBREW_TAP_TOKEN` is configured. Builds use an ad hoc signature and have not been notarized by Apple.
