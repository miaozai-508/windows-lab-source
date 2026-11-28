#!/usr/bin/env bash
# monitor-long.sh — 静默监控 Windows 安装直到结束，不打扰用户
cd /workspace/win11_deploy || exit 1
mkdir -p shots3
prev=""
last_change=0
for i in $(seq 1 60); do
  ts=$(date +%H:%M:%S)
  vncdotool -s 127.0.0.1::5900 capture "shots3/t_$i.png" >/dev/null 2>&1
  h=$(md5sum "shots3/t_$i.png" 2>/dev/null | cut -d' ' -f1)
  ds=$(qemu-img info -U win11.qcow2 2>/dev/null | awk -F': ' '/disk size/{print $2}')
  cpu=$(ps -o pcpu= -p $(ps -eo pid=,comm= | awk '$2 ~ /^qemu-system-x86$/ {print $1}' | head -1) 2>/dev/null | tr -d ' ')
  running=$(ps -eo comm= | grep -c '^qemu-system-x86$')
  if [ "$h" != "$prev" ]; then last_change=$i; fi
  echo "$ts #$i hash=${h:0:8} disk=${ds:-?} cpu=${cpu:-0} qemu=$running stable=$((i-last_change))"
  prev="$h"
  # 画面 6 帧未变且 CPU 低于 10% 且 qemu 存活 -> 视为安装完成进入桌面
  if [ $((i-last_change)) -ge 6 ] && [ "${cpu:-100}" -lt 10 ] 2>/dev/null; then
    echo ">>> 判定：画面稳定且 CPU 空闲，安装可能已完成 ($ts)"
    cp "shots3/t_$i.png" shots3/FINAL.png
    break
  fi
  sleep 180
done
echo "monitor end $(date +%H:%M:%S)"
