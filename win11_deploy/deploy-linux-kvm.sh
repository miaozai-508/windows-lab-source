#!/usr/bin/env bash
#
# Windows 11 虚拟机一键部署脚本（Linux + KVM 硬件加速）
# 适用：任何支持 AMD-V / Intel VT-x 且已加载 KVM 的 Linux 主机
#
# 用法：
#   chmod +x deploy-linux-kvm.sh
#   ./deploy-linux-kvm.sh /path/to/Windows11.iso
#
# 可选环境变量：
#   VM_DIR=$HOME/win11-vm   RAM_MB=8192   VCPUS=4   DISK_GB=64   VNC_DISPLAY=1
#
set -euo pipefail

ISO="${1:-}"
VM_DIR="${VM_DIR:-$HOME/win11-vm}"
VM_NAME="win11"
RAM_MB="${RAM_MB:-8192}"
VCPUS="${VCPUS:-4}"
DISK_GB="${DISK_GB:-64}"
VNC_DISPLAY="${VNC_DISPLAY:-1}"
VNC_PORT=$((5900 + VNC_DISPLAY))

red()  { printf '\033[31m%s\033[0m\n' "$*"; }
grn()  { printf '\033[32m%s\033[0m\n' "$*"; }
ylw()  { printf '\033[33m%s\033[0m\n' "$*"; }
info() { printf '\033[36m[*]\033[0m %s\n' "$*"; }
ok()   { grn "[✓] $*"; }
die()  { red "[✗] $*"; exit 1; }

echo "=================================================="
echo "  Windows 11 虚拟机部署（KVM 硬件加速）"
echo "=================================================="

# ---------- 1. 前置检查 ----------
info "检查 KVM 硬件虚拟化支持..."

# 三重检测：设备节点 → 内核模块 → QEMU 实测
if [ ! -e /dev/kvm ]; then
    red "未找到 /dev/kvm。"
    echo ""
    echo "请先确认："
    echo "  1) CPU 支持虚拟化且 BIOS 中已开启（AMD-V / Intel VT-x）"
    echo "  2) 内核已加载 kvm 模块："
    echo "       sudo modprobe kvm_intel   # Intel"
    echo "       sudo modprobe kvm_amd     # AMD"
    echo "  3) 如为云主机/虚拟机，需宿主开启嵌套虚拟化并暴露 /dev/kvm"
    echo ""
    echo "自检命令： lsmod | grep kvm && ls -l /dev/kvm"
    exit 1
fi

if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
    die "/dev/kvm 权限不足，请执行： sudo usermod -aG kvm \$USER 然后重新登录"
fi

# 内核是否真的加载了 KVM 子系统
if [ ! -d /sys/module/kvm ] && ! grep -q ' kvm$' /proc/misc 2>/dev/null; then
    red "内核未加载 KVM 子系统（/sys/module/kvm 不存在，/proc/misc 中无 kvm）。"
    echo ""
    echo "当前内核可能未编译 KVM，检查： zgrep CONFIG_KVM /proc/config.gz"
    echo "若显示 '# CONFIG_KVM is not set'，说明该内核在编译期即不支持 KVM，需更换内核或更换主机。"
    echo "若只是模块未加载： sudo modprobe kvm_amd  (AMD) 或 sudo modprobe kvm_intel  (Intel)"
    exit 1
fi

# QEMU 实测：以错误输出为准（比退出码可靠）
KVM_ERR=$(printf '{"execute":"qmp_capabilities"}\n{"execute":"quit"}\n' | \
  timeout 15 qemu-system-x86_64 -accel kvm -m 64 -display none -nodefaults \
    -monitor none -serial none -qmp stdio 2>&1 >/dev/null | head -5)
if echo "$KVM_ERR" | grep -qiE 'could not access kvm|failed to initialize kvm|kvm not supported'; then
    red "KVM 硬件加速不可用："
    echo "$KVM_ERR" | sed 's/^/    /'
    echo ""
    echo "常见原因：BIOS 未开启虚拟化 / 云主机未开放嵌套虚拟化 / 内核无 KVM 支持。"
    exit 1
