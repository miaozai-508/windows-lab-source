#!/usr/bin/env python3
"""宿主侧命令通道：给 Windows 内的 agent.bat 下发命令并回收输出。"""
import http.server
import os
import socketserver
import sys
import time
from pathlib import Path

ROOT = Path("/workspace/win11_deploy")
CMD = ROOT / "cmd.bat"
LOG = Path("/tmp/guest.log")


class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=str(ROOT), **kw)

    def log_message(self, fmt, *args):
        pass

    def _empty(self, code=404):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/ping":
            self.send_response(200)
            self.send_header("Content-Length", "2")
            self.end_headers()
            self.wfile.write(b"ok")
            return
        if path == "/cmd.bat":
            if CMD.exists():
                data = CMD.read_bytes()
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            else:
                self._empty(404)
            return
        return super().do_GET()

    def do_POST(self):
        path = self.path.split("?")[0]
        if path == "/log":
            n = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(n) if n else b""
            LOG.write_bytes(body)
            # 命令执行完就撤掉，避免重复执行
            if CMD.exists():
                CMD.rename(ROOT / "cmd.done")
            self._empty(200)
            print(f"[{time.strftime('%H:%M:%S')}] log {len(body)}B", flush=True)
            return
        self._empty(404)


class S(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 80
    print(f"serving {ROOT} on :{port}", flush=True)
    S(("0.0.0.0", port), H).serve_forever()
