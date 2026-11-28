#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Win11 远程控制门户 v2
- 多账户：win11（管理员，进真机桌面）/ win10·win8.1·win8·win7·winxp（系统图鉴）/ 注册访客
- 个人中心、画质档位、云端磁盘、流量统计
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import time
from pathlib import Path
from urllib.parse import quote

import uvicorn
from fastapi import (FastAPI, File, Form, HTTPException, Query, Request,
                     UploadFile, WebSocket)
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles

from content import SYSTEMS, NATIVE_GROUPS, NATIVE_THIRD, resolve

BASE = Path("/workspace/win11_remote")
DISK = BASE / "disk"
CONFIG = BASE / "config.json"
USERS_F = BASE / "users.json"
NOVNC_DIR = Path("/usr/share/novnc")
VNC_HOST, VNC_PORT = "127.0.0.1", 5900
VNC_XP_HOST, VNC_XP_PORT = "127.0.0.1", 5901
COOKIE = "wb_sess"

BASE.mkdir(parents=True, exist_ok=True)
DISK.mkdir(parents=True, exist_ok=True)


def _sha(pw: str, salt: str) -> str:
    return hashlib.sha256((salt + pw).encode("utf-8")).hexdigest()


def load_cfg() -> dict:
    if CONFIG.exists():
        c = json.loads(CONFIG.read_text("utf-8"))
        if "secret" not in c:
            c["secret"] = secrets.token_hex(32)
            CONFIG.write_text(json.dumps(c, ensure_ascii=False, indent=2), "utf-8")
        return c
    c = {"user": "win11", "secret": secrets.token_hex(32)}
    CONFIG.write_text(json.dumps(c, ensure_ascii=False, indent=2), "utf-8")
    return c


CFG = load_cfg()
SECRET = CFG["secret"]


def load_users() -> dict:
    now = int(time.time())
    if USERS_F.exists():
        return json.loads(USERS_F.read_text("utf-8"))
    u = {"win11": {"pw": _sha("TantanA123", SECRET), "role": "admin", "created": now,
                   "last": 0, "logins": 0, "ver": "win11"}}
    for ver in SYSTEMS:
        if ver == "win11":
            continue
        name = "win8.1" if ver == "win81" else ver
        u[name] = {"pw": _sha(name, SECRET), "role": "system", "created": now,
                   "last": 0, "logins": 0, "ver": ver}
    USERS_F.write_text(json.dumps(u, ensure_ascii=False, indent=2), "utf-8")
    return u


USERS = load_users()


def save_users():
    USERS_F.write_text(json.dumps(USERS, ensure_ascii=False, indent=2), "utf-8")


def sign(u: str) -> str:
    return hmac.new(SECRET.encode(), u.encode(), hashlib.sha256).hexdigest()[:40]


def make_cookie(u: str) -> str:
    return f"{u}|{sign(u)}"


def user_from_cookie(raw: str | None) -> str | None:
    if not raw or "|" not in raw:
        return None
    u, s = raw.rsplit("|", 1)
    if s == sign(u) and u in USERS:
        return u
    return None


def current_user(req: Request) -> str | None:
    return user_from_cookie(req.cookies.get(COOKIE))


def role_of(u: str) -> str:
    return USERS.get(u, {}).get("role", "guest")


def home_for(u: str) -> str:
    r = role_of(u)
    if r == "admin":
        return "/desktop"
    if r == "system":
        return "/system/" + USERS[u].get("ver", "win10")
    return "/me"


app = FastAPI(title="Win11 Remote Portal")

# ------------------------------ 公共样式 ------------------------------

BASE_CSS = """
:root{--bg:#070b14;--panel:#0f1626;--line:#1f2b47;--txt:#e6edfb;--sub:#8496b8;--acc:#3b82f6;--acc2:#22d3ee}
*{box-sizing:border-box}
html,body{height:100%}
body{margin:0;background:var(--bg);color:var(--txt);font-family:"Segoe UI","PingFang SC","Microsoft YaHei",system-ui,sans-serif;-webkit-font-smoothing:antialiased}
a{color:#7db3ff;text-decoration:none}
.btn{background:#162237;border:1px solid var(--line);color:var(--txt);padding:8px 13px;border-radius:9px;font-size:12.5px;cursor:pointer;transition:.15s;display:inline-flex;align-items:center;gap:6px;font-family:inherit}
.btn:hover{background:#1d2d49;border-color:#2f4573}
.btn.pri{background:linear-gradient(180deg,#3d8bfd,#2563eb);border-color:#2563eb;font-weight:600}
.btn.sm{padding:6px 11px;font-size:11.5px;border-radius:8px}
.win{display:grid;grid-template-columns:1fr 1fr;gap:2px}
.win i{background:#4aa3ff;border-radius:2px;display:block}
"""

# ------------------------------ 登录 / 注册 ------------------------------

AUTH_CSS = BASE_CSS + """
body{min-height:100vh;display:grid;place-items:center;padding:24px 16px;
 background:radial-gradient(1100px 560px at 18% -5%,#172554 0%,#0b1020 52%,#05070f 100%)}
.card{width:min(420px,94vw);background:linear-gradient(180deg,#151d33,#101728);
 border:1px solid var(--line);border-radius:18px;padding:34px 30px 24px;box-shadow:0 26px 70px rgba(0,0,0,.6)}
.logo{display:flex;align-items:center;gap:11px;margin-bottom:8px}
.logo .win{width:26px;height:26px}
h1{font-size:19px;margin:0;font-weight:600;letter-spacing:.3px}
p.sub{color:var(--sub);font-size:12.5px;margin:8px 0 22px;line-height:1.7}
label{display:block;font-size:12px;color:var(--sub);margin:0 0 6px}
input{width:100%;padding:11px 13px;border-radius:9px;border:1px solid var(--line);
 background:#0c1322;color:var(--txt);font-size:14px;outline:none;transition:.15s;font-family:inherit}
input:focus{border-color:var(--acc);box-shadow:0 0 0 3px rgba(59,130,246,.18)}
.field{margin-bottom:14px}
button.submit{width:100%;padding:12px;border:0;border-radius:10px;cursor:pointer;
 background:linear-gradient(180deg,#3d8bfd,#2563eb);color:#fff;font-size:14.5px;font-weight:600;letter-spacing:.4px;font-family:inherit}
button.submit:hover{filter:brightness(1.08)}
.err{color:#fca5a5;font-size:12.5px;min-height:17px;margin-top:10px;text-align:center}
.hr{display:flex;align-items:center;gap:10px;color:#40507a;font-size:11px;margin:18px 0 12px}
.hr:before,.hr:after{content:"";flex:1;height:1px;background:#1c2740}
.guest{display:grid;grid-template-columns:1fr 1fr;gap:8px}
.guest a{display:block;text-align:center;padding:9px 6px;border:1px solid var(--line);
 border-radius:9px;font-size:12px;color:#a9bde0;background:#0d1524}
.guest a:hover{border-color:#3557a0;color:#cfe0ff;background:#122036}
.guest a.wide{grid-column:1/-1}
.foot{margin-top:16px;color:#5b6b8f;font-size:11px;text-align:center;line-height:1.7}
"""

