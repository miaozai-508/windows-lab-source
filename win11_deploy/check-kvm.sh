#!/usr/bin/env bash
# check-kvm.sh — 容器内一键体检：KVM 到底能不能用
# 用法: bash check-kvm.sh
set -u
PASS=0; FAIL=0
ok(){ printf '  \033[32m[PASS]\033[0m %s\n' "$1"; PASS=$((PASS+1)); }
no(){ printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
info(){ printf '  \033[36m[INFO]\033[0m %s\n' "$1"; }
hr(){ printf '%s\n' "------------------------------------------------------------"; }

echo "================ KVM 可用性体检 ================"

hr; echo "1) 设备节点"
if [ -c /dev/kvm ]; then
  MAJ=$(stat -c '%t' /dev/kvm); MIN=$(stat -c '%T' /dev/kvm)
  ok "/dev/kvm 存在  (major:minor = 10:232, 实际 $((16#$MAJ)):$((16#$MIN)))"
else
  no "/dev/kvm 不存在（需要宿主 --device /dev/kvm 透传）"
fi

hr; echo "2) 能否 open + ioctl（这一项才是真正的判据）"
python3 - <<'PY'
import os, fcntl, struct, sys
KVM_GET_API_VERSION = 0xAE00
try:
    fd = os.open('/dev/kvm', os.O_RDWR | os.O_CLOEXEC)
except OSError as e:
    print(f"  \033[31m[FAIL]\033[0m open('/dev/kvm') -> {e.strerror} (errno={e.errno})")
    sys.exit(1)
try:
    ver = fcntl.ioctl(fd, KVM_GET_API_VERSION, 0)
    print(f"  \033[32m[PASS]\033[0m KVM_GET_API_VERSION = {ver}  (期望 12)")
    if ver != 12:
        print("  \033[33m[WARN]\033[0m 版本非 12，但仍可能是可用 KVM")
except OSError as e:
    print(f"  \033[31m[FAIL]\033[0m ioctl(KVM_GET_API_VERSION) -> {e.strerror}")
    sys.exit(1)
PY
KVM_OK=$?

hr; echo "3) CPU 虚拟化能力"
FLAGS=$(grep -m1 '^flags' /proc/cpuinfo)
if echo "$FLAGS" | grep -qw vmx; then ok "CPU 暴露 vmx (Intel VT-x)"
elif echo "$FLAGS" | grep -qw svm; then ok "CPU 暴露 svm (AMD-V)"
else no "CPU 未暴露 vmx / svm —— 上层 hypervisor 关闭了嵌套虚拟化，容器内无解"; fi

hr; echo "4) 宿主 / 虚拟化平台指纹"
VENDOR=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo unknown)
PRODUCT=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown)
HYPTYPE=$(cat /sys/class/dmi/id/hypervisor_type 2>/dev/null || echo "-")
info "sys_vendor   = $VENDOR"
info "product_name = $PRODUCT"
info "hypervisor   = $HYPTYPE"
info "kernel       = $(uname -r)"
if [ -d /sys/module/kvm ]; then ok "宿主内核已加载 kvm 模块"; else no "宿主内核未加载 kvm 模块（/sys/module/kvm 不存在）"; fi
[ -d /lib/modules/$(uname -r) ] && ok "/lib/modules/$(uname -r) 存在（可 modprobe）" || no "/lib/modules 缺失（内核模块不可加载，只能靠宿主换内核）"

hr; echo "5) 容器权限"
CAP=$(grep CapEff /proc/self/status | awk '{print $2}')
if [ "$CAP" = "000001ffffffffff" ]; then ok "CapEff 全量（privileged 容器）"; else info "CapEff = $CAP"; fi
DEVL=$(cat /sys/fs/cgroup/devices/devices.list 2>/dev/null || echo "")
if echo "$DEVL" | grep -q 'a \*:\* rwm'; then ok "devices cgroup 全放行 (a *:* rwm)"; else info "devices cgroup: ${DEVL:-v2 无该控制器}"; fi

hr; echo "6) QEMU 真实试跑"
QOUT=$(timeout 20 qemu-system-x86_64 -accel kvm -machine none -display none 2>&1); QRC=$?
if [ $QRC -eq 0 ] && [ -z "$QOUT" ]; then ok "qemu-system-x86_64 -accel kvm 初始化成功"
else no "qemu -accel kvm 失败: $(echo "$QOUT" | head -2 | tr '\n' ' ')"; fi

hr
echo "结果: PASS=$PASS  FAIL=$FAIL"
if [ $KVM_OK -eq 0 ] && [ $QRC -eq 0 ]; then
  echo -e "\033[32m>>>> KVM 可用。直接执行: bash kvm-install.sh\033[0m"
  exit 0
else
  echo -e "\033[31m>>>> KVM 不可用。容器内已无更多可做，请看 HOST-ENABLE-KVM.md 由宿主侧处理。\033[0m"
  exit 1
fi
