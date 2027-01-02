# 在 Mac 上构建 LenoMusic

> 社区维护的双架构原生 macOS 客户端（Intel + Apple Silicon，含构建脚本与 DMG 发布）：<https://github.com/skywong-55/LenoMusic-for-Mac>。

目标平台为 macOS 15 及以上的 Intel Mac（x86_64）和 Apple Silicon Mac（arm64）。每次构建只生成当前 Mac 的原生架构，不能在 Rosetta 翻译终端中构建。需要 Xcode Command Line Tools、Python 3.9 及以上版本（含 venv 和 pip），以及已登录的图形桌面。首次构建需要访问 GitHub 和 PyPI。

Apple Silicon 构建和下文测试已在 Apple M1、macOS 27.3.1、Command Line Tools 27.0 上验证。Intel 构建路径保留，但本轮未在 Intel Mac 上重新测试。

## 构建和运行

检出仓库后，双击本目录中的 `build.command`，或在仓库根目录运行以下命令。

```sh
./macos/build.command
```

脚本会检测芯片和工具链，在本目录的虚拟环境中安装 CMake 和 Ninja，编译当前检出的 LenoMusic 源码并打包。最后会短暂打开一次主窗口，保存首屏截图并自动退出。验证通过后，双击 `macos/LenoMusic.app` 即可使用。可将整个应用移到“应用程序”文件夹。应用使用本机临时签名，未公证。

- 默认下载目录为 `~/Music/LenoMusic`，可在设置中修改。
- 配置和历史记录保存在 `~/.config/LenoMusicDl`。设置了 `XDG_CONFIG_HOME` 时使用该目录下的 `LenoMusicDl`。
- 构建日志位于 `macos/logs/`，截图位于 `macos/screenshots/`。重新构建成功后，旧应用会移到 `macos/work/previous-*`。

## 实现和依赖

保留项目的 Leno 界面和业务代码。`scripts/prepare.py` 在 `work/` 下创建副本，适配动态库加载、字体和 Retina 缩放、⌘ 快捷键、Dock 重开及访达定位。网络请求保留证书和主机名校验。上游代码更新后，若出现“补丁上下文不匹配”，需要对照对应源码更新该脚本。

应用包的 `Contents/MacOS` 包含原生虚拟机，`Resources` 包含字节码、图片和许可文件，`Frameworks` 包含原生动态库。构建脚本检查架构、链接路径和签名。

`scripts/sources.sh` 固定以下源码版本，下载的依赖保存在本目录的 `src/` 中。

- [LenoLang 固定提交](https://github.com/cheng8214/LenoLang/tree/f3c913bb2dc6e9300d2fb46e3dd554ddbf775927) 提供编译器、虚拟机、ARM64 FFI 和 `.lenm` 动态模块加载。
- 从 [LenoLang 历史提交](https://github.com/cheng8214/LenoLang/tree/44d187c1bbd206b84d79faa03f3e455ff48dd249/build/leno_module/LenoMusic/src) 提取 miniaudio 和 stb_vorbis 源码并校验 Git 对象。
- 感谢 [jarodHAN/LenoMusic-macos](https://github.com/jarodHAN/LenoMusic-macos/tree/9105624dda75e26acd49d78bc677de1e75980a15) 提供 SDL、SDL_ttf 源码、原生桥接及字体、网络等兼容改动。

## 验证

构建完成后，可从仓库根目录按顺序运行以下测试。音频测试生成短测试音，用本机 HTTP 服务验证分段下载、边下边播和跳转。界面测试会多次打开并关闭独立的应用窗口，使用单独的配置目录。

```sh
cd macos
python3 tests/regression.py
python3 tests/audio.py
python3 tests/stream.py
python3 tests/gui.py
```

如需同时检查在线搜索，可将最后一条命令换成 `python3 tests/gui.py --search`。该模式只请求曲目元数据并跳过媒体探测，结果受网络和各平台接口可用性影响。

## Dock 和菜单栏图标

访达和 Dock 由 `Info.plist` 指向 `assets/LenoMusic.icns`，应用启动时保留系统加载的图标。窗口标题栏和“关于”使用独立的彩色 PNG。菜单栏复用 SDL 的单个状态项，由 AppKit 将透明的 18 和 36 像素图像按 18 点模板绘制。原生菜单的最小宽度为 176 点。

常规构建直接使用已导出的图标。在本目录运行 `swift scripts/export-icons.swift` 可以从白底彩色原稿和菜单栏 SVG 重新导出 ICNS、1× 和 2× PNG。导出后运行 `./build.command` 重新打包并签名。启动检查会验证状态项数量、模板属性和两个分辨率。

在本目录运行 `swift tests/appearance.swift` 可使用离屏的 AppKit 按钮分别检查浅色和深色外观，输出在 `screenshots/icons/`。此检查不会更改系统外观。

## 关闭窗口行为（macOS）

设置 → 界面 里有两个选项：「启用菜单栏图标」和「关闭窗口时保留在程序坞」。
勾选后者时，点红色关闭按钮窗口会最小化保留在程序坞，点程序坞图标或菜单栏
图标即可唤回，菜单栏菜单里可选「退出」彻底退出；不勾选则点关闭直接退出程序。

## 全屏（macOS）

绿色按钮是放大窗口（与双击标题栏相同）。真全屏按 Ctrl+⌘+F 进入，
再按一次 Ctrl+⌘+F 或按 Esc 退出。
