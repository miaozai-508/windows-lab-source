#!/usr/bin/env bash
# keepalive.sh — 保证 Windows 虚拟机始终处于开机状态
cd /workspace/win11_deploy || exit 1
while true; do
  if ! pgrep -f "qemu-system-x86_64 -name Win11" >/dev/null 2>&1; then
    echo "$(date '+%F %T') qemu 不在运行，重新拉起"
    bash /workspace/win11_deploy/boot-from-disk.sh >>/tmp/vm-keepalive.log 2>&1 &
    sleep 45
  fi
  sleep 20
done
