# LenoMusic Native macOS (SwiftUI + AppKit + AVFoundation)

基于 [LenoMusic](https://github.com/cheng8214/LenoMusic) v0.2.14 实现的纯原生 macOS 客户端，保留原版全部音源、加密签名、下载管理、边下边播与歌词功能，并提供更贴合 macOS 的原生界面与系统集成体验。

## 特性

- **五音源聚合搜索**：酷我 / 网易云 / 酷狗 / QQ音乐 / 音乐库（两阶段并发搜索与无损探测，已同步 `jfjt` 真 FLAC 无损、QQ 直链聚合、酷狗 HYW 兜底、`QIMEI36` 修复及落月 V2 兜底）
- **原生下载管理**：1 MB `Range` 分片断点续传、`@` 临时文件前缀防误播、防截断校验、1–16 路并行、暂停/继续/取消、任务 / 历史 / 已下载三页签
- **播放与歌词**：底部旋转唱片播放条、边下边播、内置歌词浮层、原生毛玻璃置顶**桌面悬浮歌词**（逐字高亮、双击歌词行跳转、±0.5s 偏移）
- **封面与标签内嵌**：同名 `.jpg` 封面下载、纯 Swift MP3 ID3v2.3 / FLAC `VORBIS_COMMENT` + `PICTURE` 内嵌
- **macOS 原生集成**：菜单栏托盘图标（`NSStatusItem`）、关闭窗口最小化到托盘、Finder 定位、原生文件选择器、Tab 分页设置（下载 / 界面 / 缓存）、标题栏版本号与自动更新提示及常用快捷键（`⌘,`、`⌘D`、`⌘⇧L`、`⌘Space`、`⌘←/→`）
- **零外部运行时依赖**：仅需系统框架，产物约 2.5 MB，自绘矢量应用图标

## 环境要求

- macOS 13.0+（Apple Silicon `arm64` / Intel `x86_64`）
- Xcode Command Line Tools（`xcode-select --install`）

## 构建运行

```bash
cd macos-swiftui
./build_app.sh
open LenoMusic.app
```

也可直接将生成的 `LenoMusic.app` 拖入「应用程序」文件夹使用（本机 ad-hoc 签名，未公证）。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘,` | 打开设置 |
| `⌘D` | 打开下载管理 |
| `⌘⇧L` | 切换桌面悬浮歌词 |
| `⌘Space` | 播放 / 暂停 |
| `⌘←` / `⌘→` | 上一曲 / 下一曲 |

## 说明

- 默认下载目录：`~/Music/LenoMusic`（可在界面中修改）
- 配置与历史：`~/Library/Application Support/LenoMusicDl/`
- 本机原生 `AVFoundation` 支持 `flac` / `mp3` / `m4a` / `wav`（不支持 `.ogg`）
- 本目录独立于 `macos/`（原版 LenoLang 构建方案），互不覆盖、互不冲突。
- 许可：Apache-2.0（与原项目保持一致）。
