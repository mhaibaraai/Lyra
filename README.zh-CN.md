<div align="center">

<img src="docs/images/app-icon.png" width="96" alt="Lyra 图标">

# Lyra

**为 Apple Music 与 Spotify 打造的 macOS 原生桌面歌词与迷你歌词卡片**

[English](README.md) · **简体中文**

[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://github.com/mhaibaraai/Lyra)
[![Universal](https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-6366F1)](https://github.com/mhaibaraai/Lyra/releases)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![CI](https://img.shields.io/github/actions/workflow/status/mhaibaraai/Lyra/ci.yml?label=CI)](https://github.com/mhaibaraai/Lyra/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/mhaibaraai/Lyra?color=38BDF8)](https://github.com/mhaibaraai/Lyra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-34D399.svg)](LICENSE)

</div>

<p align="center">
  <img src="docs/images/overlay-horizontal.png" width="540" alt="Lyra 横排桌面歌词：逐字卡拉 OK 扫光与中英双语对照">
</p>
<p align="center">
  <sub>逐字卡拉 OK · 真·竖排 CJK · 自适应迷你歌词卡片 · 9 源并发补译 · 纯 Swift 6 与 AppKit 原生构建</sub>
</p>

---

## 核心特性

- **逐字卡拉 OK 与智能双行** — 原生逐字平滑点亮，无逐字时间轴时自然回退至逐句同步；第二行支持「自动 / 下一句 / 译文 / 单行」，暂停时柔和定格当前句，长前奏或间奏以三枚渐进圆点轻声提示。
- **独立迷你歌词卡片（<kbd>⌘L</kbd>）** — 与桌面悬浮歌词独立共存。拉动窗口尺寸即可在三种形态间无缝切换：1:1 纯净专辑封面（悬停浮现播控与进度条）、宽屏左右分栏、竖屏上下侧栏，支持点击任意歌词行跳转进度。
- **真·竖排 CJK 排版** — 中日韩汉字直立、英文顺时针旋转；内置简繁转换（自动跳过日文假名行）；锁定后鼠标穿透，并按显示器分别记忆横竖排坐标。
- **9 源并发匹配与跨源补译** — 开箱并发检索 8 个免登录来源（AMLL 社区曲库、酷狗、网易云、QQ 音乐、酷我、LRCLIB、VIBE 与 PetitLyrics），并可选接入 Apple Music 官方订阅源（默认关闭）补齐独占现场与新歌。当逐字版缺少译文时，自动跨源对齐借用人工译文并保留原始逐字时间（**不做机器翻译**）。
- **精准同步与跨端共享** — 单曲偏移（`±0.1s`）与按音频输出设备延时校准（`±10ms`）自动叠加；本地录音索引让 Apple Music 与 Spotify 共享同一首歌的歌词和偏移。
- **克制的原生体验** — 基于 Swift 6、AppKit、SwiftUI、CoreAnimation 与 Sparkle 2 构建，原生双语界面、3 种底框、6 套配色 + 自定义取色、悬停控制条，默认开启全屏与截图自动隐藏。

---

## 界面一览

### 迷你歌词卡片 — 三种自适应布局

自由拖拽窗口宽高，界面会在以下三种推荐布局间自动适配：

<p align="center">
  <img src="docs/images/mini-card-horizontal.png" width="640" alt="Lyra 迷你歌词卡片宽屏左右分栏推荐布局：左侧专辑封面，右侧磨砂玻璃滚动双语逐字歌词">
  <br>
  <sub><b>宽屏左右分栏（推荐）</b> — 拉宽窗口，左侧呈现专辑封面，右侧流畅滚动双语逐字歌词</sub>
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/mini-card-cover.png" width="240" alt="Lyra 迷你歌词卡片 1:1 封面悬停态：显示渐进模糊、进度条、播控与顶部工具栏">
      <br><sub><b>1:1 紧凑封面</b> — 静息纯净展示封面；鼠标移入平滑浮现播控、进度条与顶部工具栏</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/mini-card-vertical.png" width="200" alt="Lyra 迷你歌词卡片竖屏上下分栏：上方专辑封面，下方滚动中文逐字歌词">
      <br><sub><b>竖屏上下侧栏</b> — 拉高窗口，适合停靠在编辑器或浏览器一侧作歌词伴侣</sub>
    </td>
  </tr>
</table>

### 真·竖排桌面歌词

<table>
  <tr>
    <td align="center" width="26%">
      <img src="docs/images/overlay-vertical.png" width="76" alt="Lyra 竖排中文逐字卡拉 OK 桌面歌词">
      <br><sub>竖排中文 · 逐字点亮</sub>
    </td>
    <td align="center" width="26%">
      <img src="docs/images/overlay-vertical-bilingual.png" width="76" alt="Lyra 竖排双语混排桌面歌词：英文顺时针旋转，中文译文直立">
      <br><sub>竖排双语混排</sub>
    </td>
    <td valign="middle" width="48%">
      <ul>
        <li><b>汉字直立、西文顺时针旋转</b>，贴合东亚竖排阅读直觉。</li>
        <li><b>多屏独立坐标记忆</b>，每块显示器分别保存横排与竖排停靠位置。</li>
        <li><b>即时简繁转换</b>，支持简体 / 繁体 / 原文切换且自动跳过日文假名行。</li>
      </ul>
    </td>
  </tr>
</table>

### 原生设置面板

<p align="center">
  <img src="docs/images/settings-appearance.png" width="680" alt="外观设置：左侧深浅壁纸实时预览，右侧调整方向、第二行、字体与配色">
  <br><sub><b>外观设置</b> — 左侧实时预览深浅背景效果，右侧调整排版、底框、字体与 6 套精选配色</sub>
</p>

<p align="center">
  <a href="docs/images/settings-general.png"><img src="docs/images/settings-general.png" width="48%" alt="通用设置：界面语言、迷你歌词卡片、悬停交互、显示器选择与音频同步"></a>
  <a href="docs/images/settings-library.png"><img src="docs/images/settings-library.png" width="48%" alt="曲库设置：9 个在线来源独立开关与拖拽排序"></a>
  <br><sub><b>左：</b>通用设置（语言、迷你卡片、悬停条、多屏与音频同步） · <b>右：</b>曲库设置（9 源独立开关、拖拽排序与可选 Apple Music 连接）</sub>
</p>

### 与同类工具的定位区别

| 项目 | 定位与特点 |
| --- | --- |
| **[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)** | 经典老牌应用（现由社区维护），支持多播放器、菜单栏歌词及小组件 / AI 翻译等扩展。 |
| **[Lyrimuse](https://github.com/Yudaotor/lyrimuse)** | 全能大而全方案，覆盖 25+ 播放器（含网页端）、16 源、灵动岛 / Touch Bar 与 Last.fm 统计。 |
| **Lyra** | 专注 Apple Music 与 Spotify 桌面端的轻巧 Swift 6 原生方案：逐字卡拉 OK、真·竖排 CJK、自适应迷你卡片、跨源人工补译与设备级延时校准开箱即用。 |

---

## 安装与上手

**运行要求**：**macOS 14（Sonoma）及以上**，以及 **Apple Music（「音乐」）** 或 **Spotify 桌面客户端**（不支持网页版）。

### Homebrew 安装（推荐）

```bash
brew install --cask mhaibaraai/tap/lyra
```

> [!NOTE]
> 当前构建为本机临时签名（未经 Apple 公证）。若首次打开被 Gatekeeper 拦截，可在安装时附加 `--no-quarantine`，或执行：
> ```bash
> xattr -dr com.apple.quarantine "/Applications/Lyra.app"
> ```

### 手动下载或源码构建

- **GitHub Releases**：前往 [最新发布页](https://github.com/mhaibaraai/Lyra/releases/latest) 下载 `Lyra-*-macOS-universal.zip`，解压后拖入 `/Applications`。
- **源码构建** *(需 Swift 6)*：
  ```bash
  git clone https://github.com/mhaibaraai/Lyra.git && cd Lyra
  bash scripts/bundle.sh && open build/Lyra.app
  ```

### 快速上手

1. 启动 Lyra 并在 Apple Music 或 Spotify 中播放歌曲，首次弹窗时允许**自动化**权限。
2. 点击顶部菜单栏音符图标（或悬停歌词控制条）即可微调时间、手动搜歌/导入、解锁拖动定位。
3. 快捷键（Lyra 在前台时）：<kbd>⌘</kbd>+<kbd>L</kbd> 迷你歌词卡片 · <kbd>⌘</kbd>+<kbd>,</kbd> 设置 · <kbd>⌘</kbd>+<kbd>Q</kbd> 退出。

应用内更新由 Sparkle 2 驱动（默认每天检查一次 GitHub 正式版，需手动确认才安装，Homebrew 安装同样支持）。

---

## 常见场景速查

| 场景 | 处理方式 |
| --- | --- |
| 匹配到翻唱、现场版或错误版本 | 打开**搜索并选择歌词…**（无精准命中或手动改词时会自动放宽版本与时长条件），对比双语预览与逐字标记后点击**使用并锁定**。 |
| Apple Music 独占现场或最新发行曲目 | 在**设置 → 曲库 → Apple Music 官方歌词（可选）**连接个人订阅账号，直接获取官方逐字歌词与译文。 |
| 使用本地精准歌词文件 | 选择**导入并锁定歌词…**，支持 `LRC`、增强 LRC、`YRC`、`KRC`、`TTML`（上限 2 MB）。 |
| 单首歌曲偏快或偏慢 | 在菜单使用**歌词提前 0.1 秒** / **延后 0.1 秒**或一键**重置时间偏移**。 |
| 蓝牙耳机整体不同步 | 前往**设置 → 通用 → 音频同步**按当前输出设备微调（步长 `10ms`，与单曲偏移自动叠加）。 |
| 纯离线 / 本地模式 | 先暂停播放，在**设置 → 曲库**关闭全部在线来源，并在**设置 → 通用**关闭自动检查更新。 |
| 一直显示「等待播放」 | 检查**系统设置 → 隐私与安全性 → 自动化**授权（本地重新构建后可能需重新授权）。 |

---

## 来源、隐私与本地存储

Lyra **不读取**本机播放器账号与 Safari / Chrome 浏览器登录态，**不上报**任何遥测数据。查找顺序为：**手动锁定 / 本地导入** → **Apple Music 内嵌同步歌词** → **本地自动缓存** → **9 源并发查询**（默认开启 8 个免登录源，外加 1 个默认关闭的可选 Apple Music 官方源；命中本地即不联网）。

- **可选 Apple Music 来源**：默认关闭。仅当您主动通过应用内独立临时窗口登录（获取凭据后立即清理临时网页数据）或手动粘贴 `media-user-token` 时启用；凭据仅保存于 macOS 系统钥匙串、仅发往 `amp-api.music.apple.com`，断开连接时立即清除。
- **本地数据**：存放于 `~/Library/Application Support/Lyra/`（`lyrics/` 存缓存与锁定副本，`recordings.json` 供时长差 ≤ 1 秒的同版本曲目跨播放器共享）。清理自动缓存会保留手动锁定与时间偏移。
- **专辑封面**：仅在打开迷你卡片时按需读取——Apple Music 直读本地内嵌封面；Spotify 在至少开启一个在线源时从官方图片 CDN（`scdn.co`、`spotifycdn.com`）拉取至受限内存缓存（无 Cookie、不落盘）。
- **截图时隐藏**：默认开启，请求系统排除捕获并在检测到系统截图工具时暂时隐藏桌面歌词与迷你卡片。

<details>
<summary>展开查看全部 9 个在线来源、请求域名与发送字段</summary>

| 来源 | 特色能力 | 请求域名 | 发送信息 |
| --- | --- | --- | --- |
| Apple Music *(可选，默认关闭)* | 官方逐字 · 双语译文 | `music.apple.com`、`amp-api.music.apple.com` | 歌名、歌手、区服、曲目 ID 与系统钥匙串凭据 |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | 精校逐字 · 译文 | `fastly.jsdelivr.net`、`cdn.jsdelivr.net`、`raw.githubusercontent.com`、`api.amll.dev` | Spotify ID，或本机匹配索引后拉取歌词 |
| 酷狗音乐 | KRC 逐字 · 译文 | `songsearch.kugou.com`、`krcs.kugou.com`、`lyrics.kugou.com` | 歌名、歌手、时长、曲目哈希与歌词 ID |
| 网易云音乐 | YRC 逐字 · 译文 | `music.163.com` | 歌名、歌手与曲目 ID |
| QQ 音乐 | QRC 逐字 · 译文 | `c.y.qq.com`、`shc.y.qq.com`、`i.y.qq.com` | 歌名、歌手与曲目 ID |
| 酷我音乐 | LRCX 逐字 · 译文 | `search.kuwo.cn`、`kuwo.cn`、`mlyric.kuwo.cn` | 歌名、歌手与曲目 ID |
| LRCLIB | 欧美同步补全 | `lrclib.net` | 歌名、歌手、专辑与时长 |
| VIBE | 韩语同步专补 | `apis.naver.com` | 歌名、歌手与曲目 ID |
| PetitLyrics | 日语逐字 · 同步专补 | `p1.petitlyrics.com`、`p0.petitlyrics.com`、`on.petitlyrics.com` | 歌名、歌手、时长与歌词 ID |

</details>

---

## 本地开发

```bash
swift test                                        # 运行 Swift 单元测试
python3 -B -m unittest discover -s scripts        # 运行脚本单元测试
bash scripts/bundle.sh                            # 打包通用 .app（arm64 + x86_64）
bash scripts/check-live.sh com.apple.Music        # 实机播放校验（Spotify 用 com.spotify.client）
```

<details>
<summary>发版流程</summary>

在干净的 `main` 分支执行 `bash scripts/release.sh [patch|minor|major|X.Y.Z]`（支持 `--dry-run` 演练）。推送标签后，GitHub Actions 会自动对通用安装包和 Sparkle `appcast.xml` 进行 EdDSA 签名、发布 GitHub Release，并在已配置时同步更新 Homebrew Tap。

</details>

---

## 协议与免责声明

本项目基于 [MIT 协议](LICENSE) 开源。所有歌词内容版权均归原作者及相关版权方所有，Lyra 仅用于个人学习与桌面歌词展示。
