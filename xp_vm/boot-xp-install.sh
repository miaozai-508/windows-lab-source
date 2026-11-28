#!/bin/bash
# ============================================================
#  Windows XP 安装引导 —— GHOST_XP_V2024.iso + 干净硬盘
#  ISO 内含 WinXP.gho + 硬盘安装器，从光盘启动后恢复镜像到硬盘
#  VNC :1 (5901)   监控：/tmp/xp-mon.sock
# ============================================================
set -e
cd /workspace/xp_vm

IMG=xp_new.qcow2
ISO=/workspace/win11_deploy/iso/GHOST_XP_V2024.iso
[ -f "$ISO" ] || { echo "缺少 ISO: $ISO"; exit 1; }
[ -f "$IMG" ] || qemu-img create -f qcow2 "$IMG" 40G

exec qemu-system-x86_64 \
  -name XP-INSTALL \
  -machine pc \
  -accel tcg,thread=multi,tb-size=256 \
  -cpu Nehalem,+sse4.2,+popcnt,+cx16,+aes \
  -smp 2 \
  -m 1024 \
  -rtc base=localtime \
  -drive file=$IMG,format=qcow2,if=ide,index=0,media=disk,cache=unsafe \
  -drive file=$ISO,format=raw,if=ide,index=2,media=cdrom,readonly=on \
  -boot order=dc \
  -device qemu-xhci,id=xhci \
  -device usb-tablet,bus=xhci.0 \
  -device usb-kbd,bus=xhci.0,id=kbd0 \
  -audiodev none,id=snd0 \
  -device ich9-intel-hda,id=snd0 \
  -device hda-duplex,id=snd1,bus=snd0.0,audiodev=snd0 \
  -vga std \
  -vnc :1 \
  -monitor unix:/tmp/xp-mon.sock,server,nowait
