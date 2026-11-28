# 宿主放开 DevKVM —— 操作手册

> 目标：让**容器内部**能 `open("/dev/kvm")` 成功，从而用硬件加速跑 QEMU 安装 Windows 11。
> 容器内已做完全部能做的事（见下方体检结论），剩下的必须由**宿主 / 平台侧**完成。

---

## 一、先看体检结论：卡在哪一层

| 检查项 | 结果 | 含义 |
|---|---|---|
| `/dev/kvm` 设备节点 | ✅ 存在（10:232） | 节点已建好，但只是"空壳" |
| 容器 CapEff | ✅ `000001ffffffffff` | 已是 **privileged**，权限不缺 |
| devices cgroup | ✅ `a *:* rwm` | 设备访问**未被拦截** |
| CPU 暴露 svm | ✅ 有 | 上层 hypervisor **确实**把 AMD-V 透了出来 |
| `open("/dev/kvm")` | ❌ **ENODEV (19)** | **宿主内核没有 KVM 驱动在响应** |
| `/sys/module/kvm` | ❌ 不存在 | 宿主内核 **没有加载 kvm 模块** |
| `/lib/modules/$(uname -r)` | ❌ 缺失 | 模块**无法** modprobe，只能换内核 |
| DMI / 内核标识 | `Cube Hypervisor` / `6.6.69-cube.bm.guest` | 这是**微虚拟机（microVM）定制内核** |

**一句话结论：容器侧已经不缺任何权限，缺的是宿主 hypervisor 层「把 KVM 驱动编进 guest 内核并透传」。**
所以"给容器放开 DevKVM"这一步，**必须在容器外面做**，容器内无法自愈。

---

## 二、宿主侧怎么做（按你的实际形态选一条）

### 方案 A：宿主是自建 Docker（最常见）

关键点：`--device` **不能给已运行的容器追加**，必须重建容器（数据卷不受影响）。

```bash
# 1. 宿主上先自测：宿主自己能不能用 KVM
sudo modprobe kvm_amd          # AMD；Intel 用 kvm_intel
ls -l /dev/kvm                 # 应存在，10,232
sudo apt install -y qemu-system-x86
qemu-system-x86_64 -accel kvm -machine none -display none && echo "HOST KVM OK"

# 2. 重建容器，加上设备与权限
docker stop <容器名>
docker run -d --name <容器名> \
  --device /dev/kvm \
  --security-opt seccomp=unconfined \
  --privileged \
  -v <原有数据卷>:/workspace \
  <镜像>
```

> 只要宿主 `qemu -accel kvm` 能过，加上 `--device /dev/kvm` 后容器内立刻可用，**不需要**容器再 mknod。

若宿主是 **VM 套容器**（云主机里跑 Docker），还要在**最外层云主机**上开嵌套：

```bash
# Intel
echo 'options kvm_intel nested=1' | sudo tee /etc/modprobe.d/kvm.conf
sudo modprobe -r kvm_intel && sudo modprobe kvm_intel
cat /sys/module/kvm_intel/parameters/nested      # 期望 Y
# AMD
echo 'options kvm_amd nested=1' | sudo tee /etc/modprobe.d/kvm.conf
sudo modprobe -r kvm_amd && sudo modprobe kvm_amd
cat /sys/module/kvm_amd/parameters/nested        # 期望 1
```

### 方案 B：宿主是 Kubernetes

```yaml
# 1. 节点打标签 + 确认节点已加载 kvm
kubectl label node <node> kvm=true
# 节点上: ls -l /dev/kvm  （没有就先 modprobe kvm_amd / kvm_intel）

# 2. Pod 里挂设备（二选一）
#    B1. 直接 hostPath（简单）
    volumeMounts:
      - { name: kvm, mountPath: /dev/kvm }
    securityContext:
      privileged: true
    volumes:
      - name: kvm
        hostPath: { path: /dev/kvm, type: CharDevice }

#    B2. 标准做法：device plugin
kubectl apply -f https://raw.githubusercontent.com/kubevirt/kubevirt/main/...  # 或自建
    resources:
      limits:
        devices.kubevirt.io/kvm: 1
```

