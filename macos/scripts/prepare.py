"""在工作副本中应用可重复的 macOS 补丁，只修改工作副本。"""

import os
from pathlib import Path
from shutil import copy2, copytree, ignore_patterns, rmtree

ROOT = Path(__file__).resolve().parent.parent
os.chdir(ROOT)
w = ROOT / "work"
lang = ROOT / "src/LenoLang"
ref = ROOT / "src/port-reference/LenoLang/build/leno_module"
m = w / "build/leno_module"
app = w / "app"
for d in [w / "src", m, app]:
    if d.exists():
        rmtree(d)
copytree(lang / "src", w / "src")
for f in [*lang.glob("sources_*.txt"), lang / "build.sh", lang / "build_vm.sh"]:
    copy2(f, w / f.name)
copytree(
    lang / "build/leno_module",
    m,
    ignore=ignore_patterns(
        "android", "linux", "win", "*.so", "*.dll", "*.exe", "*.lenb"
    ),
)
# 原生包装按系统 libcurl 取符号。模块自带的另一份 libcurl 同时加载会让句柄跨库使用而崩溃。
(m / "LenoWeb/lib/mac/libcurl.dylib").unlink(missing_ok=True)
# 构建检出的代码，包括未提交的修改。不要把下载目录、整个 Git 仓库或 macos/ 递归复制进来。
project = ROOT.parent
app.mkdir(parents=True)
for source in [
    *project.glob("*.leno"),
    project / "leno.toml",
    project / "resource.toml",
]:
    copy2(source, app / source.name)
for folder in ["lib", "images", "plugins", "test"]:
    copytree(
        project / folder,
        app / folder,
        ignore=ignore_patterns(".lenocache", "*.lenb", ".DS_Store"),
    )


def change(path, a, b):
    s = path.read_text()
    if s.count(a) != 1:
        raise RuntimeError(f"补丁上下文不匹配 {path}: {a[:70]}")
    path.write_text(s.replace(a, b))


def section(text, start, end):
    i = text.index(start)
    return text[i : text.index(end, i)]


# 合并参考移植的苹方 AssetsV2 发现和 TTC 字面选择，同时保留新版加载和 Light 字重。
font = m / "LenoSDL3/lib/sdl_font.leno"
font_current = font.read_text()
font_ref = (ref / "LenoSDL3/lib/sdl_font.leno").read_text()
copy2(ref / "LenoSDL3/lib/sdl_font.leno", font)
for start, end in [
    ("export func ttfLib(): sdl3_ttf {", "// SDL_Surface 头部字段"),
    (
        "export func defaultCjkFontLight(): string {",
        "// 获取一个 Font 并登记引用（引用计数 +1）。配对 releaseFont 释放；",
    ),
]:
    change(font, section(font_ref, start, end), section(font_current, start, end))
# 参考移植没有框架后来新增的文字裁剪与折行，从新版补上。
tail = "// ★ 2027-01-02 反哺（LenoMusic 新界面）：通用"
with font.open("a") as out:
    out.write("\n" + font_current[font_current.index(tail) :])
