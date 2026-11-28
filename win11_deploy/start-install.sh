#!/usr/bin/env bash
#
# Windows 11 安装启动器（TCG 软件模拟模式）
# 使用改造后的 ISO：已删除 bootfix.bin（免按键）、注入 autounattend.xml（绕过硬件检测+无人值守）
#
set -euo pipefail

VM_DIR=/workspace/win11_deploy
ISO="$VM_DIR/win11_bypass.iso"
DISK="$VM_DIR/win11.qcow2"
MON=/tmp/win11-mon.sock
PIDF=/tmp/win11_qemu.pid

rm -f "$MON" "$PIDF"

echo "[*] 检查组件..."
[ -f "$ISO" ]  || { echo "缺少 $ISO"; exit 1; }
[ -f "$DISK" ] || { echo "缺少 $DISK"; exit 1; }

# TCG 优化参数说明：
#   thread=multi  每个 vCPU 一个翻译线程
#   tb-size=1024  1GB 翻译缓存，显著减少重复翻译
#   -cpu max      暴露全部指令集（Win11 需要 SSE4.2/POPCNT/NX 等）
#   SATA 磁盘      Win11 安装器自带 AHCI 驱动，无需 virtio 驱动
qemu-system-x86_64 \
  -name "Win11-Install" \
  -machine q35,accel=tcg \
  -accel tcg,thread=multi,tb-size=1024 \
  -cpu max \
  -smp 2,sockets=1,cores=2,threads=1 \
  -m 4096 \
  -overcommit mem-lock=off \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file="$VM_DIR/OVMF_VARS.fd" \
  -drive file="$DISK",if=none,id=disk0,format=qcow2,cache=writeback,discard=unmap \
  -device ide-hd,drive=disk0,bus=ide.0,bootindex=2 \
  -drive file="$ISO",media=cdrom,readonly=on,if=none,id=cd0 \
  -device ide-cd,drive=cd0,bus=ide.1,bootindex=1 \
  -boot menu=off,order=d \
  -rtc base=localtime,clock=host \
  -netdev user,id=net0 \
  -device e1000e,netdev=net0 \
  -device qemu-xhci,id=xhci \
  -device usb-kbd,bus=xhci.0 \
  -device usb-tablet,bus=xhci.0 \
  -vga std \
  -vnc :0 \
  -monitor unix:"$MON",server,nowait \
  -daemonize -pidfile "$PIDF"

sleep 3
PID=$(cat "$PIDF" 2>/dev/null)
if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    echo "[✓] 虚拟机已启动 PID=$PID"
    echo "    VNC: localhost:5900"
    echo "    磁盘: $DISK"
else
    echo "[✗] 启动失败"
    exit 1
fi
