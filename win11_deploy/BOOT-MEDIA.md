# Windows 11 无人值守安装介质（已制作完成）

## 这套东西是什么

`bootfat.img` 是一个 **2 GB 的可引导 FAT32 磁盘镜像**，同时支持 UEFI 和 BIOS 两种启动方式，内含：

| 内容 | 作用 |
|------|------|
| `EFI/BOOT/BOOTX64.EFI` | UEFI 引导器 |
| `EFI/Microsoft/Boot/BCD` + fonts | UEFI 启动配置 |
| `bootmgr.efi` / `bootmgr` | Windows 启动管理器（UEFI + BIOS 双版本） |
| `boot/BCD`、`boot/boot.sdi` | BIOS 启动配置 |
| `sources/boot.wim` (648 MB) | Windows PE 安装环境 |
| `autounattend.xml` | 全自动应答文件（见下） |
| syslinux + chain.c32 | BIOS 链式引导 |

**关键特性：从磁盘引导 bootmgr，因此完全不会出现 "Press any key to boot from CD or DVD"，也不需要任何键盘输入。**

## autounattend.xml 干了什么

1. **硬件检测全绕过**——在检测执行之前写入注册表：
   ```
   HKLM\SYSTEM\Setup\LabConfig
     BypassTPMCheck        = 1
     BypassSecureBootCheck = 1
     BypassRAMCheck        = 1
     BypassCPUCheck        = 1
     BypassStorageCheck    = 1
   HKLM\SYSTEM\Setup\MoSetup
     AllowUpgradesWithUnsupportedTPMOrCPU = 1
   ```
2. **自动分区**——Disk 1 上建 EFI(300M) + MSR(16M) + 主分区
3. **自动安装**——Win11 专业版，通用安装密钥 `VK7JG-NPHTM-C97JM-9MPGT-3V66T`
4. **跳过 OOBE**——不强制联网、不用微软账户，自动创建本地管理员 `User`（空密码）并自动登录
5. **中文环境**——zh-CN、中国时区

## 怎么用（需要硬件虚拟化）

前提：机器有 **AMD-V / Intel VT-x**，且 `/dev/kvm` 可用（Linux）或已开 Hyper-V（Windows）。

### Linux + KVM

```bash
# 磁盘顺序很重要：Disk 0 = 引导盘，Disk 1 = 目标盘（应答文件按此编号写死）
qemu-system-x86_64 \
  -enable-kvm -cpu host -smp 4 -m 8192 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS.fd \
  -drive file=bootfat.img,format=raw,if=virtio \
  -drive file=win11.qcow2,format=qcow2,if=virtio \
  -drive file=Windows11_pro_zh-cn.iso,media=cdrom,readonly=on \
  -device qemu-xhci -device usb-kbd -device usb-tablet \
  -vga qxl -display vnc=:0
```

### VirtualBox

```bash
VBoxManage createvm --name Win11 --ostype Windows11_64 --register
VBoxManage modifyvm Win11 --memory 8192 --cpus 4 --firmware efi --tpm-type 2.0
VBoxManage storagectl Win11 --name SATA --add sata --portcount 3
VBoxManage storageattach Win11 --storagectl SATA --port 0 --type hdd --medium bootfat.vdi
VBoxManage storageattach Win11 --storagectl SATA --port 1 --type hdd --medium win11.vdi
VBoxManage storageattach Win11 --storagectl SATA --port 2 --type dvddrive --medium Windows11_pro_zh-cn.iso
VBoxManage startvm Win11
```

VMware：新建自定义虚拟机 → UEFI 固件 + 添加可信平台模块 → 添加两块硬盘（bootfat.img 转 vmdk、空盘 64G）→ 光驱挂 ISO → 开机。

### 装完之后

安装完成后可直接删除引导盘（Disk 0），只保留系统盘启动。

## 托管服务器上验证过的限制

本沙箱环境（Linux 容器，内核 `CONFIG_KVM is not set`）无法运行此介质，原因不是配置错误：

| 现象 | 数据 |
|------|------|
| OVMF 固件在 TCG 下初始化 | 4 分 30 秒后 I/O 停在 88 MB 不再增长，CPU 100% 空转 |
| 键盘输入 | QEMU monitor `sendkey` 与 VNC `keyPress` 双通道注入，guest 均无响应 |
| KVM | `-accel kvm` 报 `Could not access KVM kernel module: No such device` |

因此本介质虽已制作完整并通过结构校验，但只能在**具备硬件虚拟化**的机器上实际运行。
