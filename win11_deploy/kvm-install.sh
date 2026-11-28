#!/usr/bin/env bash
# kvm-install.sh — KVM 硬件加速启动 Windows 11 全自动安装
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"; cd "$DIR"

echo "[1/4] 校验 KVM..."
if ! qemu-system-x86_64 -accel kvm -machine none -display none 2>/tmp/kvmchk.err; then
  echo "  ✗ KVM 不可用："; sed 's/^/    /' /tmp/kvmchk.err; echo "  先跑 bash check-kvm.sh，并让宿主放开 /dev/kvm"; exit 1
fi
echo "  ✓ KVM OK"

echo "[2/4] 校验产物..."
for f in Windows11_pro_zh-cn.iso bootfat.img autounattend.xml; do
  [ -s "$f" ] || { echo "  ✗ 缺少 $f"; exit 1; }
done
for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_VARS_4M.fd; do
  [ -f "$f" ] || { echo "  ✗ 缺少 $f （apt install ovmf）"; exit 1; }
done
echo "  ✓ 全部就绪"

echo "[3/4] 准备 NVRAM..."
[ -f OVMF_VARS_run.fd ] || cp /usr/share/OVMF/OVMF_VARS_4M.fd OVMF_VARS_run.fd
[ -f win11.qcow2 ] || qemu-img create -f qcow2 win11.qcow2 60G
qemu-img info win11.qcow2 | grep -E 'virtual size|disk size'

echo "[4/4] 启动（VNC :0，可用任意 VNC 客户端连 <宿主IP>:5900）"
echo "       监控台: socat - UNIX-CONNECT:/tmp/win11-mon.sock"
exec qemu-system-x86_64 \
  -name Win11-KVM \
  -machine q35,accel=kvm \
  -cpu host -smp 4,sockets=1,cores=4,threads=1 -m 4096 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS_run.fd \
  -drive file=bootfat.img,format=raw,if=ide,cache=writeback \
  -drive file=win11.qcow2,format=qcow2,if=ide,cache=writeback \
  -drive file=Windows11_pro_zh-cn.iso,format=raw,if=ide,media=cdrom,readonly=on \
  -device qemu-xhci -device usb-tablet \
  -vga std -vnc :0 \
  -monitor unix:/tmp/win11-mon.sock,server,nowait \
  -rtc base=localtime
