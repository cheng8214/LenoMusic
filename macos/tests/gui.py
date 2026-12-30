"""经 LaunchServices 启动交付包。联网测试只请求曲目元数据。"""

import json
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = root / "LenoMusic.app"
v = root / "work/verify"
logs = root / "logs"
cfg = v / "gui-config"
(cfg / "LenoMusicDl").mkdir(parents=True, exist_ok=True)
(cfg / "LenoMusicDl/settings.json").write_text(
    json.dumps({"limit": 5, "outdir": str(cfg)})
)
if not (v / "audio-config/LenoMusicDl/settings.json").is_file():
    raise RuntimeError("请先运行 python3 tests/audio.py 生成测试文件")


def exercise(name, marker, shot="", config=cfg, **options):
    args = ["open", "-n", "-W"]
    out = logs / (name + ".log")
    err = logs / (name + ".err")
    for f in (out, err):
        # macOS 27 的 open 遇到预先创建的空日志会报 -10810；由它自行创建。
        f.unlink(missing_ok=True)
    settings = dict(XDG_CONFIG_HOME=str(config), DEXIT="450", **options)
    if shot:
        settings["DSHOT"] = str(root / "screenshots" / (shot + ".png"))
    for k, x in settings.items():
        args += ["--env", k + "=" + str(x)]
    subprocess.run(
        [*args, "--stdout", out, "--stderr", err, app], check=True, timeout=80
    )
    log = out.read_text()
    print(name, log, flush=True)
    assert marker in log, err.read_text() + log
    if shot:
        assert "ok=true" in log and Path(settings["DSHOT"]).stat().st_size > 30000
    return log


if "--search" in sys.argv:
    results = exercise(
        "search",
        "[dsearch] 命中",
        "search",
        DSEARCH="月光奏鸣曲",
        DSEARCH_METADATA_ONLY=1,
        DSHOT_AT=99999,
    )
    assert "仅测试目录搜索" in results and re.search(r"命中 [1-9]", results)
exercise("settings", "ok=true", "settings", DSETTINGS=1, DSHOT_AT=55)
exercise("download-window", "[ddlopen] 通过", DDLOPEN=1)
exercise("play", "[dplay] 通过", config=v / "audio-config", DPLAY=1)
exercise(
    "lyrics",
    "[dplay] 本地态",
    "lyrics",
    config=v / "audio-config",
    DPLAY=1,
    DLRC=1,
    DSHOT_AT=224,
)
exercise("seek", "[dseek] 通过", DSEEK=1)
subprocess.run(
    ["codesign", "--verify", "--deep", "--strict", "--verbose=2", app], check=True
)
