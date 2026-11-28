#!/bin/bash
# 网页端门户 8090 端口守护进程
# 每 8 秒检测一次，服务掉线自动拉起；不主动关闭任何现有进程
BASE=/workspace/win11_remote
LOG=/tmp/portal_guard.log
PORT=8090
cd "$BASE" || exit 1

echo "[$(date '+%F %T')] 守护进程启动，监听端口 $PORT" >> "$LOG"

while true; do
  # 用端口连通性判断服务是否在线
  if ! (echo >/dev/tcp/127.0.0.1/$PORT) 2>/dev/null; then
    echo "[$(date '+%F %T')] 检测到 $PORT 掉线，正在拉起服务…" >> "$LOG"
    PORT=$PORT setsid /root/.pyenv/versions/3.11.1/bin/python app.py >> /tmp/portal_app.log 2>&1 &
    sleep 6
    if (echo >/dev/tcp/127.0.0.1/$PORT) 2>/dev/null; then
      echo "[$(date '+%F %T')] 服务已恢复" >> "$LOG"
    else
      echo "[$(date '+%F %T')] 拉起失败，稍后重试" >> "$LOG"
    fi
  fi
  sleep 8
done
