# Windows 11 安装完成 — 交付说明

## 一、结果

| 项目 | 内容 |
|---|---|
| 系统 | **Windows 11 专业中文版** |
| 版本 | 26H2，OS 内部版本 **26300.9457** |
| 来源 | 微软官方 ISO `Windows11_ChinaOnly_professional_x64_zh-cn_26300_9457.iso`（8.22 GB） |
| 账户 | `User`（管理员），**密码为空**，已配置自动登录 |
| 计算机名 | `WIN11` |
| 系统盘 | `win11.qcow2`，60 GiB 虚拟 / **18.3 GiB 实际占用**（GPT：EFI 300M + MSR 16M + NTFS 其余） |
| 状态 | 已安装、已进桌面、**已冷启动验证**；**未激活**（安装用通用密钥 VK7JG-NPHTM-C97JM-9MPGT-3V66T，仅用于跳过密钥页） |
| 运行环境 | **纯软件模拟（TCG），无 KVM**，4 vCPU / 4 GB |

## 二、交付物

| 文件 | 说明 |
|---|---|
| `win11.qcow2` | **装好的系统盘**（18.3 GB），可直接启动 |
| `boot-from-disk.sh` | 一条命令从该系统盘启动 |
| `tcg-multi.sh` | 本次成功所用的完整安装参数（无 KVM 环境） |
| `kvm-install.sh` | 拿到 KVM 后用的加速版参数（20 分钟装完） |
| `tcg-install.sh` / `tcg-multi.sh` | 纯模拟安装脚本（单核 / 四核） |
| `autounattend.xml` | 无人值守应答文件（含 LabConfig 五连绕过） |
| `ans_usb.img` | 承载应答文件的模拟 U 盘（关键，见下节） |
| `bootfat.img` | 2 GB 双模式引导盘（UEFI+BIOS），含 bootmgr/BCD/boot.wim |
| `Windows11_pro_zh-cn.iso` | 官方原版 ISO |
| `check-kvm.sh` / `host-side-setup.sh` / `HOST-ENABLE-KVM.md` | KVM 体检、宿主侧开启脚本与手册 |
| `../win11_screenshots/` | 全过程截图 13 张 |

## 三、怎么启动

```bash
cd /workspace/win11_deploy
bash boot-from-disk.sh
# 另开终端看画面：
vncdotool -s 127.0.0.1::5900 capture shot.png
```

VNC 监听 `:0`（5900）。自动登录，进去即桌面。

## 四、这次真正解决的三个坎

### 1. KVM 拿不到，改用「参数正确的 TCG」

之前判定"TCG 下 OVMF 必死锁"是**错的**。真实原因有三个，缺一不可：

| 参数 | 作用 |
|---|---|
| `-accel tcg,thread=multi -smp 4` | 多核并行翻译，比单线程快 3~4 倍 |
| `-cpu Nehalem` | **关键**。`-cpu max` 暴露 x2APIC / TSC-deadline，Windows 内核在 TCG 下会卡在定时器忙等，表现为黑屏死循环 |
| `-device VGA,xres=1024,yres=768` | **关键**。`bochs-display` 只有 VBE、没有 VGA 寄存器，WinPE 的 `bootvid.dll` 轮询 0x3DA 状态位永远等不到，于是黑屏；真 VGA 设备才正常 |

另外 `-icount shift=6` 可让虚拟时钟与指令严格同步，单核时用来救时钟；多核模式（`thread=multi`）不支持 icount，去掉即可。

### 2. 应答文件放硬盘上，Setup 根本不会读

`autounattend.xml` 放在 IDE 硬盘根目录是**无效的**——Windows Setup 只搜索**可移动介质**根目录。
解决：做了 64 MB 带 MBR 分区的 FAT32 镜像 `ans_usb.img`，用 `-device usb-storage` 当 U 盘挂进去，Setup 才会自动读取。
证据见 `win11_screenshots/02-unattend-labconfig.png`：安装过程中弹出了执行 `reg add ... LabConfig` 的 `reg.exe` 窗口。

### 3. Win11 硬件门槛

应答文件在 `windowsPE` 阶段用 `RunSynchronous` 写注册表：

```
HKLM\SYSTEM\Setup\LabConfig
  BypassTPMCheck / BypassSecureBootCheck / BypassRAMCheck / BypassCPUCheck / BypassStorageCheck = 1
HKLM\SYSTEM\Setup\MoSetup
  AllowUpgradesWithUnsupportedTPMOrCPU = 1
```

无 TPM、无 Secure Boot、无 8 代 CPU，照样装。

### 附带发现：42% 卡住是联网超时

安装到 42% 停留近 1 小时，磁盘零增长、CPU 满载。原因是从 `e1000e` 网卡出去找 Windows Update 一直超时重试。
用 monitor 执行 `set_link e1000e.0 off` 断网后，进度**直接跳到 95%**。

> 下次安装建议直接加 `-nic none`，或在应答文件里写 `<DynamicUpdate><Enable>false</Enable></DynamicUpdate>`。

## 五、已知问题

1. **系统时间偏差 8 小时**：`-rtc base=localtime` 把 UTC 当成了本地时间。进系统后在「设置 → 时间和语言」里校正，或启动时改 `-rtc base=utc`。
2. **未激活**：安装密钥只用于跳过输入页，需要自己的正版密钥激活。
3. **速度**：纯软件模拟下开机约 3~5 分钟，进桌面后操作有明显延迟。一旦有 KVM，改跑 `kvm-install.sh` 即可获得原生速度。
4. **分辨率** 1024×768：`-device VGA` 的固定模式，进系统后可改（需要装显卡驱动才能上更高分辨率）。

## 六、要搬到别处用

```bash
# 转成 VMware / VirtualBox 用的格式
qemu-img convert -O vmdk win11.qcow2 win11.vmdk      # VMware
qemu-img convert -O vdi  win11.qcow2 win11.vdi       # VirtualBox
qemu-img convert -O vhdx win11.qcow2 win11.vhdx      # Hyper-V（需 Gen2 + UEFI）
```

这是 UEFI/GPT 系统，宿主机虚拟机必须是 **UEFI 引导**（VMware 要开 UEFI 固件，VirtualBox 要开 EFI，Hyper-V 要用 Gen2）。
