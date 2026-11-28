#!/usr/bin/env bash
# tcg-install.sh — 无 KVM 时的保守纯软件模拟（单核单线程 TCG，OVMF 兼容性最好）
# 慢，但能真实装出 Windows 11。抓图: vncdotool -s 127.0.0.1::5900 capture shot.png
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"; cd "$DIR"

MEM="${MEM:-3072}"
[ -f OVMF_VARS_tcg.fd ] || cp /usr/share/OVMF/OVMF_VARS_4M.fd OVMF_VARS_tcg.fd
[ -f win11.qcow2 ] || qemu-img create -f qcow2 win11.qcow2 60G

echo "启动 TCG（smp=1, thread=single, mem=${MEM}M）…"
exec qemu-system-x86_64 \
  -name Win11-TCG \
  -machine q35 \
  -accel tcg,thread=single \
  -cpu Nehalem -smp 1 -m "$MEM" \
  -icount shift=6,align=off,sleep=off \
  -rtc base=localtime,clock=vm \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS_tcg.fd \
  -drive file=bootfat.img,format=raw,if=ide,cache=unsafe \
  -drive file=win11.qcow2,format=qcow2,if=ide,cache=unsafe \
  -drive file=Windows11_pro_zh-cn.iso,format=raw,if=ide,media=cdrom,readonly=on \
  -device qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0 \
  -drive if=none,id=ans,file=ans_usb.img,format=raw,readonly=on \
  -device usb-storage,drive=ans,bus=xhci.0 \
  -vga none -device VGA,xres=1024,yres=768 -vnc :0 \
  -monitor unix:/tmp/win11-mon.sock,server,nowait