LOGIN_HTML = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>登录 · Win11 远程门户</title>
<style>__CSS__</style></head><body>
<form class="card" method="post" action="/login">
  <div class="logo"><div class="win"><i></i><i></i><i></i><i></i></div><h1>Win11 远程门户</h1></div>
  <p class="sub">只有管理员账户可进入真实桌面；其余账户进入系统图鉴。</p>
  <div class="field"><label>用户名</label><input name="username" value="__USER__" placeholder="例如 win11" autocomplete="username" required autofocus></div>
  <div class="field"><label>密码</label><input name="password" type="password" placeholder="请输入密码" autocomplete="current-password" required></div>
  <button class="submit" type="submit">登 录</button>
  <div class="err">__ERR__</div>
  <div class="hr">访客账户 · 密码同用户名</div>
  <div class="guest">
    <a href="/quick/win10">Windows 10</a><a href="/quick/win81">Windows 8.1</a>
    <a href="/quick/win8">Windows 8</a><a href="/quick/win7">Windows 7</a>
    <a class="wide" href="/quick/winxp">Windows XP</a>
  </div>
  <div class="hr">还没有账户</div>
  <div style="text-align:center"><a href="/register" style="font-size:12.5px">注册新账户 →</a></div>
  <div class="foot">仅限授权访问 · 连接会被记录</div>
</form></body></html>"""

REGISTER_HTML = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>注册 · Win11 远程门户</title>
<style>__CSS__</style></head><body>
<form class="card" method="post" action="/register">
  <div class="logo"><div class="win"><i></i><i></i><i></i><i></i></div><h1>创建账户</h1></div>
  <p class="sub">新注册账户可访问个人中心与云端磁盘；远程桌面仅对管理员开放。</p>
  <div class="field"><label>用户名</label><input name="username" placeholder="2-20 位字母、数字、下划线" required autofocus></div>
  <div class="field"><label>密码</label><input name="password" type="password" placeholder="至少 6 位" required></div>
  <div class="field"><label>确认密码</label><input name="password2" type="password" placeholder="再次输入" required></div>
  <button class="submit" type="submit">注 册</button>
  <div class="err">__ERR__</div>
  <div class="foot"><a href="/">← 返回登录</a></div>
</form></body></html>"""


def render_login(err: str = "", user: str = "win11") -> str:
    return LOGIN_HTML.replace("__CSS__", AUTH_CSS).replace("__ERR__", err).replace("__USER__", user)


def render_register(err: str = "") -> str:
    return REGISTER_HTML.replace("__CSS__", AUTH_CSS).replace("__ERR__", err)


@app.get("/", response_class=HTMLResponse)
async def index(req: Request):
    u = current_user(req)
    if not u:
        return HTMLResponse(render_login())
    return RedirectResponse(home_for(u), status_code=303)


@app.post("/login")
async def login(username: str = Form(...), password: str = Form(...)):
    name = username.strip()
    key = name if name in USERS else None
    if key is None:
        rv = resolve(name)
        if rv:
            for k, v in USERS.items():
                if v.get("ver") == rv:
                    key = k
                    break
    if key is None:
        return HTMLResponse(render_login("账户不存在，请先注册", name), status_code=401)
    info = USERS[key]
    if info.get("role") != "system" and _sha(password, SECRET) != info.get("pw"):
        return HTMLResponse(render_login("用户名或密码不正确", name), status_code=401)
    info["last"] = int(time.time())
    info["logins"] = info.get("logins", 0) + 1
    save_users()
    resp = RedirectResponse(home_for(key), status_code=303)
    resp.set_cookie(COOKIE, make_cookie(key), httponly=True, samesite="lax", max_age=86400 * 7)
    return resp


@app.get("/quick/{ver}")
async def quick(ver: str):
    rv = resolve(ver)
    if not rv:
        return RedirectResponse("/", status_code=303)
    for k, v in USERS.items():
        if v.get("ver") == rv and v.get("role") == "system":
            resp = RedirectResponse(f"/system/{rv}", status_code=303)
            resp.set_cookie(COOKIE, make_cookie(k), httponly=True, samesite="lax", max_age=86400)
            return resp
    return RedirectResponse("/", status_code=303)


@app.get("/register", response_class=HTMLResponse)
async def register_page():
    return HTMLResponse(render_register())


@app.post("/register")
async def register(username: str = Form(...), password: str = Form(...), password2: str = Form(...)):
    name = username.strip()
    if not re.fullmatch(r"[A-Za-z0-9_.\-]{2,20}", name):
        return HTMLResponse(render_register("用户名需为 2-20 位字母、数字、下划线、点或横线"), status_code=400)
    if resolve(name) or name.lower() in {k.lower() for k in USERS}:
        return HTMLResponse(render_register("该名称由系统保留，请直接登录或换一个"), status_code=400)
    if len(password) < 6:
        return HTMLResponse(render_register("密码至少 6 位"), status_code=400)
    if password != password2:
        return HTMLResponse(render_register("两次输入的密码不一致"), status_code=400)
    USERS[name] = {"pw": _sha(password, SECRET), "role": "guest", "created": int(time.time()),
                   "last": int(time.time()), "logins": 1}
    save_users()
    resp = RedirectResponse("/me", status_code=303)
    resp.set_cookie(COOKIE, make_cookie(name), httponly=True, samesite="lax", max_age=86400 * 7)
    return resp


@app.get("/logout")
async def logout():
    resp = RedirectResponse("/", status_code=303)
    resp.delete_cookie(COOKIE)
    return resp


# ------------------------------ 远程桌面 ------------------------------

DESK_CSS = BASE_CSS + """
html,body{overflow:hidden}
header{height:50px;display:flex;align-items:center;gap:11px;padding:0 13px;
 background:linear-gradient(180deg,#0e1729,#0a111e);border-bottom:1px solid var(--line);position:relative;z-index:20}
.brand{display:flex;align-items:center;gap:9px;font-size:13.5px;font-weight:600;white-space:nowrap}
.brand .win{width:17px;height:17px}
.dot{width:7px;height:7px;border-radius:50%;background:#22c55e;box-shadow:0 0 8px #22c55e;flex:0 0 auto}
.dot.off{background:#ef4444;box-shadow:0 0 8px #ef4444}
.status{font-size:11.5px;color:var(--sub);display:flex;align-items:center;gap:7px;white-space:nowrap}
.spacer{flex:1}
main{display:flex;height:calc(100vh - 50px);min-height:0}
#stage{flex:1;position:relative;background:#000;min-width:0}
iframe{width:100%;height:100%;border:0;display:block;background:#000}
#veil{position:absolute;inset:0;display:grid;place-items:center;align-content:center;gap:12px;background:#05070d;color:var(--sub);
 font-size:13px;transition:.45s;z-index:5}
#veil.hide{opacity:0;pointer-events:none}
.spin{width:26px;height:26px;border:2.5px solid #1f2b47;border-top-color:#3b82f6;border-radius:50%;animation:sp .8s linear infinite}
@keyframes sp{to{transform:rotate(360deg)}}
aside{width:0;overflow:hidden;transition:width .22s ease;background:var(--panel);border-left:1px solid var(--line);display:flex;flex-direction:column}
aside.open{width:340px}
.ah{padding:12px 14px;border-bottom:1px solid var(--line);display:flex;align-items:center;justify-content:space-between;font-size:12.5px;color:var(--sub)}
.ah b{color:var(--txt);font-size:13px}
.disk{flex:1;overflow:auto;padding:6px 8px}
.item{display:flex;align-items:center;gap:8px;padding:9px;border-radius:8px;font-size:12.5px}
.item:hover{background:#152036}
.item .nm{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.item .sz{color:var(--sub);font-size:11px}
.dz{margin:8px;border:1.5px dashed #2b3d61;border-radius:10px;padding:14px;text-align:center;color:var(--sub);font-size:12px;cursor:pointer}
.dz.hl{border-color:var(--acc);background:#0f1c33}
.empty{color:#4d5c78;font-size:12px;text-align:center;padding:22px 10px;line-height:1.8}
.pop{position:absolute;top:54px;right:130px;width:296px;background:#101a2c;border:1px solid #24345a;
 border-radius:13px;padding:14px;box-shadow:0 20px 50px rgba(0,0,0,.6);display:none;z-index:30}
.pop.show{display:block}
.pop h4{margin:0 0 9px;font-size:12px;color:var(--sub);font-weight:600;letter-spacing:.4px}
.seg{display:flex;gap:6px;margin-bottom:9px}
.seg button{flex:1;padding:7px 4px;border-radius:8px;border:1px solid var(--line);background:#0c1322;
 color:#a9bde0;font-size:11.5px;cursor:pointer;font-family:inherit}
.seg button.on{background:#1d4ed8;border-color:#2563eb;color:#fff;font-weight:600}
.hint{color:#5d6d90;font-size:10.5px;line-height:1.6;margin:0 0 12px}
#tip{position:fixed;bottom:18px;left:50%;transform:translateX(-50%);background:#16233a;border:1px solid var(--line);
 padding:9px 16px;border-radius:9px;font-size:12.5px;opacity:0;transition:.25s;pointer-events:none;z-index:99}
#tip.show{opacity:1}
@media (max-width:780px){.brand{font-size:11.5px}.status{display:none}aside.open{width:min(88vw,340px)}header{gap:7px}.btn.sm{padding:6px 8px}}
"""

