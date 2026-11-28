#!/bin/bash
# ============================================================
#  Windows XP —— 从已装好的 base 盘（增量）直接启动
#  VNC :1 (5901)   监控：/tmp/xp-mon.sock
# ============================================================
set -e
cd /workspace/xp_vm

IMG=xp.qcow2   # 增量盘，backing = xp_base.qcow2（已装系统）

exec qemu-system-x86_64 \
  -name XP \
  -machine pc \
  -accel tcg,thread=multi,tb-size=256 \
  -cpu Nehalem,+sse4.2,+popcnt,+cx16,+aes \
  -smp 2 \
  -m 1024 \
  -rtc base=localtime \
  -drive file=$IMG,format=qcow2,if=ide,index=0,media=disk,cache=unsafe \
  -device qemu-xhci,id=xhci \
  -device usb-tablet,bus=xhci.0 \
  -device usb-kbd,bus=xhci.0,id=kbd0 \
  -audiodev none,id=snd0 \
  -device ich9-intel-hda,id=snd0 \
  -device hda-duplex,id=snd1,bus=snd0.0,audiodev=snd0 \
  -vga std \
  -vnc :1 \
  -monitor unix:/tmp/xp-mon.sock,server,nowait