# 苹方所在的资产目录名随系统版本变（…_Font7、…_Font8）。写死一个会在新系统上退回到更细的冬青黑体。
change(
    font,
    """    string base = "/System/Library/AssetsV2/com_apple_MobileAsset_Font7"
    if files.exists(base) {
        try {
            Array[string] ls = dirs.listdir(base)
            for ls to name {
                string p = dirs.join(dirs.join(base, name), "AssetData/PingFang.ttc")
                if files.exists(p) { _macPFCache = p; return p }
            }
        } catch e {
            // 资产目录不可读 ⇒ 当没有（清空缓存走回退链）
            _macPFCache = ""
            return ""
        }
    }
""",
    """    string root = "/System/Library/AssetsV2"
    try {
        for dirs.listdir(root) to kind {
            if not _str(kind).starts_with("com_apple_MobileAsset_Font") { continue }
            string base = dirs.join(root, _str(kind))
            for dirs.listdir(base) to name {
                string p = dirs.join(dirs.join(base, _str(name)), "AssetData/PingFang.ttc")
                if files.exists(p) { _macPFCache = p; return p }
            }
        }
    } catch e {
        // 资产目录不可读 ⇒ 当没有（清空缓存走回退链）
        _macPFCache = ""
        return ""
    }
""",
)
# 正文用苹方中等：这套渲染没有系统那层字形平滑，常规体显得过细。粗体仍是半粗，层次还在。
change(
    font,
    "int faceIdx = if wantBold then 11 else (if wantMedium then 7 else 3)",
    "int faceIdx = if wantBold then 11 else 7",
)
# 标题文字原来整体上移 6，配 32 高的标题栏会比系统的红黄绿按钮高一截。
change(
    m / "LenoSDL3/lib/sdl_titlebar.leno",
    '(h - _float(_font.height)) * 0.5 - (if _os() == "macos" then 6.0 else 0.0)',
    "(h - _float(_font.height)) * 0.5",
)
# macOS 苹方不含韩文字形，补充 AppleSDGothicNeo / AppleGothic 及 emoji / 符号回退链，
# 并在 Retina 2x 临时缩放测宽/渲染时同步更新回退字体字号，避免韩文缩成半高。
change(
    font,
    """            case "macos" {
                if primary.ends_with("SFNS.ttf") {
                    // ★ 2026-12-26：西文主字体（San Francisco）——中文回退由 createFontAuto
                    //   手动挂「苹方 SC」（带 face index 3/11），这里只挂 emoji 兜底；
                    //   ⚠ 不能挂 Hiragino / Arial Unicode（它们也含 CJK，会抢在苹方 SC 前 ✗）
                    cands = ["/System/Library/Fonts/Apple Color Emoji.ttc"]
                } else {
                    cands = ["/System/Library/Fonts/Hiragino Sans GB.ttc",
                             "/System/Library/Fonts/STHeiti Medium.ttc",
                             "/System/Library/Fonts/PingFang.ttc",
                             "/System/Library/Fonts/Supplemental/Arial Unicode.ttf"]
                }
            }""",
    """            case "macos" {
                if primary.ends_with("SFNS.ttf") {
                    // ★ 2026-12-26：西文主字体（San Francisco）——中文回退由 createFontAuto
                    //   手动挂「苹方 SC」（带 face index 3/11），这里只挂韩文与 emoji/符号兜底；
                    //   ⚠ 不能挂 Hiragino / Arial Unicode（它们也含 CJK，会抢在苹方 SC 前 ✗）
                    cands = ["/System/Library/Fonts/AppleSDGothicNeo.ttc",
                             "/System/Library/Fonts/Supplemental/AppleGothic.ttf",
                             "/System/Library/Fonts/Apple Color Emoji.ttc",
                             "/System/Library/Fonts/Apple Symbols.ttf"]
                } else {
                    cands = ["/System/Library/Fonts/Hiragino Sans GB.ttc",
                             "/System/Library/Fonts/STHeiti Medium.ttc",
                             "/System/Library/Fonts/PingFang.ttc",
                             "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
                             "/System/Library/Fonts/AppleSDGothicNeo.ttc",
                             "/System/Library/Fonts/Supplemental/AppleGothic.ttf",
                             "/System/Library/Fonts/Apple Color Emoji.ttc",
                             "/System/Library/Fonts/Apple Symbols.ttf"]
                }
            }""",
)
change(
    font,
    """    func attach_fallback_face(string path, int faceIdx): bool {""",
    """    pri func _setAllFontSize(float ptsize) {
        ttfLib().TTF_SetFontSize(handle, ptsize)
        for fbFonts.len() to i {
            if fbFonts[i] != null { ttfLib().TTF_SetFontSize(fbFonts[i], ptsize) }
        }
    }

    func attach_fallback_face(string path, int faceIdx): bool {""",
)
change(
    font,
    """            ttfLib().TTF_SetFontSize(handle, origPt * eff)
            SDL_Point pt = SDL_Point.malloc()
            ttfLib().TTF_GetStringSize(handle, text, 0, &pt.x, &pt.y)
            ttfLib().TTF_SetFontSize(handle, origPt)""",
    """            _setAllFontSize(origPt * eff)
            SDL_Point pt = SDL_Point.malloc()
            ttfLib().TTF_GetStringSize(handle, text, 0, &pt.x, &pt.y)
            _setAllFontSize(origPt)""",
)
change(
    font,
    """        if resized { ttfLib().TTF_SetFontSize(handle, usePt) }
        Ptr[u8] surface = ttfLib().TTF_RenderText_Blended(handle, text, 0, packColor(r, g, b))
        if resized { ttfLib().TTF_SetFontSize(handle, _pt) }""",
    """        if resized { _setAllFontSize(usePt) }
        Ptr[u8] surface = ttfLib().TTF_RenderText_Blended(handle, text, 0, packColor(r, g, b))
        if resized { _setAllFontSize(_pt) }""",
)
change(
    font,
    """    func setFontSize(float ptsize) {
        if ok {
            ttfLib().TTF_SetFontSize(handle, ptsize)""",
    """    func setFontSize(float ptsize) {
        if ok {
            _setAllFontSize(ptsize)""",
)
# 清理直链探测留下的 Range 头；保留新版下载超时和变参 FFI 修复。
net = m / "LenoWeb/lib/web_net.leno"
change(
    net,
    """            // 空表：**不碰 handle**。它可能仍引用着旧的 slist，这里释放旧表 = use-after-free ✗
            //   （真要把已设的头清干净，目前请重建客户端 —— 空表极罕见，不值得为它引风险。）
            return Code.OK""",
    """            // 显式清空 handle 上的旧请求头，再释放旧 slist。
            // 否则直链探测的 Range: bytes=0-63 会残留到整首下载。
            if _slist != null {
                core.setopt_ptr(handle, Opt.HTTPHEADER, null)
                core.slistFreeAll(_slist)
                _slist = null
            }
            return Code.OK""",
)
change(
    net,
    """        //   否则后续请求会莫名其妙带上 `Range:` 头（服务端回 206，正文只剩半截）。
        setResumeFrom(offset)""",
    """        //   否则后续请求会莫名其妙带上 `Range:` 头（服务端回 206，正文只剩半截）。
        Array[string] kept = []
        for _headers to h {
            if not h.to_lower().starts_with("range:") { kept.add(h) }
        }
        if kept.len() != _headers.len() { replaceHeaders(kept) }
        setResumeFrom(offset)""",
)
# 搜索和下载都在子线程里发请求。这几个变量全线程共享时，子线程的写入会被虚拟机拒绝，
# 收数据的原生函数就用不上，下载得到空文件。与同文件的 g_lib 一样改为每线程一份。
curl = m / "LenoWeb/lib/web_curl_core.leno"
for name in ["curlwrap g_wrap", "curlcollect g_collect"]:
    change(curl, f"\n{name} = null", f"\nthread_local {name} = null")
    flag = name.split()[1] + "_tried"
    change(curl, f"\nbool {flag} = false", f"\nthread_local bool {flag} = false")