DESK_HTML = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Win11 远程桌面</title>
<style>__CSS__</style></head><body>
<header>
  <div class="brand"><div class="win"><i></i><i></i><i></i><i></i></div>Windows 11 · 远程桌面</div>
  <div class="status"><span class="dot" id="dot"></span><span id="stx">连接中…</span></div>
  <div class="spacer"></div>
  <button class="btn sm" onclick="togglePop()">画质</button>
  <button class="btn sm" onclick="toggleDisk()">云端磁盘</button>
  <button class="btn sm" onclick="fs()">全屏</button>
  <a class="btn sm" href="/me">个人中心</a>
  <a class="btn sm" href="/logout">退出</a>
</header>
<main>
  <div id="stage">
    <iframe id="vnc"></iframe>
    <div id="veil"><div class="spin"></div><div>正在建立桌面连接…</div></div>
  </div>
  <aside id="panel">
    <div class="ah"><b>云端磁盘</b><span id="usage">—</span></div>
    <div class="dz" id="dz">点击或拖拽文件到此处上传</div>
    <div class="disk" id="list"><div class="empty">加载中…</div></div>
  </aside>
</main>
<div class="pop" id="pop">
  <h4>画面档位</h4>
  <div class="seg" id="qseg">
    <button data-q="flow">流畅</button><button data-q="bal">均衡</button>
    <button data-q="hd">高清</button><button data-q="raw">原画</button>
  </div>
  <div class="hint" id="qhint"></div>
  <h4>缩放方式</h4>
  <div class="seg" id="rseg">
    <button data-r="scale">自适应</button><button data-r="off">1:1 原始</button>
  </div>
  <div class="hint">自适应适合手机与小屏；1:1 适合大屏精确定位。</div>
  <button class="btn" style="width:100%;justify-content:center" onclick="reconnect()">重新连接</button>
</div>
<input type="file" id="fpick" multiple hidden>
<div id="tip"></div>
<script>
const Q={flow:{q:2,c:9,t:'低带宽优先，牺牲清晰度换流畅'},bal:{q:6,c:6,t:'默认，清晰与流畅平衡'},
         hd:{q:8,c:2,t:'清晰优先，适合宽带有余量'},raw:{q:9,c:0,t:'不做有损压缩，最清晰也最吃带宽'}};
let S={q:localStorage.getItem('wq')||'bal',r:localStorage.getItem('wr')||'scale'};
const $=s=>document.querySelector(s);
function tip(t){const e=$('#tip');e.textContent=t;e.classList.add('show');clearTimeout(e._t);e._t=setTimeout(()=>e.classList.remove('show'),2000);}
function build(){
  const p=Q[S.q], u=new URLSearchParams({autoconnect:'1',path:'ws',quality:p.q,compression:p.c,
    resize:S.r,reconnect:'1',show_dot:'0'});
  $('#vnc').src='/novnc/vnc.html?'+u.toString();
}
function mark(){
  document.querySelectorAll('#qseg button').forEach(b=>b.classList.toggle('on',b.dataset.q===S.q));
  document.querySelectorAll('#rseg button').forEach(b=>b.classList.toggle('on',b.dataset.r===S.r));
  $('#qhint').textContent=Q[S.q].t;
}
document.querySelectorAll('#qseg button').forEach(b=>b.onclick=()=>{S.q=b.dataset.q;localStorage.setItem('wq',S.q);mark();build();tip('档位：'+b.textContent);});
document.querySelectorAll('#rseg button').forEach(b=>b.onclick=()=>{S.r=b.dataset.r;localStorage.setItem('wr',S.r);mark();build();tip('缩放：'+b.textContent);});
function togglePop(){$('#pop').classList.toggle('show');}
function toggleDisk(){const a=$('#panel');a.classList.toggle('open');if(a.classList.contains('open'))loadFiles();}
function fs(){const s=$('#stage');if(!document.fullscreenElement){s.requestFullscreen&&s.requestFullscreen();}else{document.exitFullscreen();}}
function reconnect(){$('#veil').classList.remove('hide');$('#pop').classList.remove('show');build();}
$('#vnc').onload=()=>{setTimeout(()=>$('#veil').classList.add('hide'),800);
  try{const d=$('#vnc').contentDocument,st=d.createElement('style');
    st.textContent='#noVNC_control_bar_handle{opacity:.12;transition:opacity .3s}#noVNC_control_bar_handle:hover{opacity:.85}';
    d.head.appendChild(st);}catch(e){}};
