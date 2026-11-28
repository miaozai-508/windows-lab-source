#!/usr/bin/env python3
"""q — 向 Windows 下发命令并取回输出。

用法：
    python3 q.py "dir C:\\"
    python3 q.py --timeout 300 "pnputil /add-driver ..."
"""
import sys
import time
from pathlib import Path

ROOT = Path("/workspace/win11_deploy")
CMD = ROOT / "cmd.bat"
DONE = ROOT / "cmd.done"
LOG = Path("/tmp/guest.log")


def send(cmd: str, timeout: float = 120.0, quiet: bool = False) -> str:
    for p in (CMD, DONE):
        if p.exists():
            p.unlink()
    if LOG.exists():
        LOG.unlink()
    CMD.write_text(cmd, encoding="utf-8", newline="\r\n")
    t0 = time.time()
    while time.time() - t0 < timeout:
        if LOG.exists():
            txt = LOG.read_text("utf-8", errors="replace")
            if txt.strip():
                return txt
        time.sleep(0.8)
    return f"__TIMEOUT__ ({timeout}s) 命令未被拉取，检查 agent 服务与网络"


if __name__ == "__main__":
    args = sys.argv[1:]
    to = 120.0
    if args and args[0] == "--timeout":
        to = float(args[1])
        args = args[2:]
    if not args:
        print(__doc__)
        sys.exit(1)
    print(send(" ".join(args), to))
