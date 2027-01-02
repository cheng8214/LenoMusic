"""仅调整 macOS 构建副本。SDL 继续管理原有状态项、菜单及事件。"""

import re
from pathlib import Path
from shutil import copy2, copytree, rmtree

root = Path(__file__).resolve().parents[1]
work = root / "work"
app = work / "app"
assets = root / "assets"
copy2(assets / "LenoMusicWindow.png", app / "images")
for scale in ("", "@2x"):
    copy2(assets / "LenoMusicTemplate.imageset" / f"LenoMusicTemplate{scale}.png", app)

# SDL 的 Cocoa_SetWindowIcon 会覆盖整个应用的 Dock 图标。交给 Info.plist 管理。
gui = app / "musicdl_gui.leno"
text = gui.read_text()
win_icon_block = """        string appIcon = dirs.join(dirs.res_dir(), "images", "index.png")
        if files.exists(appIcon) {
            var iconSurf = SDL3.loadImage(appIcon)
            if iconSurf != null {
                win.setIcon(iconSurf)
                SDL3.destroySurface(iconSurf)
            }
        }"""
if text.count(win_icon_block) != 1:
    raise RuntimeError("窗口图标初始化已改变，请核对 macOS 图标适配")
text = text.replace(
    win_icon_block, "        // Dock 使用 LenoMusic.icns，菜单栏使用独立模板。"
)
if "win.setIcon(" in text:
    raise RuntimeError("窗口或托盘初始化已改变，请核对 macOS 图标适配")
titlebar_icon = 'string iconApp = dirs.join(imgDir, "index.png")'
if text.count(titlebar_icon) != 1:
    raise RuntimeError(f"请核对应用图标路径 {gui}")
text = text.replace(
    titlebar_icon, 'string iconApp = dirs.join(imgDir, "LenoMusicWindow.png")'
)
gui.write_text(text)

# 在独立的 SDL 副本中只替换创建和更新托盘时的 22pt 光栅化逻辑。
sdl = work / "sdl3-macos"
if sdl.exists():
    rmtree(sdl)
copytree(
    root / "src/port-reference/native-src/upstream/build/leno_module/LenoSDL3/src/sdl3",
    sdl,
    symlinks=True,
)
tray = sdl / "src/tray/cocoa/SDL_tray.m"
text = tray.read_text()
anchor = "SDL_Tray *SDL_CreateTray("
patch = (root / "native/TrayImage.m.inc").read_text()
text, count = re.subn(
    r"/\* A typical icon size is 22x22.*?tray->statusItem\.button\.image = iconimg22;",
    "tray->statusItem.button.image = LenoTrayImage(iconimg);",
    text,
    flags=re.DOTALL,
)
if count != 2 or text.count(anchor) != 1:
    raise RuntimeError("SDL Cocoa 托盘实现已改变，请核对模板渲染")
tray.write_text(text.replace(anchor, patch + anchor))

# Keep the original NSMenu and its callbacks. Allow space after the longest label.
text = tray.read_text()
attach = "[tray->statusItem setMenu:nsmenu];"
if text.count(attach) != 1:
    raise RuntimeError("SDL 状态栏菜单挂接点已改变")
tray.write_text(text.replace(attach, "nsmenu.minimumWidth = 176;\n    " + attach))