async function loadFiles(){
  const j=await (await fetch('/api/files')).json();
  $('#usage').textContent=j.used+' / '+j.total;
  const l=$('#list');
  if(!j.items.length){l.innerHTML='<div class="empty">磁盘为空<br>上传的文件保存在独立目录 disk/</div>';return;}
  l.innerHTML=j.items.map(f=>`<div class="item"><span>${f.dir?'📁':'📄'}</span>
    <span class="nm">${f.name}</span><span class="sz">${f.size}</span>
    <a href="/api/download?name=${encodeURIComponent(f.name)}">下载</a>
    <a href="javascript:del('${encodeURIComponent(f.name)}')" style="color:#f08a8a">删</a></div>`).join('');
}
async function del(n){if(!confirm('删除该文件？'))return;await fetch('/api/files?name='+n,{method:'DELETE'});loadFiles();tip('已删除');}
$('#dz').onclick=()=>$('#fpick').click();
$('#fpick').onchange=e=>{upload(e.target.files);e.target.value='';};
const dz=$('#dz');
['dragenter','dragover'].forEach(t=>dz.addEventListener(t,e=>{e.preventDefault();dz.classList.add('hl');}));
['dragleave','drop'].forEach(t=>dz.addEventListener(t,e=>{e.preventDefault();dz.classList.remove('hl');}));
dz.addEventListener('drop',e=>{if(e.dataTransfer.files.length)upload(e.dataTransfer.files);});
async function upload(files){
  const fd=new FormData();for(const f of files)fd.append('files',f);tip('上传中…');
  const r=await fetch('/api/upload',{method:'POST',body:fd});
  r.ok?(tip('上传完成'),loadFiles()):tip('上传失败');
}
async function poll(){
  if(document.hidden)return;
  try{const j=await (await fetch('/api/status')).json();
    $('#dot').className='dot'+(j.vnc?'':' off');
    $('#stx').textContent=j.vnc?('已连接 · 1024×768 · '+j.kbps+' KB/s'):'虚拟机未运行';
  }catch(e){$('#dot').className='dot off';$('#stx').textContent='服务异常';}
}
mark();build();poll();setInterval(poll,6000);
</script></body></html>"""


@app.get("/desktop", response_class=HTMLResponse)
async def desktop(req: Request, vm: str = "win11"):
    u = current_user(req)
    if not u:
        return RedirectResponse("/", status_code=303)
    if vm == "xp":
        # Windows XP 实例：所有已登录账户均可使用
        page_x = (BASE / "desk_page.html")
        html_x = (page_x.read_text(encoding="utf-8") if page_x.exists()
                  else DESK_HTML.replace("__CSS__", DESK_CSS))
        html_x = html_x.replace("<title>Windows 11 · 远程桌面</title>",
                                "<title>Windows XP · 远程桌面</title>")
        html_x = html_x.replace("<span>Windows 11 · 远程桌面</span>",
                                "<span>Windows XP · 远程桌面</span>")
        return HTMLResponse(html_x, headers={"Cache-Control": "no-store"})
    if role_of(u) != "admin":
        return RedirectResponse(home_for(u), status_code=303)
    page = (BASE / "desk_page.html")
    if page.exists():
        html = page.read_text(encoding="utf-8")
    else:
        html = DESK_HTML.replace("__CSS__", DESK_CSS)
    return HTMLResponse(html, headers={"Cache-Control": "no-store"})


# ------------------------------ 系统图鉴 ------------------------------

SYS_CSS = BASE_CSS + """
.wrap{max-width:940px;margin:0 auto;padding:0 0 60px}
.top{display:flex;align-items:center;gap:12px;padding:14px 20px;border-bottom:1px solid var(--line);
 background:rgba(10,16,28,.94);position:sticky;top:0;backdrop-filter:blur(8px);z-index:9}