fi
ok "KVM 可用（硬件加速已启用）"

command -v qemu-system-x86_64 >/dev/null || die "未安装 QEMU，请执行： sudo apt install -y qemu-system-x86 qemu-utils"
ok "QEMU: $(qemu-system-x86_64 --version | head -1)"

# ---------- 2. ISO 检查 ----------
[ -n "$ISO" ] || die "请传入 ISO 路径，例如： ./deploy-linux-kvm.sh ~/Windows11.iso"
[ -f "$ISO" ] || die "ISO 不存在: $ISO"
ISO="$(readlink -f "$ISO")"
ISO_SIZE=$(stat -c%s "$ISO")
[ "$ISO_SIZE" -gt 3000000000 ] || ylw "警告：ISO 仅 $((ISO_SIZE/1024/1024)) MB，可能不是完整安装镜像"
ok "ISO: $ISO ($(awk "BEGIN{printf \"%.2f\", $ISO_SIZE/1073741824}") GB)"

# ---------- 3. UEFI 固件 ----------
info "定位 UEFI (OVMF) 固件..."
OVMF_CODE=""
OVMF_VARS_SRC=""
for base in /usr/share/OVMF /usr/share/edk2/ovmf /usr/share/edk2/x64 /usr/share/qemu; do
    for c in OVMF_CODE_4M.fd OVMF_CODE.4m.fd OVMF_CODE.fd ovmf_code_4m.fd; do
        if [ -f "$base/$c" ]; then
            OVMF_CODE="$base/$c"
            for v in OVMF_VARS_4M.fd OVMF_VARS.4m.fd OVMF_VARS.fd ovmf_vars_4m.fd; do
                [ -f "$base/$v" ] && OVMF_VARS_SRC="$base/$v" && break
            done
            break 2
        fi
    done
done
[ -n "$OVMF_CODE" ] || die "未找到 OVMF 固件，请执行： sudo apt install -y ovmf"
[ -n "$OVMF_VARS_SRC" ] || die "未找到 OVMF_VARS，请检查 ovmf 包是否完整"
ok "UEFI: $OVMF_CODE"

# ---------- 4. TPM 2.0 ----------
info "检查 TPM 2.0 模拟器 (swtpm)..."
USE_TPM=0
if command -v swtpm >/dev/null 2>&1; then
    USE_TPM=1
    ok "swtpm: $(swtpm --version 2>&1 | head -1)"
else
    ylw "未安装 swtpm，Windows 11 要求 TPM 2.0。安装： sudo apt install -y swtpm"
    ylw "将继续部署，但安装程序可能报「此电脑无法运行 Windows 11」"
fi

# ---------- 5. 虚拟磁盘 ----------
mkdir -p "$VM_DIR"
DISK="$VM_DIR/$VM_NAME.qcow2"
if [ -f "$DISK" ]; then
    ylw "磁盘已存在，复用: $DISK ($(du -h "$DISK" | cut -f1) 实占)"
else
    info "创建虚拟磁盘 ${DISK_GB}G..."
    qemu-img create -f qcow2 "$DISK" "${DISK_GB}G" >/dev/null
    ok "已创建 $DISK"
fi

cp -f "$OVMF_VARS_SRC" "$VM_DIR/OVMF_VARS.fd"

# ---------- 6. 组装启动命令 ----------
QEMU_ARGS=(
  -name "$VM_NAME"
  -machine q35,accel=kvm
  -cpu host
  -smp "$VCPUS",sockets=1,cores="$VCPUS",threads=1
  -m "$RAM_MB"
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE"
  -drive if=pflash,format=raw,file="$VM_DIR/OVMF_VARS.fd"
  -drive file="$DISK",if=none,id=disk0,format=qcow2,cache=writeback,discard=unmap
  -device virtio-blk-pci,drive=disk0,bootindex=1
  -drive file="$ISO",media=cdrom,readonly=on,if=none,id=cd0
  -device ide-cd,drive=cd0,bus=ide.1,bootindex=2
  -device qemu-xhci,id=xhci
  -device usb-kbd,bus=xhci.0
  -device usb-tablet,bus=xhci.0
  -vga qxl
  -display vnc=:$VNC_DISPLAY
  -monitor unix:"$VM_DIR/monitor.sock",server,nowait
  -rtc base=localtime,clock=host
  -netdev user,id=net0,hostfwd=tcp::3389-:3389
  -device e1000e,netdev=net0
)