core = m / "LenoSDL3/lib/sdl_core.leno"
prev = (ref / "LenoSDL3/lib/sdl_core.leno").read_text()
props = prev[
    prev.index("    i32  SDL_CreateProperties()") : prev.index(
        "    void SDL_DestroyProperties(i32 props)"
    )
    + len("    void SDL_DestroyProperties(i32 props)")
]
change(core, "clib sdl3 {", "clib sdl3 {\n" + props)
window = m / "LenoSDL3/lib/sdl_window.leno"
change(
    window,
    "bool waylandHd = _isWaylandHidpiPlatform()",
    'bool waylandHd = _isWaylandHidpiPlatform() or (_os() == "macos" and _densForce <= 0.0)',
)
change(
    window,
    "        Size actualSz = getSize()",
    """        Size actualSz = getSize()
        // Cocoa 窗口同步后才可可靠获取 backing scale。事件继续使用逻辑点。
        if _os() == "macos" and _densForce <= 0.0 and actualSz.w > 0 {
            Size backing = getSizeInPixels()
            float ratio = _float(backing.w) / _float(actualSz.w)
            if ratio >= 1.0 and ratio <= 4.0 {
                _rdens = ratio
                fnt.set_ui_density(_rdens)
            }
        }""",
)
change(
    app / "musicdl_gui.leno",
    'outdir = dirs.script_dir() + _sep() + "downloads"',
    'outdir = dirs.join(_homedir(), "Music", "LenoMusic")',
)
change(
    app / "musicdl_gui.leno",
    'if cfg.outdir != "" { outdir = cfg.outdir }',
    """if cfg.outdir != "" { outdir = cfg.outdir }
        else { dirs.mkdir_p(outdir) }""",
)
# 使用标准应用包，不在 Mach-O 签名后附加资源，也不依赖从 Finder 启动时的工作目录。
vm = w / "src/vm_main.c"
change(
    vm,
    "    unsigned char* embedded_data = NULL;",
    r"""#if defined(__APPLE__) && defined(LENO_MUSIC_BUNDLE)
    char *last = strrchr(exe_path, '/');
    if (!last) return 1;
    *last = 0;
    char resource[MAX_PATH_LEN], resolved[MAX_PATH_LEN], code[MAX_PATH_LEN];
    if (snprintf(resource, sizeof resource, "%s/../Resources", exe_path) >= (int)sizeof resource ||
        !realpath(resource, resolved) ||
        snprintf(code, sizeof code, "%s/musicdl_gui.lenb", resolved) >= (int)sizeof code) {
        fprintf(stderr, "LenoMusic: unable to locate bundle resources\n");
        return 1;
    }
    g_packaged_mode = 1;
    vm_set_res_dir(resolved);
    setvbuf(stdout, NULL, _IOLBF, 0);
    fprintf(stderr, "[LenoMusic] macOS / %s\n", code);
    return lenolang_run_lenb(code);
#endif
    unsigned char* embedded_data = NULL;""",
)
# 仅对应用运行时生效。让本机动态加载器从签名包内加载，杜绝使用工作目录或源码库。
ffi = w / "src/module/ffi/ffi.c"
change(
    ffi,
    "    /* 1) 直接尝试加载给定路径 */",
    r"""#if defined(__APPLE__) && defined(LENO_MUSIC_BUNDLE)
    char local[MAX_PATH_LEN];
    const char *name = strrchr(path, '/');
    name = name ? name + 1 : path;
    if (strstr(name, ".dylib") && strncmp(path, "/usr/lib/", 9) != 0) {
        snprintf(local, sizeof local, "@executable_path/../Frameworks/%s", name);
        path = local;
    }
#endif
    /* 1) 直接尝试加载给定路径 */""",
)
# 与原有 DSEARCH 一起使用。仅查目录信息，避免测试时访问媒体端点。
change(
    app / "lib/gui/search_page.leno",
    "        int total = searchRowsA.len()",
    r"""        if _env("DSEARCH") != null and _env("DSEARCH_METADATA_ONLY") != null {
            print("[metadata] 仅测试目录搜索，跳过媒体探测\n")
            finish_search(searchRowsA)
            return
        }
        int total = searchRowsA.len()""",
)
engine = app / "lib/core/dl_engine.leno"
change(
    engine,
    """    SourceProvider p = active_provider()
    return p.search(src, keyword, limit, ch, cancel)""",
    """    SourceProvider p = active_provider()
    Array[Array[string]] rows = p.search(src, keyword, limit, ch, cancel)
    if _env("DSEARCH_METADATA_ONLY") != null {
        print("[metadata] " + src + " rows=" + _str(rows.len()) + "\\n")
    }
    return rows""",
)
# 标准 macOS 快捷键，保留 Ctrl 作为兼容方式。
edit = m / "LenoSDL3/lib/sdl_edit.leno"
ctrl = "bool ctrl = (mod & 64) != 0 or (mod & 128) != 0"
if edit.read_text().count(ctrl) != 2:
    raise RuntimeError("快捷键补丁与当前 SDL 模块不兼容")
edit.write_text(
    edit.read_text()
    .replace(ctrl, ctrl + " or (mod & 0x0C00) != 0")
    .replace('shortcut: "Ctrl+', 'shortcut: "⌘')
)
# 主仓源码按 ./macos/native/desktop.leno 导入桥接模块，工作副本保持同样的相对路径。
(app / "macos/native").mkdir(parents=True)
copy2(ROOT / "native/desktop.leno", app / "macos/native/desktop.leno")
# 保持系统 TLS 证书和主机名校验。
for path in app.rglob("*.leno"):
    s = path.read_text()
    if ".setSSLVerify(false, false)" in s:
        path.write_text(
            s.replace(".setSSLVerify(false, false)", ".setSSLVerify(true, true)")
        )
# 音源已迁到 plugins/sources.bin（LenoMusicSources 仓），不再在主仓源码里打酷狗补丁。
