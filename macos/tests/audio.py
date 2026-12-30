"""用本机测试信号验证下载、断点续传及播放器，不读取用户媒体。"""

import array
import hashlib
import http.server
import io
import json
import math
import re
import subprocess
import threading
import wave
from pathlib import Path

root = Path(__file__).resolve().parents[1]
work = root / "work"
v = work / "verify"
music = v / "audio"
config = v / "audio-config/LenoMusicDl"
for d in (config, music):
    d.mkdir(parents=True, exist_ok=True)
(config / "settings.json").write_text(
    json.dumps({"outdir": str(music), "volume": 0, "cover": False})
)


def wav(duration):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as f:
        f.setparams((2, 2, 44100, 0, "NONE", ""))
        test = array.array(
            "h",
            (
                round(900 * math.sin(i * 2 * math.pi * 440 / 44100))
                for i in range(44100)
                for channel in (0, 1)
            ),
        )
        f.writeframes(test.tobytes() * duration)
    return buf.getvalue()


bodies = {"/a.wav": wav(16), "/b.wav": wav(24)}
ranges = []


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        data = bodies[self.path]
        match = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if not match:
            self.send_error(400)
            return
        begin = int(match[1])
        end = min(len(data) - 1, int(match[2] or (len(data) - 1)))
        ranges.append((self.path, begin, end))
        print(self.path, begin, end, flush=True)
        self.send_response(206)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(end - begin + 1))
        self.send_header("Content-Range", f"bytes {begin}-{end}/{len(data)}")
        self.end_headers()
        self.wfile.write(data[begin : end + 1])


a = music / "A - 自检.wav"
b = music / "B - 自检.wav"
a.write_bytes(bodies["/a.wav"][:176444])
b.write_bytes(b"")
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    p = server.server_port
    harness = work / "app/local_download.leno"
    harness.write_text(f"""import "./lib/core/dl_engine.leno" as eng
import "WebNet" as net
main() {{
    var client = net.createClient()
    defer client.close()
    int a = eng.dl_one(client, "http://127.0.0.1:{p}/a.wav", "../verify/audio/A - 自检.wav", null, 0, null)
    int b = eng.dl_one(client, "http://127.0.0.1:{p}/b.wav", "../verify/audio/B - 自检.wav", null, 1, null)
    print("下载完成 A=" + _str(a) + " B=" + _str(b))
}}
""")
    try:
        subprocess.run(
            [work / "build/leno", harness], cwd=work / "app", check=True, timeout=45
        )
    finally:
        server.shutdown()
        thread.join()
assert ranges[0][1] == 176444 and any(x[0] == "/b.wav" and x[1] == 0 for x in ranges)
for file, body in zip((a, b), bodies.values()):
    assert file.read_bytes() == body
    print(file.name, "校验一致", len(body), "SHA256", hashlib.sha256(body).hexdigest())
    file.with_suffix(".lrc").write_text(
        "[00:00.00]本机播放测试\n[00:01.00]正在核对歌词时间轴\n[00:03.00]第三行同步显示\n[00:05.00]进度条继续前进\n[00:08.00]测试信号播放中\n[00:12.00]时间轴测试完成\n"
    )
subprocess.run(["/usr/bin/afinfo", b], check=True)