if [ "$USE_TPM" = "1" ]; then
    mkdir -p "$VM_DIR/tpm"
    [ -S "$VM_DIR/swtpm.sock" ] || \
      swtpm socket --tpmstate dir="$VM_DIR/tpm" --tpm2 \
        --ctrl type=unixio,path="$VM_DIR/swtpm.sock" --daemon
    sleep 0.5
    QEMU_ARGS+=(
      -chardev socket,id=chrtpm,path="$VM_DIR/swtpm.sock"
      -tpmdev emulator,id=tpm0,chardev=chrtpm
      -device tpm-crb,tpmdev=tpm0
    )
fi

RUN_SH="$VM_DIR/start.sh"
{
    echo '#!/usr/bin/env bash'
    echo '# 由 deploy-linux-kvm.sh 生成，直接运行即可重新启动虚拟机'
    echo 'set -e'
    [ "$USE_TPM" = "1" ] && echo "pgrep -f \"swtpm.*$VM_DIR/swtpm.sock\" >/dev/null || swtpm socket --tpmstate dir=\"$VM_DIR/tpm\" --tpm2 --ctrl type=unixio,path=\"$VM_DIR/swtpm.sock\" --daemon"
    printf 'exec qemu-system-x86_64 \\\n'
    for a in "${QEMU_ARGS[@]}"; do printf '  %q \\\n' "$a"; done
    echo ''
} > "$RUN_SH"
chmod +x "$RUN_SH"
ok "启动脚本: $RUN_SH"

# ---------- 7. 启动 ----------
echo ""
info "启动虚拟机（VNC 显示 :$VNC_DISPLAY，端口 $VNC_PORT）..."
nohup "$RUN_SH" > "$VM_DIR/qemu.log" 2>&1 &
QPID=$!
echo "$QPID" > "$VM_DIR/qemu.pid"
sleep 3

if kill -0 "$QPID" 2>/dev/null; then
    ok "虚拟机已启动 (PID $QPID)"
else
    red "[✗] 启动失败，日志如下："
    tail -20 "$VM_DIR/qemu.log"
    exit 1
fi

echo ""
echo "=================================================="
grn "  部署完成"
echo "=================================================="
echo ""
echo "【连接方式】"
echo "  VNC:   <本机IP>:$VNC_DISPLAY   （端口 $VNC_PORT）"
echo "  或 SSH 隧道: ssh -L $VNC_PORT:127.0.0.1:$VNC_PORT user@host"
echo "  然后用 VNC 客户端连接 127.0.0.1:$VNC_PORT"
echo ""
echo "【安装提示】"
echo "  1) 出现 “Press any key to boot from CD or DVD” 时按一下空格"
echo "  2) 分区时可直接选未分配空间，安装程序会自动创建"
echo "     （磁盘是 virtio 设备，Windows 11 自带驱动，无需额外加载）"
echo "  3) Win11 OOBE 要求联网+微软账户，绕过方法："
echo "     Shift+F10 打开命令行，输入：  oobe\\bypassnro"
echo "     重启后可选「我没有 Internet 连接」创建本地账户"
echo ""
echo "【常用命令】"
echo "  重启虚拟机:  $RUN_SH"
echo "  停止虚拟机:  kill \$(cat $VM_DIR/qemu.pid)"
echo "  查看日志:    tail -f $VM_DIR/qemu.log"
echo ""
echo "  RAM=${RAM_MB}MB  VCPU=$VCPUS  DISK=${DISK_GB}G  TPM=$([ "$USE_TPM" = 1 ] && echo 启用 || echo 未启用)"
