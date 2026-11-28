#!/usr/bin/env bash
# boot-from-disk.sh — raw 磁盘直启（比 qcow2 少一层元数据开销）
set -uo pipefail
cd "$(dirname "$0")"
IMG=win11.qcow2
[ -f "$IMG" ] || { echo "缺少 $IMG"; exit 1; }
[ -f OVMF_VARS_tcg.fd ] || cp /usr/share/OVMF/OVMF_VARS_4M.fd OVMF_VARS_tcg.fd

exec qemu-system-x86_64 \
  -name Win11 \
  -machine q35 \
  -accel tcg,thread=multi,tb-size=256 \
  -cpu Nehalem,+sse4.2,+popcnt,+cx16,+aes \
  -smp 6,sockets=1,cores=6,threads=1 -m 3584 \
  -rtc base=localtime \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS_tcg.fd \
  -drive file=$IMG,format=qcow2,if=ide,cache=unsafe,aio=threads \
  -device qemu-xhci,id=xhci \
  -device usb-tablet,bus=xhci.0 \
  -device usb-kbd,bus=xhci.0,id=kbd0 \
  -drive if=none,id=ustick,format=raw,file=tools.img \
  -device usb-storage,drive=ustick,bus=xhci.0,id=ustickdev \
  -drive if=none,id=mus,format=raw,file=full.img \
  -device usb-storage,drive=mus,bus=xhci.0,id=musdev \
  -chardev socket,path=/tmp/qga.sock,server=on,wait=off,id=qga0 \
  -device virtio-serial-pci,id=vser0 \
  -device virtserialport,chardev=qga0,name=org.qemu.guest_agent.0,bus=vser0.0 \
  -vga none -device VGA,xres=1280,yres=800,vgamem_mb=64 \
  -audiodev none,id=snd0 \
  -device ich9-intel-hda,id=snd0 \
  -device hda-duplex,id=snd1,bus=snd0.0,audiodev=snd0 \
  -vnc :0 \
  -monitor unix:/tmp/win11-mon.sock,server,nowait
