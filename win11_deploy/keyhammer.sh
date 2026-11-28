#!/usr/bin/env bash
# 持续向 QEMU monitor 发送按键，冲过 bootfix.bin 的 5 秒等待窗口
# 用 pkill -x 清理时不会误杀自身
DURATION=${1:-1800}
INTERVAL=${2:-0.15}

END=$(( $(date +%s) + DURATION ))
while [ "$(date +%s)" -lt "$END" ]; do
    printf 'sendkey ret\n'
    sleep "$INTERVAL"
done
