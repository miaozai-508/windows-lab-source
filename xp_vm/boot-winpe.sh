#!/bin/bash
# WinPE 引导：用 Win11 ISO 进入恢复环境命令行，运行 ghost32 恢复 XP
set -e
cd /workspace/xp_vm
ISO=/workspace/win11_deploy/Windows11_pro_zh-cn.iso
exec qemu-system-x86_64 \
  -name WinPE \
  -machine q35 \
  -accel tcg,thread=multi,tb-size=256 \
  -cpu Nehalem,+sse4.2,+popcnt,+cx16,+aes \
  -smp 4 -m 4096 \
  -rtc base=localtime \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=pe_vars.fd \
  -drive file=xp_new.qcow2,format=qcow2,if=ide,index=0,media=disk,cache=unsafe \
  -drive file=$ISO,format=raw,if=ide,index=2,media=cdrom,readonly=on \
  -drive if=none,id=data,format=raw,file=xpdata.img \
  -device virtio-blk-pci,drive=data \
  -device qemu-xhci,id=xhci \
  -device usb-tablet,bus=xhci.0 \
  -device usb-kbd,bus=xhci.0,id=kbd0 \
  -vga std \
  -vnc :2 \
  -monitor unix:/tmp/pe-mon.sock,server,nowait
