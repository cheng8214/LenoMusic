import http.server
import re
import subprocess
import threading
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
work = root / "work"
body = (work / "verify/audio/B - 自检.wav").read_bytes()


class Stream(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        assert self.path == "/b.wav"
        start, end = map(
            int, re.fullmatch(r"bytes=(\d+)-(\d+)", self.headers["Range"]).groups()
        )
        end = min(end, len(body) - 1)
        if start:
            time.sleep(1.1)
        self.send_response(206)
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Range", f"bytes {start}-{end}/{len(body)}")
        self.end_headers()
        self.wfile.write(body[start : end + 1])


with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Stream) as server:
    server_thread = threading.Thread(target=server.serve_forever, daemon=True)
    server_thread.start()
    script = work / "app/test-stream.leno"
    script.write_text(
        (root / "tests/stream.leno")
        .read_text()
        .replace("__PORT__", str(server.server_port))
    )
    try:
        subprocess.run(
            [work / "build/leno", script], cwd=work / "app", check=True, timeout=45
        )
    finally:
        server.shutdown()
        server_thread.join()
    assert (work / "verify/stream.wav").read_bytes() == body
print("边下边播、跳转、逐字节校验通过")
