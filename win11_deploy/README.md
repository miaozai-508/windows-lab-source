# Windows 11 虚拟机部署方案

## 为什么不能在当前云端电脑上安装

当前云端电脑是 **Linux 容器**，共享宿主内核。实测结果：

```
$ zgrep CONFIG_KVM /proc/config.gz
CONFIG_KVM_GUEST=y          # 该内核只作为"虚拟机客机"运行
# CONFIG_KVM is not set     # KVM 子系统在内核编译时就被关闭
```

```
$ qemu-system-x86_64 -accel kvm
Could not access KVM kernel module: No such device
```

| 检查项 | 结果 |
|--------|------|
| CPU 虚拟化指令 | ✅ 支持 AMD-V（svm / npt） |
| 内核 KVM 支持 | ❌ **编译期关闭**（`CONFIG_KVM is not set`） |
| `/dev/kvm` | ❌ 设备节点可创建但无法打开（ENODEV） |
| 加载内核模块 | ❌ 容器共享宿主内核，且无 `/lib/modules` |
| 其它后端 | ❌ 无 Xen / VirtualBox / VMware 驱动 |

这是**编译期决定的硬限制**，不是配置问题。容器内既不能加载内核模块，也不能重编内核，因此任何参数调整都无法启用硬件虚拟化。唯一出路是换一台具备硬件虚拟化的机器。

---

## 已准备好的资产

| 文件 | 说明 |
|------|------|
| `Windows11_pro_zh-cn.iso` | 8.22 GB，微软官方 CDN 下载，Windows 11 专业版 简中 x64，可启动 |
| `deploy-linux-kvm.sh` | Linux + KVM 一键部署脚本（自动配置 UEFI / TPM 2.0 / virtio） |
| `deploy-windows-hyperv.ps1` | Windows 本机 Hyper-V 一键部署脚本（自动配置 vTPM / 安全启动） |
| `win10.qcow2` | 64 GB 虚拟磁盘（qcow2，可继续使用） |

**ISO 校验值**（下载后请核对，一致说明文件完整未被篡改）：

```
文件大小: 8,825,178,112 字节 (8.22 GB)
卷标:     PCHA_X64FREO_ZH-CN_DV9
SHA-256:  95fe575e6e8069bd6a151f0aac784589c0d752794d20f51c4138f5796428934e
```

核对方法：Windows 用 `Get-FileHash .\Windows11_pro_zh-cn.iso -Algorithm SHA256`；Linux 用 `sha256sum`。

---

## 三种可选路径

### 方案 A：Windows 本机 Hyper-V（免费，推荐）

**前提**：自己的电脑是 Windows 10/11 **专业版/企业版**（家庭版不含 Hyper-V），BIOS 已开启虚拟化。

```powershell
# 1. 把 ISO 下载到本地，例如 D:\Windows11_pro_zh-cn.iso
# 2. 管理员身份打开 PowerShell
Set-ExecutionPolicy -Scope Process Bypass -Force
.\deploy-windows-hyperv.ps1 -IsoPath "D:\Windows11_pro_zh-cn.iso" -MemoryGB 8 -DiskGB 64

# 3. 连接画面
vmconnect localhost Win11
```

脚本会自动完成：创建 Gen2 虚拟机 → 启用 vTPM 2.0 → 启用安全启动 → 挂载 ISO → 设为第一启动项 → 开机。

**如果是家庭版**，改用 VirtualBox（免费）：新建虚拟机 → 类型 Windows 11 → 内存 8GB → 启用 EFI → 挂载 ISO → 启动。

---

### 方案 B：Linux 主机 + KVM（性能最好）

**前提**：一台支持 AMD-V / Intel VT-x 的 Linux 机器或云主机（需宿主开放嵌套虚拟化）。

```bash
sudo apt install -y qemu-system-x86 qemu-utils ovmf swtpm
chmod +x deploy-linux-kvm.sh
./deploy-linux-kvm.sh ~/Windows11_pro_zh-cn.iso
```

脚本自动完成：KVM 可用性实测 → 定位 OVMF 固件 → 启动 swtpm 提供 TPM 2.0 → 创建磁盘 → 以 `-accel kvm -cpu host` 启动 → 输出 VNC 连接方式。

远程连接：

```bash
ssh -L 5901:127.0.0.1:5901 user@your-host
# 本地用 VNC 客户端连 127.0.0.1:5901
```

---

### 方案 C：云厂商 Windows 实例（最快，10 分钟可用）

不需要 ISO、不需要安装，直接买一台 Windows 云主机：

| 厂商 | 产品 | 说明 |
|------|------|------|
| 腾讯云 | 轻量应用服务器 → Windows Server 2022 | 约 ¥60/月起，自带远程桌面 |
| 阿里云 | ECS 共享型 → Windows Server | 按量付费，约 ¥0.5/小时 |
| Azure | B 系列 → Windows 11 专业版 | 支持 Win11 客户端镜像 |

开通过程：选 Windows 镜像 → 设置管理员密码 → 拿到公网 IP → 本地用「远程桌面连接」（`mstsc`）输入 IP 和密码即可。

这是**唯一能立刻拿到一台真实运行 Windows 的机器**的方式。

---

## 安装过程中的两个坑（都已验证过）

**1. "Press any key to boot from CD or DVD" 一闪而过**

ISO 引导加载器会等 5 秒，错过就跳过光盘。看到提示立刻按一下空格。

**2. Windows 11 OOBE 强制联网 + 微软账户**

在 OOBE 界面按 `Shift + F10` 打开命令行，输入：

```
oobe\bypassnro
```

回车后系统重启，再次进入 OOBE 时会出现「我没有 Internet 连接」选项，即可创建本地账户。

---

## 架构建议

| 用途 | 内存 | vCPU | 磁盘 |
|------|------|------|------|
| 轻度体验 / 办公 | 4 GB | 2 | 64 GB |
| 日常使用 | 8 GB | 4 | 128 GB |
| 开发 / 多任务 | 16 GB | 6 | 256 GB |

Windows 11 官方最低要求：2 核 / 4 GB / 64 GB / TPM 2.0 / 安全启动 / UEFI。
