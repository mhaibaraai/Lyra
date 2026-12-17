<h1 align="center">Lyra</h1>

<p align="center">给 Apple Music 和 Spotify 的 macOS 桌面歌词</p>
<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

<p align="center">
  <img src="docs/images/lyrics.png" width="656" alt="Lyra 横排歌词，已唱部分逐字变为青绿色，下方显示英文译文">
</p>

播放音乐时，Lyra 把正在唱的那一句放在桌面上。歌词有逐字时间就跟着人声点亮，只有行级时间就逐句切换。第二行优先显示译文，没有译文时提前显示下一句。

暂停时歌词淡出，拖动进度后重新对齐。两句之间短暂停顿时保留上一句，遇到长前奏或间奏则暂时隐藏，开唱前用三个圆点提示。

## 开始使用

需要 **macOS 14 或更高版本**，以及「音乐」或 Spotify **桌面客户端**。不支持网页播放器。Lyra 使用 Swift 6 和 macOS 原生框架，无第三方包依赖。

1. 使用 Homebrew 安装（推荐）：

   ```bash
   brew install --cask mhaibaraai/tap/lyra
   ```

   当前构建仅使用本机临时签名，未经过 Apple 公证。如首次打开被系统拦截，可运行 `xattr -dr com.apple.quarantine "/Applications/Lyra.app"`，或安装时加上 `--no-quarantine`。

   也可以从源码本地构建（需带 Swift 6 的 Xcode 或命令行工具）：

   ```bash
   bash scripts/bundle.sh
   open build/Lyra.app
   ```

2. 播放一首歌。首次访问播放器时，在系统弹窗中允许 Lyra 读取播放信息。
3. 点菜单栏的音符打开菜单。按 <kbd>⌘</kbd> + <kbd>,</kbd> 进入设置，按 <kbd>⌘</kbd> + <kbd>Q</kbd> 退出。

