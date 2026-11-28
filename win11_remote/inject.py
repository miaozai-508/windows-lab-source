"""inject — 键盘与文本注入。

优先走 QEMU Guest Agent（可靠、支持中文），QGA 不可用时降级为
QEMU monitor 的 sendkey（仅 ASCII）。两者都在宿主机侧完成，
不依赖浏览器键盘焦点，因此中文输入法和全屏都不会干扰。
"""
from __future__ import annotations

import socket
import time

from qga import QGA, QGAError

MON = "/tmp/win11-mon.sock"

# 允许的组合键白名单：QEMU sendkey 语法
COMBOS = {
    "ctrl-alt-delete": "ctrl-alt-delete",
    "meta_l": "meta_l",
    "meta_l-r": "meta_l-r",
    "meta_l-e": "meta_l-e",
    "meta_l-i": "meta_l-i",
    "meta_l-d": "meta_l-d",
    "meta_l-x": "meta_l-x",
    "alt-tab": "alt-tab",
    "alt-f4": "alt-f4",
    "ctrl-shift-esc": "ctrl-shift-esc",
    "esc": "esc",
    "ret": "ret",
    "tab": "tab",
    "f5": "f5",
    "ctrl-a": "ctrl-a",
    "ctrl-c": "ctrl-c",
    "ctrl-v": "ctrl-v",
    "ctrl-z": "ctrl-z",
}

_CHARMAP = {
    "\\": "backslash", ".": "dot", ":": "shift-semicolon", " ": "spc",
    "/": "slash", "-": "minus", "_": "shift-minus", "=": "equal",
    "|": "shift-backslash", "*": "shift-8", "'": "apostrophe",
    ",": "comma", ";": "semicolon", "@": "shift-2", "(": "shift-9",
    ")": "shift-0", "#": "shift-3", "!": "shift-1", "?": "shift-slash",
    "\n": "ret",
}


def qga_ok(timeout: float = 4.0) -> bool:
    try:
        return QGA(timeout=timeout).ping()
    except Exception:
        return False


def _monitor(raw: str, wait: float = 0.35) -> None:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(5)
    try:
        s.connect(MON)
    except OSError as e:
        raise RuntimeError(f"monitor 不可用: {e}") from e
    try:
        time.sleep(0.15)
        try:
            s.recv(65536)
        except Exception:
            pass
        s.sendall((raw + "\n").encode())
        time.sleep(wait)
        try:
            s.recv(65536)
        except Exception:
            pass
    finally:
        s.close()


def send_combo(combo: str) -> dict:
    seq = COMBOS.get(combo)
    if not seq:
        raise ValueError(f"不支持的组合键: {combo}")
    _monitor("sendkey " + seq, 0.4)
    return {"ok": True, "mode": "monitor", "combo": combo}


def _type_keys(text: str) -> None:
    """逐字 sendkey，仅 ASCII。速度受限，用于降级路径。"""
    for ch in text:
        if ch.isalpha():
            k = ch.lower() if ch.islower() else "shift-" + ch.lower()
        elif ch.isdigit():
            k = ch
        elif ch in _CHARMAP:
            k = _CHARMAP[ch]
        else:
            continue
        _monitor("sendkey " + k, 0.16 if ch not in (" ", ".") else 0.3)


def type_text(text: str) -> dict:
    """把文本送进虚拟机当前焦点窗口。优先剪贴板中转，支持中文。"""
    text = (text or "")[:20000]
    if not text:
        return {"ok": False, "error": "空文本"}

    if qga_ok():
        # 用 QGA 写临时 ps1 再执行，避免超长命令行与编码问题
        q = QGA()
        import base64
        b64 = base64.b64encode(text.encode("utf-16-le")).decode()
        script = (
            "$ErrorActionPreference='Stop'\n"
            f"$t=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('{b64}'))\n"
            "Set-Clipboard -Value $t\n"
            "Add-Type -AssemblyName System.Windows.Forms\n"
            "Start-Sleep -Milliseconds 150\n"
            "[System.Windows.Forms.SendKeys]::SendWait('^v')\n"
            "Write-Output ('INJECTED=' + $t.Length)\n"
        )
        try:
            r = q.ps(script, timeout=30)
            if r.get("exitcode", 1) == 0:
                return {"ok": True, "mode": "clipboard", "chars": len(text)}
            # PowerShell 失败但 QGA 通：退回 sendkey
            if text.isascii():
                _type_keys(text)
                return {"ok": True, "mode": "sendkey", "chars": len(text)}
            return {"ok": False, "error": (r.get("err") or "PowerShell 执行失败")[:200]}
        except QGAError as e:
            if text.isascii():
                _type_keys(text)
                return {"ok": True, "mode": "sendkey", "chars": len(text)}
            return {"ok": False, "error": str(e)[:200]}

    if text.isascii():
        _type_keys(text)
        return {"ok": True, "mode": "sendkey", "chars": len(text)}
    return {"ok": False, "error": "QGA 未就绪，中文注入需要 guest agent 支持"}