### 方案 C：本沙箱（`Cube Hypervisor` 托管微虚拟机）—— 大概率只能走平台侧

指纹 `sys_vendor = Cube Hypervisor`、内核 `6.6.69-cube.bm.guest`、**无 `/lib/modules`**，说明这是厂商定制 microVM 内核，KVM 驱动在编译期被裁掉了。
**这种情况下宿主 shell 你也拿不到，`--device` 参数也无处可加。** 能做的只有两件：

1. **提工单 / 换规格**：要求「支持嵌套虚拟化的实例（KVM 云主机 / 裸金属 / 开启 nested 的规格）」。
   给平台的原文可以直接用：
   > 当前实例为 Cube microVM（内核 6.6.69-cube.bm.guest，无 CONFIG_KVM、无 /lib/modules），容器内 `open("/dev/kvm")` 返回 ENODEV。请为我开通 / 迁移到支持嵌套虚拟化（nested virtualization）的实例，并透传 `/dev/kvm`（`--device /dev/kvm`）。
2. **换机器装**：把本目录产物拷到任意一台有 KVM 的 Linux，一条命令装完（见第四节）。

---

## 三、宿主放开后，回来跑这一条验证

```bash
bash /workspace/win11_deploy/check-kvm.sh
```

判据就看两行：
- `KVM_GET_API_VERSION = 12`
- `qemu-system-x86_64 -accel kvm 初始化成功`

两行都 PASS 后，直接：

```bash
bash /workspace/win11_deploy/kvm-install.sh
```

它会用 `-enable-kvm -cpu host -smp 4 -m 4096` 启动，Windows 11 安装通常在 **10~20 分钟**内完成（对比纯 TCG 要 10 小时以上）。

---

## 四、兜底：不等宿主，直接在有 KVM 的机器上装（产物已全部备好）

本目录已经是「拷过去就能装」的状态：

| 文件 | 作用 |
|---|---|
| `Windows11_pro_zh-cn.iso` | 微软官方 Win11 中国专业版 x64，8.22 GB，卷标 `PCHA_X64FREO_ZH-CN_DV9` |
| `bootfat.img` | 2 GB 双模式（UEFI+BIOS）引导盘，已含 `bootmgr`/`BCD`/`boot.wim`/`autounattend.xml`，绕开"Press any key" |
| `autounattend.xml` | 全自动应答 + `LabConfig` 五连绕过（TPM/SecureBoot/RAM/CPU/Storage） |
| `win11.qcow2` | 目标系统盘（60 GB 动态） |
| `kvm-install.sh` | 一条命令启动安装 |

在目标机上（Ubuntu/Debian，需 `qemu-system-x86 qemu-utils ovmf`）：

```bash
scp -r win11_deploy user@kvm-host:/opt/
ssh user@kvm-host
cd /opt/win11_deploy && bash check-kvm.sh && bash kvm-install.sh
```

若目标机是 **Windows + Hyper-V**，直接跑 `deploy-windows-hyperv.ps1`（Gen2 + vTPM + SecureBoot，无需绕过）。
若目标机是 **VMware / VirtualBox**，把 `bootfat.img` 转成 vmdk/vdi 当第一块硬盘，ISO 挂光驱即可。

---

## 五、如果你现在就想在**本容器**里看到画面推进

即使没有 KVM，本容器也能用纯软件模拟（TCG）跑，只是慢。已提供保守配置：

```bash
bash /workspace/win11_deploy/tcg-install.sh    # -smp 1 -accel tcg,thread=single，兼容性最好
```

慢是慢（进 WinPE 约 40~90 分钟），但这是**真实安装**，装出来的系统是真的 Windows 11。
