"""在无源码的工作目录中调用应用自己的截图功能。"""

import json
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(dir=root / "work") as temp:
    shot = Path(temp) / "main.png"
    settings = Path(temp) / "LenoMusicDl"
    settings.mkdir()
    (settings / "settings.json").write_text(json.dumps({"outdir": temp}))
    env = {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        "HOME": str(Path.home()),
        "XDG_CONFIG_HOME": temp,
        "DSHOT": str(shot),
        "DSHOT_AT": "3",
        "LANG": "zh_CN.UTF-8",
        "DEXIT": "90",
        "LENO_VERIFY_TRAY": "1",
    }
    with (root / "logs/startup.log").open("w") as out:
        subprocess.run(
            [root / "work/package/LenoMusic.app/Contents/MacOS/LenoMusic"],
            cwd=temp,
            env=env,
            stdout=out,
            stderr=subprocess.STDOUT,
            check=True,
            timeout=35,
        )
    assert (
        shot.stat().st_size > 30000 and shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
    ), "启动未能生成正常截图"
    messages = (root / "logs/startup.log").read_text().splitlines()
    trays = [line for line in messages if line.startswith("[tray]")]
    if len(trays) != 1 or not {"template=1", "size=18x18pt", "18x18", "36x36"}.issubset(
        trays[0].split()
    ):
        raise RuntimeError(f"菜单栏模板或分辨率检查失败 {trays}")
    shot.replace(root / "screenshots/main.png")
