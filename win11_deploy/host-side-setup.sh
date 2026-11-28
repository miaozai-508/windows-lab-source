#!/usr/bin/env bash
# host-side-setup.sh —— 在【宿主】执行（不是容器内）
# 作用：检查并尽力开启 KVM，然后给出把 /dev/kvm 放进容器的最短命令
# 用法: sudo bash host-side-setup.sh [容器名]
set -uo pipefail
CT="${1:-}"
P=0; F=0
ok(){ printf '  \033[32m[OK]\033[0m %s\n' "$1"; P=$((P+1)); }
no(){ printf '  \033[31m[NO]\033[0m %s\n' "$1"; F=$((F+1)); }
info(){ printf '  \033[36m[..]\033[0m %s\n' "$1"; }
hr(){ echo "------------------------------------------------------------"; }

[ "$(id -u)" -eq 0 ] || { echo "请用 root / sudo 运行"; exit 1; }

hr; echo "1) 硬件虚拟化能力"
if grep -qw vmx /proc/cpuinfo; then V=vmx; ok "Intel VT-x (vmx)"
elif grep -qw svm /proc/cpuinfo; then V=svm; ok "AMD-V (svm)"
else no "CPU 无 vmx/svm —— BIOS 里需开启 VT-x/SVM，或本机是不支持嵌套的云主机"; V=""; fi

hr; echo "2) 内核模块"
if [ -d /sys/module/kvm ]; then ok "kvm 已加载"
else
  info "尝试加载 kvm..."
  modprobe kvm 2>&1 | sed 's/^/    /'
  [ -d /sys/module/kvm ] && ok "kvm 加载成功" || no "kvm 加载失败（内核未编译 KVM，需换内核）"
fi
if [ "$V" = "vmx" ]; then MOD=kvm_intel; elif [ "$V" = "svm" ]; then MOD=kvm_amd; else MOD=""; fi
if [ -n "$MOD" ]; then
  if [ -d /sys/module/$MOD ]; then ok "$MOD 已加载"; else info "加载 $MOD"; modprobe $MOD 2>&1 | sed 's/^/    /'; fi
  [ -d /sys/module/$MOD ] && ok "$MOD 就绪" || no "$MOD 加载失败"
fi

hr; echo "3) 设备节点"
if [ -c /dev/kvm ]; then ok "/dev/kvm 存在"; else info "创建 /dev/kvm"; mknod /dev/kvm c 10 232 && chmod 666 /dev/kvm && ok "已创建"; fi

hr; echo "4) 真实可用性（唯一可信判据）"
if command -v qemu-system-x86_64 >/dev/null 2>&1; then
  if qemu-system-x86_64 -accel kvm -machine none -display none 2>/tmp/h.err; then ok "qemu -accel kvm 可用"
  else no "qemu -accel kvm 失败: $(head -2 /tmp/h.err | tr '\n' ' ')"; fi
else
  no "未安装 qemu（apt install -y qemu-system-x86），无法自测；可用 python3 -c 'import os;os.open(\"/dev/kvm\",os.O_RDWR)' 代替"
fi

hr; echo "5) 嵌套虚拟化（宿主本身是 VM 时需要）"
if [ -n "$MOD" ] && [ -d /sys/module/$MOD ]; then
  NP=/sys/module/$MOD/parameters/nested
  CUR=$(cat $NP 2>/dev/null || echo "-")
  info "$MOD nested = $CUR"
  if [ "$CUR" = "N" ] || [ "$CUR" = "0" ]; then
    info "开启嵌套..."
    echo "options $MOD nested=1" > /etc/modprobe.d/kvm-nested.conf
    modprobe -r $MOD 2>/dev/null; modprobe $MOD 2>&1 | sed 's/^/    /'
    if [ "$(cat $NP 2>/dev/null)" = "Y" ] || [ "$(cat $NP 2>/dev/null)" = "1" ]; then ok "嵌套已开启"
    else no "嵌套开启失败（云主机需在控制台/宿主的宿主上开）"; fi
  else ok "嵌套已开启"; fi
fi

hr; echo "6) 如何把设备放进容器"
if [ -n "$CT" ]; then
  cat <<EOF
  已运行中的容器无法追加 --device，必须重建（数据卷保留）：
    docker stop $CT
    docker run -d --name $CT --device /dev/kvm --security-opt seccomp=unconfined --privileged \\
      $(docker inspect -f '{{range .Mounts}}-v {{.Source}}:{{.Destination}} {{end}}' "$CT" 2>/dev/null) \\
      $(docker inspect -f '{{.Config.Image}}' "$CT" 2>/dev/null)
  K8s 用户: 用 hostPath 挂 /dev/kvm + privileged，或用 kubevirt device-plugin
EOF
else
  cat <<'EOF'
  docker run ... --device /dev/kvm --security-opt seccomp=unconfined --privileged ...
  K8s: hostPath /dev/kvm (type: CharDevice) + privileged，或用 kubevirt device-plugin
  注：容器内不需要再 mknod，--device 会带正确的主次设备号并放行 cgroup
EOF
fi

hr; echo "结果: OK=$P  NO=$F"
if [ $F -eq 0 ]; then echo -e "\033[32m>>>> 宿主已就绪。重建容器后，在容器内执行: bash check-kvm.sh\033[0m"; exit 0
else echo -e "\033[31m>>>> 宿主侧仍有阻塞项，见上方 [NO]。若第 2 步「kvm 加载失败」，说明内核未编 KVM，只能换内核/换机器。\033[0m"; exit 1; fi
