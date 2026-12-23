<div align="center">

<img src="docs/images/app-icon.png" width="112" alt="Lyra 图标">

# Lyra

**为 Apple Music 与 Spotify 打造的 macOS 原生桌面歌词**

**简体中文** · [English](README.en.md)

[![Platform](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://github.com/mhaibaraai/Lyra)
[![Architecture](https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-6366F1)](https://github.com/mhaibaraai/Lyra/releases)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![CI](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml/badge.svg)](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/mhaibaraai/Lyra?color=38BDF8)](https://github.com/mhaibaraai/Lyra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-34D399.svg)](LICENSE)

</div>

<p align="center">
  <img src="docs/images/lyrics.png" width="660" alt="Lyra 横排桌面歌词：已唱部分逐字点亮，下方显示英文译文">
</p>

<p align="center">
  <sub>使用 Swift 6 与 macOS 原生框架构建 · 逐字卡拉 OK · 横竖排双模式 · 8 源并发匹配与跨源译文对齐</sub>
</p>

播放音乐时，Lyra 将当前歌词轻盈地悬浮在桌面上：支持逐字时间轴时随人声平滑点亮，仅含行级时间时逐句切换；第二行自动优先展示译文，无译文时提前预告下一句。暂停时保留当前句并停止动画、轻微降低不透明度，无歌词与未播放时同样保持简洁状态提示；拖动进度即重对齐；短暂停顿保留上一句，遇到长前奏或间奏则自动隐去，开唱前以三枚渐进圆点轻声提示。

---

## 核心特色

- **原生界面与双语支持**：完全基于 Swift 6、AppKit、SwiftUI 与 CoreAnimation 编写，使用 Sparkle 2 管理软件更新；提供 Apple Silicon + Intel 通用二进制，原生支持简体中文与英文界面（默认跟随系统语言，也可在「设置 → 通用」即时切换）。
- **逐字点亮与智能双行**：原生渲染卡拉 OK 逐字进度；第二行可在「自动 / 下一句 / 译文 / 单行」间切换，外语歌曲优先双语对照，中文歌曲顺滑预告下句。
- **横排与真·竖排排版**：自由拖拽定位、锁定后鼠标穿透，每块显示器独立记忆横排与竖排坐标。竖排模式下中日韩汉字直立、英文单词顺时针旋转；内置简繁转换（自动跳过日文假名行）。
- **独立迷你歌词卡片**：可从菜单栏呼出，Lyra 在前台时也可按 <kbd>⌘</kbd> + <kbd>L</kbd> 切换，与桌面悬浮歌词独立共存。静息态下纯净呈现 1:1 专辑封面，鼠标移入封面后平滑浮现播控、可拖动进度条与工具栏；自由拉高或拉宽窗口时自动展开多行滚动双语歌词，支持点击任意歌词行跳转进度。
- **8 源并发匹配与跨源补译**：内置 AMLL 社区曲库、酷狗、网易云、QQ 音乐、酷我、LRCLIB、VIBE 与 PetitLyrics，并发查询并综合时间轴精度、逐字进度与译文质量择优。若逐字版缺少中文译文，自动对齐另一来源原文并借用译文，保留原始逐字时间（**不做机器翻译**）。
- **精准同步与设备级延时**：支持单曲 `±0.1 秒` 快捷微调，也支持按音频输出设备 `±10 毫秒` 独立校准（切换蓝牙耳机与扬声器无需反复调偏移），两者自动叠加。
- **跨播放器共享与本地锁定**：通过录音指纹索引让 Apple Music 与 Spotify 共享同一首歌的歌词与偏移；支持手动搜索双语预览并锁定，或导入本地 LRC / 增强 LRC / YRC / KRC / TTML 文件（上限 2 MB）。
- **克制的桌面礼仪**：默认开启全屏自动隐藏与截图自动隐藏；支持深色胶囊、跟随系统外观或无底框文字阴影三种样式，6 套精选配色 + 自定义取色；鼠标移入可选「显示控制条 / 淡出避让 / 无操作」，隐藏菜单栏图标后仍可通过悬停控制条直达全部操作。

### 与 LyricsX、Lyrimuse 的定位区别

如果你在挑选 macOS 桌面歌词应用，可以按使用习惯快速区分：

| 项目 | 定位与强项 |
| --- | --- |
| **[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)** | 经典老牌应用（现由社区分支维护），功能扎实，支持多播放器、菜单栏歌词与桌面小组件/AI 翻译等扩展。 |
| **[Lyrimuse](https://github.com/Yudaotor/lyrimuse)** | 大而全的全能型方案，覆盖 25+ 播放器（含网页端）、16 源、五种展示形态（歌词窗口、灵动岛胶囊、Touch Bar 等）及 Last.fm 统计。 |
| **Lyra** | **轻巧、克制的纯原生悬浮歌词**：Swift 6，专注 Apple Music 与 Spotify 桌面端，把逐字卡拉 OK、**真·竖排 CJK 排版**、8 源跨源补译（非机翻）、按音频输出设备微调延时与全屏/截图自动避让做到开箱即用。 |

---

## 界面一览

### 实机运行：横排与竖排桌面歌词

<table>
  <tr>
    <td align="center" width="66%">
      <img src="docs/images/lyrics_live.png" width="460" alt="Lyra 实机运行：Apple Music 横排双语歌词（晴空蔚蓝）">
      <br><sub>横排双语：晴空蔚蓝配色 + 中英译文对齐（Apple Music 实拍）</sub>
    </td>
    <td align="center" width="17%">
      <img src="docs/images/vertical_live.png" width="68" alt="Lyra 竖排逐字点亮歌词（星云紫罗兰）">
      <br><sub>竖排逐字</sub>
    </td>
    <td align="center" width="17%">
      <img src="docs/images/vertical.png" width="68" alt="Lyra 竖排双语歌词：中文直立，英文译文顺时针旋转">
      <br><sub>竖排双语混排</sub>
    </td>
  </tr>
</table>

### 设置面板：实时预览与精细控制

<p align="center">
  <img src="docs/images/appearance.png" width="720" alt="外观设置：左侧深浅背景实时预览，右侧调整方向、第二行、对齐、字体与配色">
</p>
<p align="center">
  <sub>外观设置：左侧即时预览横/竖排与深浅壁纸效果，右侧调整排版、背景、字体、字重与 6 套配色</sub>
</p>

<p align="center">
  <a href="docs/images/general.png"><img src="docs/images/general.png" width="48%" alt="通用设置：交互行为、全屏隐藏、截图隐藏、显示器选择与音频设备同步"></a>
  <a href="docs/images/library.png"><img src="docs/images/library.png" width="48%" alt="曲库设置：8 个在线来源独立开关与拖拽排序"></a>
</p>
<p align="center">
  <sub>左：通用设置（交互、全屏/截图隐藏、多屏与音频同步） · 右：曲库设置（8 个在线源独立开关与拖拽排序）</sub>
</p>

---

## 安装与上手

**运行要求**：**macOS 14（Sonoma）或更高版本**，以及 **Apple Music（「音乐」）** 或 **Spotify 桌面客户端**（不支持网页播放器）。

### 方式一：Homebrew 安装（推荐）

```bash
brew install --cask mhaibaraai/tap/lyra
```

> [!NOTE]
> 当前构建使用本机临时签名（ad hoc），未经过 Apple 公证。如首次打开被系统拦截，可运行：
> ```bash
> xattr -dr com.apple.quarantine "/Applications/Lyra.app"
> ```
> 或在安装时直接附加 `--no-quarantine` 参数。

### 方式二：从 GitHub Releases 手动下载

1. 前往 [Releases 页面](https://github.com/mhaibaraai/Lyra/releases/latest) 下载 `Lyra-*-macOS-universal.zip`（同时支持 Apple Silicon 与 Intel）。
2. 解压后将 `Lyra.app` 拖入 `/Applications`。
3. 首次启动前如遇 Gatekeeper 提示，运行 `xattr -dr com.apple.quarantine "/Applications/Lyra.app"` 放行即可。

### 方式三：从源码本地构建

需要安装包含 Swift 6 的 Xcode 或 Command Line Tools：

```bash
git clone https://github.com/mhaibaraai/Lyra.git
cd Lyra
bash scripts/bundle.sh
open build/Lyra.app
```

### 首次使用

1. 启动 Lyra 后，在 Apple Music 或 Spotify 桌面端播放任意歌曲。首次读取播放信息时，请在系统弹窗中允许自动化权限。
2. 点击顶部菜单栏的音符图标打开菜单：按 <kbd>⌘</kbd> + <kbd>,</kbd> 打开设置，按 <kbd>⌘</kbd> + <kbd>Q</kbd> 退出。
3. 需要调整位置时，在菜单中取消「锁定位置」，拖动歌词到屏幕理想区域后再重新锁定即可恢复鼠标穿透。

### 软件更新

在菜单栏选择「检查更新…」，或在「设置 → 通用 → 软件更新」中管理更新选项。Lyra 默认每天向 GitHub 检查一次正式版（仅核对版本，不发送任何播放或个人数据），「自动下载并在退出时安装」默认关闭，需要确认后才安装。通过 Homebrew 安装的用户同样支持应用内更新；不含更新入口的旧版本手动升级一次即可接入。

> [!TIP]
> **想离线使用歌词和封面？** 先暂停播放器再打开 Lyra，进入「设置 → 曲库」关闭全部在线来源，并在「设置 → 通用 → 软件更新」关闭自动检查更新。关闭全部在线来源也会停止下载 Spotify 封面，Apple Music 本地封面仍可使用。默认开启全部 8 个在线来源，详见 [隐私与本地存储](#隐私与本地存储)。

---

## 常见场景速查

| 遇到的情况 | 操作方式 |
| --- | --- |
| 匹配到翻唱、现场版或错误版本 | 打开「搜索并选择歌词」，可修改歌名或歌手，对比专辑名、逐字标记与双语预览后点击「使用并锁定」。 |
| 本地已有更精准的歌词文件 | 选择「导入并锁定歌词」，支持 LRC、增强 LRC、YRC、KRC 与 TTML（单文件上限 2 MB），Lyra 会保存本地副本。 |
| 想恢复自动匹配或跳过旧缓存 | 已锁定歌曲点「解除锁定并重新获取」；未锁定歌曲点「重新获取歌词」将跳过自动缓存重新联网查询。 |
| 单首歌曲歌词偏快或偏慢 | 在菜单中使用「歌词提前 0.1 秒」或「歌词延后 0.1 秒」，随时可一键「重置时间偏移」。 |
| 换用蓝牙耳机后所有歌都不同步 | 进入「设置 → 通用 → 音频同步」按当前输出设备微调（步长 10 ms，正值延后、负值提前），自动与单曲偏移叠加。 |
| 一直显示「等待播放」 | 检查「系统设置 → 隐私与安全性 → 自动化」中是否允许 Lyra 控制音乐或 Spotify；本地重新构建后临时签名变化可能触发重新授权。 |

---

## 歌词匹配机制

Lyra 按以下优先级查找歌词，普通播放命中本地后不再发起网络请求：

1. **手动锁定 / 本地导入副本**（最高优先级）
2. **Apple Music 内嵌同步歌词**（注：Apple Music 界面中可见的滚动歌词并非全部对外部应用开放）
3. **本地自动缓存**（跨播放器共享）
4. **8 源并发在线查询**（Spotify 曲目支持凭 Spotify ID 直接检索 AMLL 社区曲库）

联网查询时，Lyra 会综合曲目元数据匹配度、时间轴完整度、逐字同步能力与译文质量自动打分；质量相近时按「曲库」中的列表顺序择优。对播放器已明确标记为播客、广告或纯音乐的曲目会自动跳过，仅含纯音乐提示的自动匹配结果也不会打扰桌面。

---

## 隐私与本地存储

Lyra **不读取**播放器账号与浏览器登录态，**不上报**任何使用统计或遥测数据。仅在需要联网检索歌词时，向已开启的歌词来源发送查询所需的最少曲目信息；修改来源设置会立即取消未完成的旧请求。

<details>
<summary>展开查看全部 8 个在线来源、请求域名与发送内容</summary>

| 来源 | 特色能力 | 请求域名 | 发送信息 |
| --- | --- | --- | --- |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | 精校逐字 · 译文 | `fastly.jsdelivr.net`、`cdn.jsdelivr.net`、`raw.githubusercontent.com`、`api.amll.dev` | Spotify 曲目 ID，或下载索引在本机匹配后拉取对应歌词文件 |
| 酷狗音乐 | KRC 逐字 · 译文 | `songsearch.kugou.com`、`krcs.kugou.com`、`lyrics.kugou.com` | 歌名、歌手、时长、曲目哈希与歌词 ID |
| 网易云音乐 | YRC 逐字 · 译文 | `music.163.com` | 歌名、歌手与曲目 ID |
| QQ 音乐 | QRC 逐字 · 译文 | `c.y.qq.com`、`shc.y.qq.com`、`i.y.qq.com` | 歌名、歌手与曲目 ID |
| 酷我音乐 | LRCX 逐字 · 译文 | `search.kuwo.cn`、`kuwo.cn`、`mlyric.kuwo.cn` | 歌名、歌手与曲目 ID |
| LRCLIB | 欧美同步补全 | `lrclib.net` | 歌名、歌手、专辑与时长 |
| VIBE | 韩语同步专补 | `apis.naver.com` | 歌名、歌手与曲目 ID |
| PetitLyrics | 日语逐字 · 同步专补 | `p1.petitlyrics.com`、`p0.petitlyrics.com`、`on.petitlyrics.com` | 歌名、歌手、时长与歌词 ID |

第三方接口可能随平台策略调整而变化；你可以在「设置 → 曲库」中随时单独开关、拖拽排序或恢复默认。

</details>

- **本地目录**：所有本地数据存放于 `~/Library/Application Support/Lyra/`。`lyrics/` 保存自动缓存、锁定副本与待匹配记录；`recordings.json` 记录录音特征，使歌名、歌手、版本标记一致且时长相差 ≤ 1 秒的曲目在 Apple Music 与 Spotify 间共用歌词和偏移。
- **清理自动缓存**：仅删除自动下载的缓存文件，保留你的手动锁定、导入副本、时间偏移与待匹配列表；AMLL 索引另存于系统缓存目录。
- **迷你歌词卡片与专辑封面**：仅在打开迷你歌词卡片窗口时读取当前曲目封面。Apple Music 直接从本机读取内嵌封面数据，不发起网络请求；至少启用一个在线歌词来源时，Spotify 会通过官方图片 CDN（`scdn.co`、`spotifycdn.com`）按需拉取封面图并仅保留在内存缓存中（不落盘、无 Cookie），关闭卡片后不再拉取。
- **截图时隐藏**：默认开启。Lyra 会请求系统排除歌词窗口。检测到系统截图工具时，桌面歌词和迷你卡片会暂时隐藏，截图结束后恢复。第三方截图、录屏或投屏工具仍可能捕获窗口；如须确保绝不入镜，请先关闭「显示歌词」与「迷你歌词卡片」。

---

## 开发与发版

```bash
# 运行全部离线单元测试
swift test
python3 -B -m unittest discover -s scripts

# 构建 Release 版本
swift build -c release

# 打包通用 .app（Apple Silicon + Intel）
bash scripts/bundle.sh
```

**实机播放校验**：开启歌词显示并播放含同步歌词的曲目片段（约 12 秒内至少出现两行歌词），保持播放并按当前播放器执行：

```bash
bash scripts/check-live.sh com.apple.Music
bash scripts/check-live.sh com.spotify.client
```

**CI 与一键发版**：每次 PR、推送 `main` 或手动触发 [CI 工作流](.github/workflows/ci.yml) 时，GitHub Actions 会自动检查 `swift format`、脚本语法与 `Info.plist`，运行离线测试并产出通用安装包。发版时在干净的 `main` 分支运行：

```bash
bash scripts/release.sh                 # 交互式选择版本号并发布
bash scripts/release.sh patch           # 修订号 +1（支持 minor / major / current / X.Y.Z）
bash scripts/release.sh 0.1.0 --dry-run # 本地演练，不提交也不推送
```

推送 `vX.Y.Z` 标签后，GitHub Actions 会校验上一版更新清单、使用仓库 Secret `SPARKLE_PRIVATE_KEY`（与 `Info.plist` 中的 `SUPublicEDKey` 配对）对安装包与 `appcast.xml` 进行 EdDSA 签名并核验，再发布 GitHub Release；若已配置 `HOMEBREW_TAP_TOKEN`，还会自动更新 `mhaibaraai/homebrew-tap` 中的 `Casks/lyra.rb`。已发布的版本资产不应覆盖，如需修正请递增版本号和构建号重新发版。

---

## 免责声明

所有歌词内容的版权均归其原作者及相关版权方所有，Lyra 仅作为个人学习与桌面歌词展示工具使用。