.top .win{width:17px;height:17px}
.top b{font-size:13.5px}
.hero{margin:22px 20px 0;border-radius:18px;padding:30px 26px;position:relative;overflow:hidden;color:#fff}
.hero:after{content:"";position:absolute;inset:0;background:radial-gradient(600px 200px at 90% -20%,rgba(255,255,255,.35),transparent 60%)}
.hero h2{margin:0;font-size:30px;letter-spacing:.5px;position:relative}
.hero .cd{opacity:.88;font-size:13px;margin-top:6px;position:relative}
.hero .bd{display:inline-block;margin-top:14px;background:rgba(0,0,0,.28);border:1px solid rgba(255,255,255,.28);
 padding:4px 11px;border-radius:99px;font-size:11.5px;position:relative}
.meta{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin:16px 20px 0}
.meta div{background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:12px 14px}
.meta span{display:block;font-size:11px;color:var(--sub);margin-bottom:5px}
.meta b{font-size:12.5px;font-weight:500;line-height:1.55}
.sec{margin:20px 20px 0;background:var(--panel);border:1px solid var(--line);border-radius:16px;padding:20px 22px}
.sec h3{margin:0 0 12px;font-size:14px;letter-spacing:.3px}
.sec p{margin:0;color:#b6c6e2;font-size:13px;line-height:1.95}
.plist{list-style:none;padding:0;margin:0}
.plist li{display:flex;gap:14px;padding:11px 0;border-bottom:1px dashed #1b2740;font-size:12.5px;line-height:1.75}
.plist li:last-child{border:0}
.plist i{font-style:normal;color:#7db3ff;flex:0 0 62px;font-size:11.5px;padding-top:2px}
.tl{display:flex;flex-wrap:wrap;gap:8px}
.tl span{font-size:11.5px;color:#a9bde0;background:#0d1524;border:1px solid var(--line);padding:5px 11px;border-radius:99px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px;margin:12px 20px 0}
.gc{border-radius:14px;padding:15px;color:#fff;position:relative;overflow:hidden;min-height:92px;
 display:flex;flex-direction:column;justify-content:flex-end;font-size:13px;font-weight:600}
.gc small{font-weight:400;opacity:.85;font-size:11px;margin-top:3px}
.gc .tick{position:absolute;top:9px;right:11px;font-size:10px;background:rgba(0,0,0,.3);padding:2px 8px;border-radius:99px}
"""


def render_system(ver: str) -> str:
    s = SYSTEMS[ver]
    pts = "".join(f"<li><i>{k}</i><span>{v}</span></li>" for k, v in s["points"])
    tl = "".join(f"<span>{x}</span>" for x in s["timeline"])
    others = "".join(
        f'<a class="gc" href="/system/{k}" style="background:{v["accent"]}">'
        f'<span class="tick">{v["badge"]}</span>{v["name"]}<small>{v["release"]}</small></a>'
        for k, v in SYSTEMS.items() if k != ver)
    return f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>{s['name']} · 系统图鉴</title>
<style>{SYS_CSS}</style></head><body>
<div class="top"><div class="win"><i></i><i></i><i></i><i></i></div><b>系统图鉴</b>
<span style="flex:1"></span><a class="btn sm pri" href="/desktop?vm=xp">进入 Windows XP 桌面</a><a class="btn sm" href="/native">原生应用</a><a class="btn sm" href="/me">个人中心</a><a class="btn sm" href="/logout">退出</a></div>
<div class="wrap">
  <div class="hero" style="background:{s['accent']}">
    <h2>{s['name']}</h2><div class="cd">代号 {s['codename']}</div><div class="bd">{s['badge']}</div>
  </div>
  <div class="meta">
    <div><span>发布时间</span><b>{s['release']}</b></div>
    <div><span>内核版本</span><b>{s['kernel']}</b></div>
    <div><span>构建号</span><b>{s['build']}</b></div>
    <div><span>支持状态</span><b>{s['support']}</b></div>
  </div>
  <div class="sec"><h3>概述</h3><p>{s['desc']}</p></div>
  <div class="sec"><h3>要点</h3><ul class="plist">{pts}</ul></div>
  <div class="sec"><h3>时间线</h3><div class="tl">{tl}</div></div>
  <div class="sec"><h3>真机体验</h3>
    <p style="margin:0 0 12px;font-size:13px;line-height:1.8;color:var(--sub)">
      本平台已部署独立的 <b style="color:#9dc4ff">Windows XP</b> 虚拟机实例（SP3 纯净/极简版，
      1024×768、1 核 1G、Intel HD Audio 声卡），点击下方按钮即可进入真实 XP 桌面。
    </p>
    <a class="btn pri" href="/desktop?vm=xp">进入 Windows XP 远程桌面 →</a>
  </div>
  <div style="margin:24px 20px 6px;font-size:13px;color:#8496b8">其他版本</div>
  <div class="grid">{others}</div>
  <div style="text-align:center;margin-top:28px;font-size:12px;color:#4d5c78">当前账户为图鉴账户，无法进入 Windows 11 桌面（Windows XP 桌面可用）</div>
</div></body></html>"""


@app.get("/system/{ver}", response_class=HTMLResponse)
async def system_page(ver: str, req: Request):
    if not current_user(req):
        return RedirectResponse("/", status_code=303)
    rv = resolve(ver) or ver
    if rv not in SYSTEMS:
        return RedirectResponse("/me", status_code=303)
    return HTMLResponse(render_system(rv))


# ------------------------------ Windows 原生应用 ------------------------------

NATIVE_EXTRA_CSS = """
.ncat{margin:18px 20px 0;background:var(--panel);border:1px solid var(--line);border-radius:16px;overflow:hidden}
.ncat .ch{padding:14px 20px;color:#fff;font-size:15px;font-weight:600}
.ncat .ch small{font-weight:400;opacity:.85;font-size:11.5px;margin-left:8px}
.nlist{padding:8px 14px 15px;display:grid;grid-template-columns:repeat(auto-fill,minmax(232px,1fr));gap:10px}
.nitem{background:#0c1424;border:1px solid var(--line);border-radius:11px;padding:12px 13px;cursor:pointer;transition:.15s}
.nitem:hover{border-color:#2f4573;background:#101b30;transform:translateY(-1px)}
.nitem b{font-size:12.5px;display:block}
.nitem code{display:block;font-size:11px;color:#7fd3ff;font-family:Consolas,monospace;margin:5px 0 6px;word-break:break-all}
.nitem span{font-size:11px;color:var(--sub);line-height:1.5;display:block}
.third td:first-child{color:#9dc4ff;white-space:nowrap;font-weight:600}
.third td{font-size:12.5px;line-height:1.7}
"""

NATIVE_JS = """
function cp(el){
  var t=decodeURIComponent(el.getAttribute('data-c'));
  if(navigator.clipboard&&navigator.clipboard.writeText){
    navigator.clipboard.writeText(t).then(function(){tip('已复制：'+t)},function(){fallback(t)});
  }else{fallback(t)}
}
function fallback(t){
  var a=document.createElement('textarea');a.value=t;document.body.appendChild(a);
  a.select();try{document.execCommand('copy');tip('已复制：'+t)}catch(e){alert(t)}
  document.body.removeChild(a);
}
function tip(m){
  var x=document.getElementById('ntip');x.textContent=m;x.style.opacity=1;
  clearTimeout(window._nt);window._nt=setTimeout(function(){x.style.opacity=0},1800);
}
"""


def render_native() -> str:
    cats = ""
    total = 0
    for g in NATIVE_GROUPS:
        total += len(g["items"])
        items = "".join(
            f'<div class="nitem" onclick="cp(this)" data-c="{quote(cmd)}">'
            f'<b>{name}</b><code>{cmd}</code><span>{desc}</span></div>'
            for name, cmd, desc in g["items"])
        cats += (f'<div class="ncat"><div class="ch" style="background:{g["accent"]}">'
                 f'{g["title"]}<small>{len(g["items"])} 项 · 点击复制命令</small></div>'
                 f'<div class="nlist">{items}</div></div>')
    third = "".join(
        f'<tr><td>{c}</td><td>{name}</td><td>{desc}</td></tr>'
        for c, name, desc in NATIVE_THIRD)
    return f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>原生应用 · Win11 门户</title>
<style>{SYS_CSS}{NATIVE_EXTRA_CSS}</style></head><body>
<div class="top"><div class="win"><i></i><i></i><i></i><i></i></div><b>Windows 原生应用</b>
<span style="flex:1"></span><a class="btn sm" href="/desktop">远程桌面</a>
<a class="btn sm" href="/native">原生应用</a><a class="btn sm" href="/me">个人中心</a><a class="btn sm" href="/logout">退出</a></div>
<div class="wrap">
  <div class="hero" style="background:linear-gradient(135deg,#0a5cff 0%,#25c2ff 55%,#7ef0d4 100%)">
    <h2>Windows 原生应用综述</h2><div class="cd">系统内置组件 · 直接调用 Windows API</div>
    <div class="bd">{total} 项内置工具 · {len(NATIVE_THIRD)} 类第三方原生软件</div>
  </div>
  <div class="sec"><h3>关于原生应用</h3>
    <p>原生应用（Native Application）指专为 Windows 平台编译、直接调用 Win32 / WinRT 系统 API 的软件，
    与依赖运行时的跨平台应用相对。它们启动快、系统集成深、可直接访问文件系统、注册表与硬件加速接口。
    下方清单覆盖系统管理、网络、多媒体、办公与安全维护等类别；点击任意条目即可复制其启动命令，
    粘贴到「远程桌面 → 工具 → 运行」或 Win+R 中执行。</p>
  </div>
  {cats}
  <div class="sec"><h3>常见第三方原生应用</h3>
    <table class="third"><thead><tr><th style="width:120px">类别</th><th style="width:300px">代表软件</th><th>原生特性</th></tr></thead>
    <tbody>{third}</tbody></table>
  </div>
  <div style="text-align:center;margin:24px 20px;font-size:12px;color:#4d5c78">命令清单来自《Windows 原生应用软件综述》· 文档已存入云端磁盘</div>
</div>
<div id="ntip" style="position:fixed;left:50%;bottom:34px;transform:translateX(-50%);background:#162237;border:1px solid #2f4573;
 padding:9px 18px;border-radius:10px;font-size:12.5px;opacity:0;transition:.2s;pointer-events:none;z-index:99"></div>
<script>{NATIVE_JS}</script></body></html>"""


@app.get("/native", response_class=HTMLResponse)
async def native_page(req: Request):
    if not current_user(req):
        return RedirectResponse("/", status_code=303)
    return HTMLResponse(render_native())


# ------------------------------ 音频与空间音效 ------------------------------

AUDIO_CSS_EXTRA = """
.drv{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));gap:14px}
.drvb{border:1px solid var(--line);border-radius:14px;padding:16px;background:linear-gradient(160deg,#111c33,#0a1120);
 display:flex;flex-direction:column;gap:8px}
.drvb h4{margin:0;font-size:14px}
.drvb p{margin:0;font-size:12px;color:var(--sub);line-height:1.75;flex:1}
.drvb .tagline{font-size:11px;color:#7fd3ff;border:1px solid #1f4a6b;border-radius:99px;padding:2px 9px;align-self:flex-start}
.dolby{background:linear-gradient(135deg,#1a1030 0%,#2a1b4d 45%,#3b2360 100%);border:1px solid #4a2f7a}
.dolby .gc{background:linear-gradient(135deg,#3b1f7a,#8b3fd4)!important}
.eq{display:flex;gap:3px;align-items:flex-end;height:34px;margin:6px 0 2px}
.eq i{width:5px;background:linear-gradient(180deg,#5ee7ff,#7c3aed);border-radius:3px;animation:eqb 1.1s ease-in-out infinite}
.eq i:nth-child(2){animation-delay:.12s}.eq i:nth-child(3){animation-delay:.24s}
.eq i:nth-child(4){animation-delay:.36s}.eq i:nth-child(5){animation-delay:.48s}
@keyframes eqb{0%,100%{height:8px}50%{height:32px}}
"""

AUDIO_DRIVERS = [
    {
        "name": "VB-CABLE 虚拟声卡",
        "file": "VB-CABLE虚拟声卡驱动Pack46.zip",
        "tag": "推荐 · 虚拟 7.1 输出",
        "desc": "VB-Audio 官方虚拟音频线缆（个人免费）。装完后可把虚拟声卡设为默认输出，"
                "远程使用时可做回声消除、录音与多路输出，也可挂载虚拟麦克风。",
    },
    {
        "name": "Windows 内置 Intel HD 通用驱动",
        "file": "",
        "tag": "免下载 · 设备管理器内更新",
        "desc": "虚拟机已挂载 Intel HD Audio (HDA) 声卡。打开「设备管理器 → 音频输入和输出 →"
                " Intel(R) HD Audio → 更新驱动程序 → 在 Windows 更新上搜索」即可自动装好官方通用驱动。",
    },
    {
        "name": "杜比全景声 for Headphones",
        "file": "",
        "tag": "Microsoft Store · 免费",
        "desc": "微软商店官方空间音效应用，配合耳机可开启杜比全景声虚拟多声道；"
                "安装后可在「设置 → 声音 → 空间音效」里选择杜比全景声 / Windows Sonic。",
        "link": "https://www.microsoft.com/store/apps/9NBJ8W0PBXKS",
    },
    {
        "name": "Windows Sonic 空间音效",
        "file": "",
        "tag": "Microsoft Store · 免费",
        "desc": "微软自研空间音效方案，支持 HRTF 头部追踪与多声道虚拟化，"
                "在网页远程场景下配合虚拟声卡使用效果最佳。",
        "link": "https://www.microsoft.com/store/apps/9N6CVJCS3KW2",
    },
]


def render_audio(u: str) -> str:
    cards = []
    for d in AUDIO_DRIVERS:
        if d["file"]:
            fname = d["file"]
            exists = (DISK / fname).is_file()
            if exists:
                btn = (f'<a class="btn sm pri" href="/api/download?name={quote(fname)}">下载安装包</a>')
            else:
                btn = '<span class="tag">准备中</span>'
        else:
            btn = (f'<a class="btn sm pri" href="{d["link"]}" target="_blank" rel="noopener">前往官方页面</a>'
                   if d.get("link") else '<span class="tag">系统内置</span>')
        cards.append(
            f'<div class="drvb"><span class="tagline">{d["tag"]}</span><h4>{d["name"]}</h4>'
            f'<p>{d["desc"]}</p>{btn}</div>')
    eq = "".join("<i></i>" for _ in range(5))
    return f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>音频与空间音效 · Win11 门户</title>
<style>{ME_CSS + AUDIO_CSS_EXTRA}</style></head><body>
<div class="top"><div class="win"><i></i><i></i><i></i><i></i></div><b>音频与空间音效</b>
<span style="flex:1"></span><a class="btn sm" href="/desktop">远程桌面</a>
<a class="btn sm" href="/native">原生应用</a><a class="btn sm" href="/me">个人中心</a><a class="btn sm" href="/logout">退出</a></div>
<div class="wrap">
  <div class="prof" style="align-items:center">
    <div class="ava">♪</div>
    <div><h2>专属音频通道</h2>
      <div class="tags"><span class="tag a">当前用户：{u}</span>
        <span class="tag">声卡：Intel HD Audio (ich9-hda)</span>
        <span class="tag">编解码器：HDA Duplex</span>
        <span class="tag">采样率：44.1 / 48 kHz</span>
        <span class="tag">输出：立体声 / 虚拟 7.1</span></div>
      <div class="eq">{eq}</div>
    </div>
  </div>

  <div class="sec">
    <h3>驱动与空间音效组件</h3>
    <div class="drv">{"".join(cards)}</div>
  </div>

  <div class="sec dolby">
    <h3>杜比全景声 · 使用指引</h3>
    <div class="grid">
      <div class="gc"><span class="tick">官方</span>1. 安装组件<small>下载上方虚拟声卡与杜比组件</small></div>
      <div class="gc"><span class="tick">设置</span>2. 默认输出<small>声音 → 输出设备选虚拟声卡</small></div>
      <div class="gc"><span class="tick">空间音效</span>3. 开启环绕<small>声音 → 空间音效 → 杜比全景声</small></div>
      <div class="gc"><span class="tick">网页端</span>4. 远程收听<small>浏览器端通过音频通道转发虚拟机声音</small></div>
    </div>
    <div class="note" style="margin-top:12px">
      · 网页远程采用图像帧传输，虚拟机内声音默认在虚拟机本地播放；如需在浏览器收听，请在远程桌面页
        打开「音频」开关并保持虚拟机系统音量开启。<br>
      · 杜比全景声 / Windows Sonic 需在系统内安装官方商店版本，本页提供官方入口与虚拟声卡安装包。
    </div>
  </div>
</div></body></html>"""


@app.get("/audio", response_class=HTMLResponse)
async def audio_page(req: Request):
    u = current_user(req)
    if not u:
        return RedirectResponse("/", status_code=303)
    return HTMLResponse(render_audio(u))


# ------------------------------ 个人中心 ------------------------------

ME_CSS = BASE_CSS + """
.wrap{max-width:960px;margin:0 auto;padding:0 0 60px}
.top{display:flex;align-items:center;gap:12px;padding:14px 20px;border-bottom:1px solid var(--line);
 background:rgba(10,16,28,.94);position:sticky;top:0;backdrop-filter:blur(8px);z-index:9}
.top .win{width:17px;height:17px}
.prof{display:flex;align-items:center;gap:16px;margin:22px 20px 0;background:linear-gradient(135deg,#152242,#0f1830);
 border:1px solid #24345a;border-radius:18px;padding:22px}
.ava{width:64px;height:64px;border-radius:18px;display:grid;place-items:center;font-size:26px;font-weight:700;
 background:linear-gradient(135deg,#3b82f6,#22d3ee);color:#04101f;flex:0 0 auto}
.prof h2{margin:0;font-size:20px}
.tags{margin-top:7px;display:flex;gap:7px;flex-wrap:wrap}
.tag{font-size:11px;padding:3px 9px;border-radius:99px;background:#0d1524;border:1px solid var(--line);color:#a9bde0}
.tag.a{background:#132a4d;border-color:#2f5fa8;color:#9dc4ff}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;margin:16px 20px 0}
.card{background:var(--panel);border:1px solid var(--line);border-radius:14px;padding:14px 16px}
.card span{display:block;font-size:11px;color:var(--sub);margin-bottom:6px}
.card b{font-size:14px;font-weight:600}
.sec{margin:20px 20px 0;background:var(--panel);border:1px solid var(--line);border-radius:16px;padding:18px 20px}
.sec h3{margin:0 0 14px;font-size:13.5px;letter-spacing:.3px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px}
.gc{border-radius:14px;padding:15px;color:#fff;position:relative;overflow:hidden;min-height:90px;
 display:flex;flex-direction:column;justify-content:flex-end;font-size:13px;font-weight:600}
.gc small{font-weight:400;opacity:.85;font-size:11px;margin-top:3px}
.gc .tick{position:absolute;top:9px;right:11px;font-size:10px;background:rgba(0,0,0,.3);padding:2px 8px;border-radius:99px}
form.pw{display:flex;gap:10px;flex-wrap:wrap}
form.pw input{flex:1;min-width:150px;padding:10px 12px;border-radius:9px;border:1px solid var(--line);background:#0c1322;color:var(--txt);font-size:13px;font-family:inherit}
.item{display:flex;align-items:center;gap:9px;padding:9px;border-radius:8px;font-size:12.5px}
.item:hover{background:#152036}
.item .nm{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.item .sz{color:var(--sub);font-size:11px}
.dz{margin-bottom:10px;border:1.5px dashed #2b3d61;border-radius:10px;padding:13px;text-align:center;color:var(--sub);font-size:12px;cursor:pointer}
.dz.hl{border-color:var(--acc);background:#0f1c33}
.note{font-size:11.5px;color:#5d6d90;line-height:1.75;margin-top:10px}
"""


def render_me(u: str, msg: str = "", err: str = "") -> str:
    info = USERS[u]
    role = info.get("role", "guest")
    role_name = {"admin": "管理员", "system": "图鉴账户", "guest": "注册访客"}.get(role, "访客")
    created = time.strftime("%Y-%m-%d", time.localtime(info.get("created", 0)))
    last = time.strftime("%Y-%m-%d %H:%M", time.localtime(info["last"])) if info.get("last") else "—"
    cards = "".join(
        f'<a class="gc" href="/system/{k}" style="background:{v["accent"]}">'
        f'<span class="tick">{v["badge"]}</span>{v["name"]}<small>{v["release"]}</small></a>'
        for k, v in SYSTEMS.items())
    banner = ('<a class="btn pri" href="/desktop" style="margin:16px 20px 0">进入远程桌面 →</a>'
              if role == "admin" else
              '<div class="sec" style="margin-top:16px"><div class="note" style="margin:0">'
              '当前账户没有远程桌面授权，仅可浏览系统图鉴与使用云端磁盘。如需真机桌面请使用管理员账户。</div></div>')
    desk_btn = '<a class="btn sm" href="/desktop">远程桌面</a>' if role == "admin" else ""
    audio_btn = '<a class="btn sm" href="/audio">音频与空间音效</a>'
    native_btn = '<a class="btn sm" href="/native">原生应用</a>'
    return f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>个人中心 · Win11 门户</title>
<style>{ME_CSS}</style></head><body>
<div class="top"><div class="win"><i></i><i></i><i></i><i></i></div><b>个人中心</b>
<span style="flex:1"></span>{desk_btn}{native_btn}{audio_btn}<a class="btn sm" href="/logout">退出登录</a></div>
<div class="wrap">
  <div class="prof">
    <div class="ava">{u[0].upper()}</div>
    <div><h2>{u}</h2>
      <div class="tags"><span class="tag a">{role_name}</span><span class="tag">注册于 {created}</span>
      <span class="tag">登录 {info.get('logins',0)} 次</span></div>
    </div>
  </div>
  {banner}
  <div class="cards">
    <div class="card"><span>账户角色</span><b>{role_name}</b></div>
    <div class="card"><span>最后登录</span><b style="font-size:13px">{last}</b></div>
    <div class="card"><span>桌面权限</span><b>{'已授权' if role=='admin' else '未授权'}</b></div>
  </div>
  <div class="sec"><h3>系统图鉴</h3><div class="grid">{cards}</div>
    <div class="note">收录 Windows 11 / 10 / 8.1 / 8 / 7 / XP 六个版本，点击查看详细介绍。</div></div>
  <div class="sec"><h3>云端磁盘</h3>
    <div class="dz" id="dz">点击或拖拽文件上传</div><div id="list"><div class="note">加载中…</div></div></div>
  <div class="sec"><h3>修改密码</h3>
    <form class="pw" method="post" action="/me/password">
      <input name="old" type="password" placeholder="当前密码" required>
      <input name="new1" type="password" placeholder="新密码（≥6 位）" required>
      <input name="new2" type="password" placeholder="确认新密码" required>
      <button class="btn pri" type="submit">保存</button>
    </form>
    <div class="note" style="color:#fca5a5">{err}</div>
    <div class="note" style="color:#86efac">{msg}</div>
  </div>
</div>
<input type="file" id="fpick" multiple hidden>
<script>
const $=s=>document.querySelector(s);
async function loadFiles(){{
  const j=await (await fetch('/api/files')).json();
  const l=$('#list');
  if(!j.items.length){{l.innerHTML='<div class="note">磁盘为空</div>';return;}}
  l.innerHTML=j.items.map(f=>`<div class="item"><span>${{f.dir?'📁':'📄'}}</span>
    <span class="nm">${{f.name}}</span><span class="sz">${{f.size}}</span>
    <a href="/api/download?name=${{encodeURIComponent(f.name)}}">下载</a>
    <a href="javascript:del('${{encodeURIComponent(f.name)}}')" style="color:#f08a8a">删</a></div>`).join('');
}}
async function del(n){{if(!confirm('删除该文件？'))return;await fetch('/api/files?name='+n,{{method:'DELETE'}});loadFiles();}}
$('#dz').onclick=()=>$('#fpick').click();
$('#fpick').onchange=e=>{{up(e.target.files);e.target.value='';}};
const dz=$('#dz');
['dragenter','dragover'].forEach(t=>dz.addEventListener(t,e=>{{e.preventDefault();dz.classList.add('hl');}}));
['dragleave','drop'].forEach(t=>dz.addEventListener(t,e=>{{e.preventDefault();dz.classList.remove('hl');}}));
dz.addEventListener('drop',e=>{{if(e.dataTransfer.files.length)up(e.dataTransfer.files);}});
async function up(fs){{const fd=new FormData();for(const f of fs)fd.append('files',f);
  await fetch('/api/upload',{{method:'POST',body:fd}});loadFiles();}}
loadFiles();
</script></body></html>"""


@app.get("/me", response_class=HTMLResponse)
async def me(req: Request, msg: str = "", err: str = ""):
    u = current_user(req)
    if not u:
        return RedirectResponse("/", status_code=303)
    return HTMLResponse(render_me(u, msg, err))


@app.post("/me/password")
async def change_pw(req: Request, old: str = Form(...), new1: str = Form(...), new2: str = Form(...)):
    u = current_user(req)
    if not u:
        return RedirectResponse("/", status_code=303)
    info = USERS[u]
    if info.get("role") == "system":
        return RedirectResponse("/me?err=图鉴账户不支持修改密码", status_code=303)
    if _sha(old, SECRET) != info.get("pw"):
        return RedirectResponse("/me?err=当前密码不正确", status_code=303)
    if len(new1) < 6:
        return RedirectResponse("/me?err=新密码至少 6 位", status_code=303)
    if new1 != new2:
        return RedirectResponse("/me?err=两次输入不一致", status_code=303)
    info["pw"] = _sha(new1, SECRET)
    save_users()
    return RedirectResponse("/me?msg=密码已更新", status_code=303)


# ------------------------------ 状态与文件 ------------------------------

TRAFFIC = {"bytes": 0, "last": 0, "last_t": time.time()}


def vnc_alive() -> tuple[bool, str]:
    import socket
    s = socket.socket()
    s.settimeout(1.0)
    try:
        s.connect((VNC_HOST, VNC_PORT))
        return True, s.recv(12).decode("ascii", "ignore").strip()
    except Exception:
        return False, ""
    finally:
        s.close()


@app.get("/api/status")
async def status(req: Request):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    ok, res = vnc_alive()
    now = time.time()
    dt = max(0.5, now - TRAFFIC["last_t"])
    kbps = int(max(0, TRAFFIC["bytes"] - TRAFFIC["last"]) / dt / 1024)
    TRAFFIC["last"] = TRAFFIC["bytes"]
    TRAFFIC["last_t"] = now
    return {"vnc": ok, "res": res or "RFB 003.008", "kbps": kbps}


def _human(n: float) -> str:
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024 or u == "GB":
            return f"{n:.0f}{u}" if u == "B" else f"{n:.1f}{u}"
        n /= 1024
    return f"{n:.1f}GB"


def _safe(name: str) -> Path:
    p = (DISK / name).resolve()
    if not str(p).startswith(str(DISK.resolve())):
        raise HTTPException(400, "bad path")
    return p


@app.get("/api/files")
async def files(req: Request):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    items = []
    for p in sorted(DISK.iterdir(), key=lambda x: (x.is_file(), x.name.lower())):
        st = p.stat()
        items.append({"name": p.name, "dir": p.is_dir(),
                      "size": "—" if p.is_dir() else _human(st.st_size), "mtime": int(st.st_mtime)})
    du = shutil.disk_usage(str(DISK))
    return {"items": items, "used": _human(du.used), "total": _human(du.total)}


@app.post("/api/upload")
async def upload(req: Request, files: list[UploadFile] = File(...)):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    saved = []
    for f in files:
        name = os.path.basename(f.filename or "unnamed")
        dst = _safe(name)
        with dst.open("wb") as out:
            while chunk := await f.read(1 << 20):
                out.write(chunk)
        saved.append(name)
    return {"ok": True, "saved": saved}


@app.get("/api/download")
async def download(req: Request, name: str = Query(...)):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    p = _safe(name)
    if not p.is_file():
        raise HTTPException(404, "not found")
    return FileResponse(str(p), filename=p.name)


@app.delete("/api/files")
async def delete(req: Request, name: str = Query(...)):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    p = _safe(name)
    if p.is_dir():
        shutil.rmtree(p, ignore_errors=True)
    elif p.exists():
        p.unlink()
    return {"ok": True}



# ------------------------------ 远程注入 / 实时统计 ------------------------------

import inject  # noqa: E402

_QGA = {"on": False, "t": 0.0}


def qga_ready() -> bool:
    now = time.time()
    if now - _QGA["t"] < 8:
        return _QGA["on"]
    _QGA["t"] = now
    try:
        _QGA["on"] = inject.qga_ok(2.5)
    except Exception:
        _QGA["on"] = False
    return _QGA["on"]


@app.post("/api/key")
async def api_key(req: Request):
    if not current_user(req):
        return JSONResponse({"ok": False, "error": "unauthorized"}, status_code=401)
    try:
        body = await req.json()
    except Exception:
        body = {}
    combo = (body.get("combo") or "").strip()
    try:
        r = await asyncio.to_thread(inject.send_combo, combo)
        return r
    except ValueError as e:
        return JSONResponse({"ok": False, "error": str(e)}, status_code=400)
    except Exception as e:
        return JSONResponse({"ok": False, "error": str(e)[:200]}, status_code=500)


@app.post("/api/type")
async def api_type(req: Request):
    if not current_user(req):
        return JSONResponse({"ok": False, "error": "unauthorized"}, status_code=401)
    try:
        body = await req.json()
    except Exception:
        body = {}
    text = body.get("text") or ""
    if len(text) > 20000:
        return JSONResponse({"ok": False, "error": "文本过长（上限 20000 字符）"}, status_code=400)
    try:
        r = await asyncio.to_thread(inject.type_text, text)
        return r
    except Exception as e:
        return JSONResponse({"ok": False, "error": str(e)[:200]}, status_code=500)


LAST = {"bytes": 0, "t": time.time()}


@app.get("/api/stats")
async def api_stats(req: Request):
    if not current_user(req):
        return JSONResponse({"error": "unauthorized"}, status_code=401)
    ok, res = vnc_alive()
    now = time.time()
    dt = max(0.2, now - LAST["t"])
    delta = max(0, TRAFFIC["bytes"] - LAST["bytes"])
    LAST["bytes"] = TRAFFIC["bytes"]
    LAST["t"] = now
    return {
        "vnc": ok,
        "res": "1280×800",
        "delta": delta,
        "kbps": int(delta / dt / 1024),
        "qga": qga_ready(),
    }


MANIFEST = {
    "name": "Windows 11 远程桌面",
    "short_name": "Win11 远程",
    "start_url": "/desktop",
    "display": "standalone",
    "background_color": "#080d16",
    "theme_color": "#0a0f1a",
    "icons": [{
        "src": "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAxOTIgMTkyIj48cmVjdCB3aWR0aD0iMTkyIiBoZWlnaHQ9IjE5MiIgcng9IjM4IiBmaWxsPSIjMGExMTFlIi8+PGcgZmlsbD0iIzNmOGNmYyI+PHJlY3QgeD0iNDYiIHk9IjQ2IiB3aWR0aD0iNDQiIGhlaWdodD0iNDQiIHJ4PSI1Ii8+PHJlY3QgeD0iMTAyIiB5PSI0NiIgd2lkdGg9IjQ0IiBoZWlnaHQ9IjQ0IiByeD0iNSIvPjxyZWN0IHg9IjQ2IiB5PSIxMDIiIHdpZHRoPSI0NCIgaGVpZ2h0PSI0NCIgcng9IjUiLz48cmVjdCB4PSIxMDIiIHk9IjEwMiIgd2lkdGg9IjQ0IiBoZWlnaHQ9IjQ0IiByeD0iNSIvPjwvZz48L3N2Zz4=",
        "sizes": "192x192",
        "type": "image/svg+xml",
    }],
}


@app.get("/manifest.json")
async def manifest():
    return JSONResponse(MANIFEST, headers={"Cache-Control": "public, max-age=3600"})


# ------------------------------ VNC 转发 ------------------------------

async def _vnc_bridge(websocket: WebSocket, host: str, port: int):
    sub = "binary" if "binary" in (websocket.headers.get("sec-websocket-protocol") or "") else None
    await websocket.accept(subprotocol=sub)
    try:
        reader, writer = await asyncio.open_connection(host, port)
    except Exception:
        await websocket.close(code=1011)
        return

    async def tcp_to_ws():
        try:
            while True:
                data = await reader.read(65536)
                if not data:
                    break
                TRAFFIC["bytes"] += len(data)
                await websocket.send_bytes(data)
        except Exception:
            pass
        finally:
            try:
                await websocket.close()
            except Exception:
                pass

    async def ws_to_tcp():
        try:
            while True:
                msg = await websocket.receive()
                if msg["type"] == "websocket.disconnect":
                    break
                b = msg.get("bytes")
                if b:
                    writer.write(b)
                    await writer.drain()
        except Exception:
            pass
        finally:
            try:
                writer.close()
            except Exception:
                pass

    await asyncio.gather(tcp_to_ws(), ws_to_tcp())


@app.websocket("/ws")
async def ws_proxy(websocket: WebSocket):
    if not user_from_cookie(websocket.cookies.get(COOKIE)):
        await websocket.close(code=1008)
        return
    await _vnc_bridge(websocket, VNC_HOST, VNC_PORT)


@app.websocket("/ws-xp")
async def ws_proxy_xp(websocket: WebSocket):
    if not user_from_cookie(websocket.cookies.get(COOKIE)):
        await websocket.close(code=1008)
        return
    await _vnc_bridge(websocket, VNC_XP_HOST, VNC_XP_PORT)


if NOVNC_DIR.exists():
    app.mount("/novnc", StaticFiles(directory=str(NOVNC_DIR), html=True), name="novnc")


if __name__ == "__main__":
    PORT_NUM = int(os.environ.get("PORT", "8090"))
    uvicorn.run(app, host="0.0.0.0", port=PORT_NUM, log_level="warning", ws_ping_interval=None)
