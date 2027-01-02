# LenoMusic — 音乐下载器

[Français](README.fr.md)

多音源的音乐搜索、**边下边播**与下载工具。Windows / Linux 都是**单文件**，双击即用，不需要安装运行时。

> ✨ **v0.2.17 已发布**：全新界面（封面墙 / 六套配色 / 悬浮导航 / 歌词页大封面）、封面自动补全与 AI 生成（默认关）、歌词逐字扫光与平滑滚动、音乐库打开即自动加载、项目官网（GitHub Pages）；音源包 0.3.4 新增**咪咕、汽水**（底层 LenoLang v0.5.6）。
>
> 🍎 macOS：本次未发布新的 Mac 包（macOS 构建由社区维护、本次无更新）；需要 Mac 版请下载上一版 [skywong-55/LenoMusic-for-Mac](https://github.com/skywong-55/LenoMusic-for-Mac)。

![LenoMusic 截图](docs/screenshot.png)

## 功能

- **多音源搜索**：酷我 / 网易云 / 酷狗 / QQ / 音乐库一起搜；可按歌名、歌手、专辑筛选
- **下载**：Range 分片 + 断点续传 + 暂停 / 继续 / 取消 + 多首并行；可只下歌词
- **播放**：内置播放条与歌词浮层（逐字 / 译文 / 纯文本都能放）；双击任意一行 = 从这一行起播，没下过的**边下边播**
- **下载管理**：下载窗口分「任务 / 历史 / 已下载」三页，右键可定位文件、复制文件名、删除、整理歌词
- **歌词**：双语 / 只要原文 / 只要译文；`.lrc` 不带逐字标签（跟唱用的逐字时间另存 `.lrcx`）
- **文件名**：歌名 - 歌手 / 歌手 - 歌名 可切换，已下载文件支持批量改名
- **导入歌单**：粘贴网易云 / QQ 音乐 / 酷狗公开歌单链接，或导入 CSV / M3U / M3U8 / TXT 清单；批量搜索 → 打分分档 → 手动确认 → 加入下载队列（窗口内可「下载模板…」）
- **音乐库**：扫描目录 → 查重（移到 `.recycle`）/ 音质升级 / 按目录与文件名模板整理迁移（只处理下载历史里能匹配到的文件，并同步更新下载记录）/ 歌词整理（给一个目录，逐首匹配并下载同名 `.lrc`；可仅预览、默认跳过已有、可选覆盖）
- **目录与命名模板**：平铺 / 按歌手 / 按歌手+专辑 / 按平台 / 按歌单，文件名模板可选并实时预览
- **封面**：搜索结果可在「封面墙 / 表格」间切换；平台没给封面时按歌名 + 歌手到其它音源找（对得上才用）；右键「换封面…」可选候选图、本地图片，或用自己填的生图接口（兼容 OpenAI `/images/generations`，默认不启用）生成一张
- **界面**：六套配色（墨色 / 雾蓝 / 松烟 / 暮粉 / 黛紫 / 经典蓝）× 浅色 / 深色，标题栏一键切换；字号三档（小 / 标准 / 大）；设置、关于、确认框都是窗口内浮层；打字即搜（600ms 防抖）、搜索结果可静默单曲下载
- **音源可独立更新 / 导入外部包**：音源实现以加密模块包（`.lenm`）随程序内嵌并支持自动更新；设置页可选「跟随最新」或固定版本，也可导入别人提供的外部 `sources.bin` 立即启用（暂停自动更新，随时可「恢复内置」）
- **安全**：可选开启 TLS 证书验证（默认保持原行为）；资源管理器定位/打开目录拒绝含引号或换行的路径

## 下载

到 [Releases](../../releases) 下载：

| 平台 | 文件 | 用法 |
| --- | --- | --- |
| Windows x64 | `LenoMusic.exe` | 双击运行 |
| Linux x64 | `LenoMusic-linux-x64` | `chmod +x LenoMusic-linux-x64` 后运行 |
| macOS（Intel / Apple Silicon） | `LenoMusic-Intel.dmg` / `LenoMusic-ARM.dmg`（社区原生版 v0.2.15.1-mac.1） | [skywong-55/LenoMusic-for-Mac](https://github.com/skywong-55/LenoMusic-for-Mac) |

单文件内嵌图标、原生库和资源，首次运行解包到用户缓存目录。

## 从源码运行

Intel 和 Apple Silicon Mac（macOS 15 及以上）可双击 `macos/build.command` 构建本机架构的 `LenoMusic.app`，详见 [macOS 构建说明](macos/README.md)。

社区维护的原生 macOS 客户端（Intel + Apple Silicon，Release `v0.2.10-mac.1`）与源码、构建脚本见 [skywong-55/LenoMusic-for-Mac](https://github.com/skywong-55/LenoMusic-for-Mac)。

需要 [LenoLang](https://github.com/cheng8214/LenoLang) 的运行时与 `leno_module/`（LenoSDL3、LenoWeb、LenoMusic 等）；Leno 官网 <https://s4.v100.vip:19416/>（下载页 <https://s4.v100.vip:19416/download.html>）。

```bat
:: GUI
leno.exe musicdl_gui.leno

:: CLI
leno.exe musicdl.leno 周杰伦 晴天
```

CLI 其它用法：`-n 3` 下前三首、`-s` 只搜索、`-o D:\Music` 指定目录、`--lyric-only` 只下歌词、`--help` 看全部。

## 打包

```bat
leno.exe -p --onefile musicdl_gui.leno
```

产物在 `dist/`：Windows 是一个 `.exe`，Linux 是单文件（另附桌面图标与入口）。

### Linux 桌面集成

Linux 上图标不内嵌在可执行文件里（ELF 没有"内嵌图标"的概念），桌面环境靠**窗口应用身份**（app_id / WM_CLASS）匹配 `.desktop` 文件来显示图标。本应用已把身份与文件名解耦：代码里 `SDL3.setAppId("LenoMusic")`（`musicdl_gui.leno` 的 `main()`），`resource.toml` 的 `[pack] app_id = "LenoMusic"` 让打包器产出同名的 `LenoMusic.desktop` + `LenoMusic.png`。

打包后按提示安装（把 `dist/` 换成你的实际路径）：

```bash
cp dist/LenoMusic.png      ~/.local/share/icons/hicolor/48x48/apps/
cp dist/LenoMusic.desktop  ~/.local/share/applications/
update-desktop-database ~/.local/share/applications/ 2>/dev/null || true
```

之后从应用菜单/dock 启动即可看到图标；直接运行二进制（哪怕改了名）身份也来自代码，图标不会丢。验证：`WAYLAND_DEBUG=1 ./dist/LenoMusic` 后在日志里找 `xdg_toplevel.set_app_id("LenoMusic")`。

> 注：`[pack] app_id` 与 `setAppId()` 两处必须写同一个值（打包器看不到应用代码，一致性由开发者保证）。

## 致谢

LenoMusic 的成长离不开社区贡献者（不分先后，按 GitHub PR 编号）：

- [@zimocode](https://github.com/zimocode) — PR #21 / #27 / #61：系统托盘（关闭到托盘与托盘菜单）、Linux 任务栏图标根治、随机循环专属播放图标
- [@yxp1257](https://github.com/yxp1257) — PR #26：搜索框打字即搜（600ms 防抖）与首页字号/图标放大一档
- [@tinystorm](https://github.com/tinystorm) — PR #31：Intel Mac 原生构建与应用打包
- [@nodis](https://github.com/nodis) — PR #41 / #55：批量导入歌单与音乐库（查重 / 音质升级 / 整理迁移）+ 下载去重、音质名称更具体（无损显示格式 / Hi-Res，有损显示估算码率）
- [@wangjingjing-QV](https://github.com/wangjingjing-QV) — PR #42：修复双击同名歌曲时仍播放上一版本
- [@gengjunfang](https://github.com/gengjunfang) — PR #52：Apple Silicon 原生构建
- [@skywong-55](https://github.com/skywong-55) — PR #58 / #59：macOS 原生托盘队列、IME 输入法组合文本、全屏与首窗尺寸；搜索结果静默单曲下载
- [@Juste012](https://github.com/Juste012) — PR #63 / #65：法语 README（`README.fr.md`）、TLS 证书验证 opt-in 与 shell 路径安全加固
- [@fade2373](https://github.com/fade2373) — PR #71 / #73 / #77 / #78：新界面与封面墙（六套配色 / 悬浮导航 / 播放条重排）、macOS 韩文缺字与构建打包修复、项目官网（GitHub Pages）、macOS 构建跟上新版框架与子线程下载修复
- 以及所有提交 issue、参与讨论与测试的社区朋友；macOS 原生源码致谢另见 [macOS 构建说明](macos/README.md)
- **爱发电赞助支持**：爱发电用户_A37b2、爱发电用户_d205c、爱发电用户_Be0fa、爱发电用户_DxJY、爱发电用户_519a、爱发电用户_dea9b、爱发电用户_d3a08、爱发电用户_9e672 —— 感谢你们的鼓励与支持！

## 支持作者

如果 LenoMusic 帮到了你，欢迎在[爱发电](https://afdian.com/a/lenolang)上捐助，用于服务器开销与持续开发。

## 说明

- 本工具只负责按你的要求取直链并保存到本地；不提供内容分发，仓库里也不含音频。
- 下载内容的版权归各平台与权利人所有，请仅用于个人学习、试听与已购内容的备份，并遵守平台服务条款。
- 许可：[Apache-2.0](LICENSE)。代码源自 [LenoLang](https://github.com/cheng8214/LenoLang)（Apache-2.0），派生部分的版权声明继续保留。

开发相关：`test/` 下是可直接运行的离线回归脚本；`--check` 可做静态语义检查。
