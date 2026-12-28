"""运行上游离线测试并隔离临时设置。"""

import os
import sys
from pathlib import Path
from subprocess import PIPE, STDOUT, TimeoutExpired, run

root = Path(__file__).resolve().parents[1]
cwd = root / "work/app"
config = root / "work/verify/offline"
config.mkdir(parents=True, exist_ok=True)
binary = root / "work/build/leno"
env = dict(os.environ, XDG_CONFIG_HOME=str(config))
app = sorted((cwd / "test").glob("test_*.leno"))
modules = [
    root / "work/build/leno_module" / f"Leno{pkg}/test/test_{test}.leno"
    for pkg, test in [
        ("Crypto", "crypto_vectors"),
        ("Image", "image"),
        ("SDL3", "sdl3_native"),
        ("Zlib", "zlib"),
    ]
]
failed = []
if not app:
    raise RuntimeError("没有找到应用测试")
with (root / "logs/regression.log").open("w") as log:
    for f in app + modules:
        args = [str(binary), str(f)]
        if f in modules:
            args.append(str(f.parent))
        try:
            job = run(
                args,
                cwd=cwd,
                check=False,
                env=env,
                stdout=PIPE,
                stderr=STDOUT,
                text=True,
                errors="replace",
                timeout=80,
            )
            out, rc = job.stdout, job.returncode
        except TimeoutExpired:
            out, rc = "测试超时", 124
        print(f"\n--- {f.stem} exit={rc} ---\n{out}", file=log, flush=True)
        passed = rc == 0 and not any(
            x in out for x in ("[失败]", "断言失败", "**不通过**", "[FAIL]", "[SKIP]")
        )
        if not passed:
            failed.append(f.stem)
        print("通过" if passed else "失败", f.stem, flush=True)
    msg = f"共 {len(app)} 项应用测试，{len(modules)} 项原生模块测试。失败 {len(failed)} 项 {failed}"
    print(msg, file=log)
    print(msg)
sys.exit(bool(failed))
