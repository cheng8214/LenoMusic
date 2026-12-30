"""按 LenoLang 的三份官方清单构建本机架构的编译器和应用 VM。"""

import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from subprocess import run

os.chdir(Path(__file__).resolve().parents[1] / "work")
arch = os.environ.get("LENO_MAC_ARCH")
if arch not in ("arm64", "x86_64"):
    raise SystemExit("LENO_MAC_ARCH 必须为 arm64 或 x86_64")


def sources(name):
    return [
        x.strip().replace("\\", "/")
        for x in Path(f"sources_{name}.txt").read_text().splitlines()
        if x.strip()
    ]


ffi = "leno_ffi_arm64.c" if arch == "arm64" else "leno_ffi_linux.c"
common = sources("core") + ["src/module/ffi/" + ffi]


def compile_one(item):
    src, obj, flags = item
    obj.parent.mkdir(exist_ok=True, parents=True)
    run(
        [
            "xcrun",
            "clang",
            "-arch",
            arch,
            "-O2",
            "-std=c99",
            "-Wno-typedef-redefinition",
            "-Isrc",
            *flags,
            "-c",
            src,
            "-o",
            str(obj),
        ],
        check=True,
    )
    return str(obj)


with ThreadPoolExecutor(max_workers=min(7, os.cpu_count() or 2)) as pool:
    for target, extra, flags in [
        ("leno", "compiler", []),
        ("leno_vm", "vm", ["-DLENO_VM_ONLY", "-DLENO_MUSIC_BUNDLE"]),
    ]:
        print("编译", target, flush=True)
        items = [
            (src, Path("obj-lang") / target / (src + ".o"), flags)
            for src in common + sources(extra)
        ]
        objects = list(pool.map(compile_one, items))
        run(
            [
                "xcrun",
                "clang",
                "-arch",
                arch,
                "-o",
                "build/" + target,
                *objects,
                "-Wl,-stack_size,0x2000000",
                "-lm",
                "-lpthread",
                "-liconv",
            ],
            check=True,
        )
        run(["strip", "-x", "build/" + target], check=True)
        run(["file", "build/" + target], check=True)
