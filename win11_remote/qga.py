"""QGA — QEMU Guest Agent 客户端。

通过 virtio-serial 通道（/tmp/qga.sock）在 Windows 内执行命令、读写文件、
同步时间、关机。不依赖网络与 VNC 键盘，是这台虚拟机的可靠控制平面。
"""
from __future__ import annotations

import base64
import json
import socket
import time

SOCK_PATH = "/tmp/qga.sock"


class QGAError(RuntimeError):
    pass


class QGA:
    def __init__(self, path: str = SOCK_PATH, timeout: float = 8.0):
        self.path = path
        self.timeout = timeout

    # ---------- 底层 ----------
    def _open(self) -> socket.socket:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(self.timeout)
        try:
            s.connect(self.path)
        except OSError as e:
            raise QGAError(f"无法连接 qga.sock: {e}") from e
        return s

    @staticmethod
    def _recv_json(s: socket.socket, deadline: float) -> dict:
        buf = b""
        while time.time() < deadline:
            try:
                chunk = s.recv(1 << 16)
            except socket.timeout:
                break
            if not chunk:
                break
            buf += chunk
            if b"\n" in buf:
                break
        line = buf.split(b"\n", 1)[0].strip()
        if not line:
            raise QGAError("空响应")
        try:
            return json.loads(line)
        except json.JSONDecodeError as e:
            raise QGAError(f"响应非 JSON: {line[:120]!r}") from e

    def cmd(self, name: str, args: dict | None = None, timeout: float | None = None) -> dict:
        to = timeout or self.timeout
        s = self._open()
        try:
            # 握手：清掉可能残留的响应，确认通道可用
            s.sendall(b'{"execute":"guest-sync","arguments":{"id":7}}\n')
            self._recv_json(s, time.time() + to)
            req: dict = {"execute": name}
            if args:
                req["arguments"] = args
            s.sendall((json.dumps(req) + "\n").encode())
            resp = self._recv_json(s, time.time() + to)
            if "error" in resp:
                raise QGAError(f"{name}: {resp['error'].get('desc')}")
            return resp
        finally:
            s.close()

    # ---------- 便捷封装 ----------
    def ping(self) -> bool:
        try:
            self.cmd("guest-ping", timeout=4)
            return True
        except Exception:
            return False

    def info(self) -> dict:
        return self.cmd("guest-info", timeout=6).get("return", {})

    def _exec_wait(self, argv: list[str], timeout: float) -> dict:
        r = self.cmd("guest-exec", {
            "path": argv[0],
            "arg": argv[1:],
            "capture-output": True,
        }, timeout=10)
        pid = r["return"]["pid"]
        deadline = time.time() + timeout
        while time.time() < deadline:
            st = self.cmd("guest-exec-status", {"pid": pid}, timeout=10).get("return", {})
            if st.get("exited"):
                def dec(k: str) -> str:
                    v = st.get(k)
                    if not v:
                        return ""
                    try:
                        return base64.b64decode(v).decode("utf-8", "replace")
                    except Exception:
                        return ""
                return {
                    "exitcode": st.get("exitcode", -1),
                    "out": dec("out-data"),
                    "err": dec("err-data"),
                }
            time.sleep(0.3)
        raise QGAError(f"命令超时: {argv[0]}")

    def run(self, cmdline: str, timeout: float = 300.0, shell: str = "cmd.exe") -> dict:
        """执行命令并等待完成，返回 {exitcode, out, err}。"""
        flag = ["/c", cmdline] if shell == "cmd.exe" else ["-Command", cmdline]
        return self._exec_wait([shell] + flag, timeout)

    def ps(self, script: str, timeout: float = 180.0) -> dict:
        """用 -EncodedCommand 执行 PowerShell 脚本，彻底避开引号转义问题。"""
        enc = base64.b64encode(script.encode("utf-16-le")).decode()
        return self._exec_wait(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-EncodedCommand", enc],
            timeout)

    def powershell(self, script: str, timeout: float = 300.0) -> dict:
        return self.ps(script, timeout=timeout)

    def write_file(self, guest_path: str, data: bytes) -> None:
        h = self.cmd("guest-file-open", {"path": guest_path, "mode": "wb"})["return"]
        try:
            step = 1 << 20
            for i in range(0, len(data), step):
                chunk = data[i:i + step]
                self.cmd("guest-file-write", {
                    "handle": h,
                    "buf-b64": base64.b64encode(chunk).decode(),
                }, timeout=30)
        finally:
            self.cmd("guest-file-close", {"handle": h}, timeout=10)

    def read_file(self, guest_path: str, limit: int = 4 << 20) -> bytes:
        h = self.cmd("guest-file-open", {"path": guest_path, "mode": "rb"})["return"]
        out = b""
        try:
            while len(out) < limit:
                r = self.cmd("guest-file-read", {"handle": h, "count": 1 << 20},
                             timeout=30)["return"]
                out += base64.b64decode(r.get("buf-b64", ""))
                if r.get("eof"):
                    break
        finally:
            self.cmd("guest-file-close", {"handle": h}, timeout=10)
        return out

    def set_time(self) -> int:
        ns = int(time.time() * 1e9)
        self.cmd("guest-set-time", {"time": ns}, timeout=10)
        return int(time.time())

    def shutdown(self, mode: str = "powerdown") -> None:
        try:
            self.cmd("guest-shutdown", {"mode": mode}, timeout=5)
        except Exception:
            pass


if __name__ == "__main__":
    q = QGA()
    print("ping:", q.ping())
    if q.ping():
        print("version:", q.info().get("version"))
        r = q.run("ver & echo MARK=%CD%")
        print(r["out"].strip() or r["err"].strip())
