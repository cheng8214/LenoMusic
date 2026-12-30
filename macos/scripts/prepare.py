"""在工作副本中应用可重复的 macOS 补丁，只修改工作副本。"""

import os
import re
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
# 构建检出的代码，包括未提交的修改。不要把下载目录、整个 Git 仓库或 macos/ 递归复制进来。
project = ROOT.parent
app.mkdir(parents=True)
for source in [
    *project.glob("*.leno"),
    project / "leno.toml",
    project / "resource.toml",
]:
    copy2(source, app / source.name)
for folder in ["lib", "images", "test"]:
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


# 复用经过逐一比较的兼容改动。新版 SDL 定义、图集、主题、控件、窗口及应用代码保留上游。
for f in [
    "LenoMusic/lib/music_core",
    "LenoCrypto/lib/crypto_fast",
    "LenoImage/lib/image_native",
    "LenoSDL3/lib/sdl_font",
    "LenoWeb/lib/web_curl_core",
    "LenoWeb/lib/web_charset",
    "LenoWeb/lib/web_net",
]:
    copy2(ref / (f + ".leno"), m / (f + ".leno"))
for name in ["LenoMusic", "LenoSDL3", "LenoImage", "LenoCrypto", "LenoZlib"]:
    toml = m / name / "leno.toml"
    toml.write_text(
        re.sub(
            r'(?m)^linux\s*= "lib/linux/(.+?)\.so"$',
            r'\g<0>\nmac   = "lib/mac/\1.dylib"',
            toml.read_text(),
        )
    )
z = m / "LenoZlib/lib/Zlib.leno"
for prefix, mac in [("linux/", "mac/"), ("", "")]:
    old = f'return "{prefix}zlib_native.so"'
    change(
        z,
        old,
        'if _os() == "macos" { return "' + mac + 'zlib_native.dylib" }\n    ' + old,
    )
core = m / "LenoSDL3/lib/sdl_core.leno"
prev = (ref / "LenoSDL3/lib/sdl_core.leno").read_text()
props = prev[
    prev.index("    i32  SDL_CreateProperties()") : prev.index(
        "    void SDL_DestroyProperties(i32 props)"
    )
    + len("    void SDL_DestroyProperties(i32 props)")
]
change(core, "clib sdl3 {", "clib sdl3 {\n" + props)
for fn in ("libDir", "libPath", "libBare"):
    sig = "export func " + fn + "("
    original = core.read_text().split(sig)[1].splitlines()[0]
    macline = next(
        l
        for l in prev.split(sig)[1].split("    return ")[0].splitlines()
        if '== "macos"' in l
    )
    change(core, sig + original, sig + original + "\n" + macline)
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
# 跳过 Linux 库探测，系统 libiconv 位于 dyld 共享缓存。
change(
    m / "LenoWeb/lib/web_charset.leno",
    "func _iconvLib(): iconv_charset {",
    """func _iconvLib(): iconv_charset {
    if _os() == "macos" { return ffi.load("/usr/lib/libiconv.dylib") }""",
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
    fprintf(stderr, "[LenoMusic] x86_64 / %s\n", code);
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
    app / "lib/ui/search_page.leno",
    "        int total = searchRowsA.len()",
    r"""        if _env("DSEARCH") != null and _env("DSEARCH_METADATA_ONLY") != null {
            print("[metadata] 仅测试目录搜索，跳过媒体探测\n")
            finish_search(searchRowsA)
            return
        }
        int total = searchRowsA.len()""",
)
engine = app / "lib/core/dl_engine.leno"
s = engine.read_text()
i = s.index("    return rows\n}", s.index("export func search_source("))
engine.write_text(
    s[:i]
    + r"""    if _env("DSEARCH_METADATA_ONLY") != null {
        print("[metadata] " + src + " rows=" + _str(rows.len()) + "\n")
    }
"""
    + s[i:]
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
copy2(ROOT / "native/desktop.leno", app / "desktop.leno")
for file, rel in [("lib/ui/dl_window.leno", "../desktop.leno"), ("musicdl_gui.leno", "./desktop.leno")]:
    change(
        app / file, "import dirs\n", 'import dirs\nimport "' + rel + '" as macui\n'
    )
window_actions = app / "lib/ui/dl_window.leno"
txt = window_actions.read_text()
a = txt.index("export func reveal(")
b = txt.index("// ==================== 下载窗口", a)
window_actions.write_text(
    txt[:a]
    + """export func reveal(string path): bool { return macui.finder(path, true) }
export func openfolder(string path): bool { return macui.finder(path, false) }

"""
    + txt[b:]
)
gui = app / "musicdl_gui.leno"
change(
    gui,
    "        win.setMinSize(780, 460)",
    """        win.setMinSize(780, 460)
        macui.listen()""",
)
change(
    gui,
    "    func onTick() {",
    r"""    func onTick() {
        if macui.reopened() {
            win.show()
            win.raise()
            winShown = true
            SDL3.markFrameRedraw()
            if _env("DEXIT") != null { print("[mac] 已处理 Dock 重新打开请求\n") }
        }""",
)
change(
    gui,
    "            } else if tray.takeShow() {\n                win.show()",
    "            } else if tray.takeShow() {\n                win.show()\n                win.raise()",
)
# 保持系统 TLS 证书和主机名校验。
for path in app.rglob("*.leno"):
    s = path.read_text()
    if ".setSSLVerify(false, false)" in s:
        path.write_text(
            s.replace(".setSSLVerify(false, false)", ".setSSLVerify(true, true)")
        )
# mobilecdn 的 HTTPS 证书不含其主机名。直接复用原版已经查询的酷狗 Web 目录。
kg = app / "kugou_core.leno"
s = kg.read_text()
a = s.index("    string q = net.buildQuery(", s.index("export func searchrows("))
b = s.index("    if root == null", a)
c = s.index("        string wbody = webbody(", b)
fields = {
    "info": "lists",
    "hash": "FileHash",
    "sqhash": "SQFileHash",
    "320hash": "HQFileHash",
    "filesize": "FileSize",
    "sqfilesize": "SQFileSize",
    "320filesize": "HQFileSize",
    "pay_type": "PayType",
    "pay_type_320": "HQPayType",
    "pay_type_sq": "SQPayType",
    "price": "Price",
    "price_320": "HQPrice",
    "price_sq": "SQPrice",
    "privilege": "Privilege",
    "320privilege": "HQPrivilege",
    "sqprivilege": "SQPrivilege",
    "songname": "SongName",
    "singername": "SingerName",
    "album_name": "AlbumName",
    "duration": "Duration",
}
parse = s[b:c]
for old, new in fields.items():
    parse = parse.replace('"' + old + '"', '"' + new + '"')
kg.write_text(
    s[:a]
    + """    string wbody = webbody(client, keyword, limit)
    if wbody == "" { return rows }
    var root = jsons.decode(wbody) as Dict[string, any]
"""
    + parse
    + s[s.index("\n", c) + 1 :]
)