> **只想使用本地歌词？** 先暂停播放器，打开 Lyra，在「设置 → 曲库」关闭全部在线来源，再播放歌曲。默认开启全部 8 个在线来源。[查看联网与本地存储说明](#隐私与存储)

## 放在桌面上

<table>
<tr>
<td width="17%" align="center"><img src="docs/images/vertical.png" width="92" alt="竖排歌词，中文直立，英文译文顺时针旋转"></td>
<td><img src="docs/images/appearance.png" width="740" alt="外观设置，左侧实时预览，右侧调整方向、第二行、对齐和字体"></td>
</tr>
</table>

- **把歌词拖到屏幕边缘。** 取消「锁定位置」，拖到合适的位置后重新锁定，鼠标就能穿透歌词。每块屏幕分别记住横排和竖排的位置。
- **换一种读法。** 在「外观」调整方向、对齐、换行宽度、字体和中文简繁。竖排时中文和韩文直立，英文单词顺时针旋转。第二行可选自动、下一句、译文或关闭。
- **适应不同壁纸。** 在深浅背景上预览 6 套配色或自定义颜色。可用深色胶囊、跟随系统外观，也可去掉底框并调整文字阴影。
- **减少遮挡。** 在「通用」设置全屏隐藏、鼠标移入时淡出或显示控制条。隐藏菜单栏图标后，移入歌词仍可打开菜单。没有歌词可点时，重新打开 Lyra 即可进入设置。

<p align="center">
  <a href="docs/images/general.png"><img src="docs/images/general.png" width="48%" alt="通用设置，包括交互、全屏隐藏、截图和显示器选择"></a>
  <a href="docs/images/library.png"><img src="docs/images/library.png" width="48%" alt="曲库设置，八个来源可分别开关和拖动排序"></a>
</p>

截图来自 macOS 系统截窗。横竖排使用同一段示例歌词，应用界面为简体中文。

## 选对版本，对准时间

| 遇到的情况 | 操作 |
| --- | --- |
| 匹配到翻唱或现场版 | 点「搜索并选择歌词」，修改歌名或歌手，查看专辑、逐字标记和双语预览，选「使用并锁定」。 |
| 手里有更好的歌词 | 点「导入并锁定歌词」。支持 LRC、增强 LRC、YRC、KRC 和 TTML，文件上限 2 MB。Lyra 会保存本地副本。 |
| 想换回自动匹配 | 点「解除锁定并重新获取」。未锁定时，「重新获取歌词」会跳过自动缓存。 |
| 只有一首歌快了或慢了 | 用菜单里的「歌词提前」或「歌词延后」，每次调整 0.1 秒。 |
| 换耳机后每首歌都不同步 | 到「通用 → 音频同步」按设备微调，每步 10 毫秒。正值让歌词延后，负值让歌词提前，和单曲偏移叠加。 |
| 一直显示等待播放 | 检查「系统设置 → 隐私与安全性 → 自动化」中的播放器权限。重新构建后的本机临时签名可能触发再次授权。 |

## 歌词从哪里来

Lyra 依次检查手动锁定的副本、Apple Music 提供的同步歌词和自动缓存。普通播放命中后不再联网。Apple Music 里看得到的滚动歌词未必对其他应用开放。对于 Spotify，Lyra 可以用曲目编号直接查找 AMLL 社区歌词。

需要联网时，Lyra 并发查询已开启的来源，结合曲目信息、时间轴、逐字进度和译文质量选择版本。列表顺序用于质量相近时的选择。外语逐字歌词缺少中文译文时，会尝试对齐另一来源的原文并借用译文，保留原来的逐字时间。**Lyra 不生成机器翻译。**

播放器标明的播客、广告或纯音乐会跳过查询。没有明确标记时可能无法识别。仅含纯音乐提示的自动匹配结果不会显示。

## 隐私与存储

Lyra 不读取播放器账号或浏览器登录状态，不上报使用记录。在线曲库会收到查询所需的信息。修改来源设置会停止旧查询，已经发出的请求无法撤回。

<details>
<summary>查看 8 个在线来源、域名和发送内容</summary>

| 来源 | 请求域名 | 查询信息 |
| --- | --- | --- |
| [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) | fastly.jsdelivr.net、cdn.jsdelivr.net、raw.githubusercontent.com、api.amll.dev | Spotify 曲目编号，或下载目录在本机匹配后请求对应歌词文件 |
| 酷狗音乐 | songsearch.kugou.com、krcs.kugou.com、lyrics.kugou.com | 歌名、歌手、时长、曲目哈希和歌词编号 |
| 网易云音乐 | music.163.com | 歌名、歌手和曲目编号 |
| QQ 音乐 | c.y.qq.com、shc.y.qq.com、i.y.qq.com | 歌名、歌手和曲目编号 |
| 酷我音乐 | search.kuwo.cn、kuwo.cn、mlyric.kuwo.cn | 歌名、歌手和曲目编号 |
| LRCLIB | lrclib.net | 歌名、歌手、专辑和时长 |
| VIBE | apis.naver.com | 歌名、歌手和曲目编号 |
| PetitLyrics | p1.petitlyrics.com、p0.petitlyrics.com、on.petitlyrics.com | 歌名、歌手、时长和歌词编号 |

第三方接口可能随平台调整而变化。可以在「曲库」单独关闭来源、拖动排序或恢复默认设置。

</details>

- **本地数据**保存在 `~/Library/Application Support/Lyra/`。其中 `lyrics/` 存放自动缓存、锁定副本和待匹配记录，`recordings.json` 用于跨播放器识别同一录音。歌名、歌手和版本标记一致且时长相差不超过一秒时，可以共用歌词和偏移。
- **清理自动缓存**只移除自动下载的歌词，保留手动锁定、导入副本、偏移和待匹配记录。可在曲库中重新匹配缺失歌曲。AMLL 目录另存于系统缓存目录。
- **截图时隐藏**默认开启。Lyra 会请求系统排除歌词和控制条，并在检测到系统截图工具时隐藏。第三方截图、录屏或共享仍可能捕获歌词。需要确保不可见时，请先关闭「显示歌词」。

## 开发与验证

```bash
swift test
swift build -c release
```

实机检查时开启歌词显示，播放有同步歌词的歌曲，选择约 12 秒内至少出现两行歌词的片段。按当前播放器任选一条命令，检查期间保持播放。

```bash
bash scripts/check-live.sh com.apple.Music
bash scripts/check-live.sh com.spotify.client
```

## 检查与发版

每次合并请求、推送到 `main` 或手动运行 [Lyra 工作流](.github/workflows/ci.yml) 时，GitHub Actions 会校验 Swift 格式、脚本和应用配置，运行离线测试，再生成 Apple 芯片与 Intel 通用包。实机播放检查需在本地完成。

在 `main` 分支工作区干净的前提下，使用一键发版脚本完成版本号更新、`CHANGELOG.md` 生成、本地测试打包、提交和推送标签：

```bash
bash scripts/release.sh                 # 交互式选择版本并发布
bash scripts/release.sh patch           # 修订号 +1（也支持 minor / major / current / X.Y.Z）
bash scripts/release.sh 0.1.0 --dry-run # 仅本地演练，不修改提交历史也不推送
```

推送 `v主版本.次版本.修订号` 标签后，GitHub Actions 会完成云端验证打包、正式发布 GitHub Release，并在已配置 `HOMEBREW_TAP_TOKEN` 时自动更新 `mhaibaraai/homebrew-tap` 中的 `Casks/lyra.rb`。当前构建仅使用本机临时签名，未经过 Apple 公证。
