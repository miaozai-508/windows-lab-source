# Windows 11 虚拟机一键部署（Windows 本机 Hyper-V）
#
# 适用：Windows 10/11 专业版 / 企业版 / 教育版（自带 Hyper-V）
# 要求：管理员权限 + BIOS 中已开启虚拟化
#
# 用法（以管理员身份打开 PowerShell）：
#   Set-ExecutionPolicy -Scope Process Bypass -Force
#   .\deploy-windows-hyperv.ps1 -IsoPath "D:\Windows11_pro_zh-cn.iso"
#
# 可选参数：
#   -VmName "Win11"  -MemoryGB 8  -DiskGB 64  -SwitchName "Default Switch"

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$IsoPath,
    [string]$VmName   = "Win11",
    [int]   $MemoryGB = 8,
    [int]   $DiskGB   = 64,
    [int]   $CpuCount = 4,
    [string]$SwitchName = "Default Switch",
    [string]$VmRoot   = "C:\Hyper-V\$VmName"
)

$ErrorActionPreference = 'Stop'

function Write-Step($msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-OK($msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Fail($msg)       { Write-Host "[X] $msg" -ForegroundColor Red; exit 1 }

Write-Host "=================================================="
Write-Host "  Windows 11 虚拟机部署 (Hyper-V 硬件加速)"
Write-Host "=================================================="

# ---------- 1. 管理员权限 ----------
$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Fail "请以管理员身份运行 PowerShell 后重试。" }

# ---------- 2. ISO 检查 ----------
if (-not (Test-Path $IsoPath)) { Fail "ISO 文件不存在: $IsoPath" }
$iso = Get-Item $IsoPath
$isoGB = [math]::Round($iso.Length / 1GB, 2)
Write-OK "ISO: $($iso.FullName) ($isoGB GB)"
if ($iso.Length -lt 3GB) { Write-Warn "ISO 小于 3GB，可能不是完整安装镜像" }

# ---------- 3. Hyper-V 检查 ----------
Write-Step "检查 Hyper-V 组件..."
$hv = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -ErrorAction SilentlyContinue
if ($null -eq $hv) { Fail "此系统不支持 Hyper-V（家庭版不含 Hyper-V，请改用 VirtualBox 方案）" }
if ($hv.State -ne 'Enabled') {
    Write-Warn "Hyper-V 未启用，正在启用（需要重启）..."
    Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart
    Fail "Hyper-V 已启用，请重启电脑后再次运行本脚本。"
}
if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) {
    Import-Module Hyper-V -ErrorAction Stop
}
Write-OK "Hyper-V 已就绪"

# 检查虚拟化是否在固件中开启
$cs = Get-ComputerInfo -Property HyperVRequirementVirtualizationFirmwareEnabled, HyperVisorPresent -ErrorAction SilentlyContinue
if ($cs -and $cs.HyperVRequirementVirtualizationFirmwareEnabled -eq $false) {
    Fail "BIOS/UEFI 中虚拟化未开启，请进入 BIOS 开启 AMD-V / Intel VT-x 后重试。"
}

# ---------- 4. 清理同名虚拟机 ----------
$existing = Get-VM -Name $VmName -ErrorAction SilentlyContinue
if ($existing) {
    Write-Warn "已存在同名虚拟机 $VmName，将先移除（磁盘文件保留）"
    if ($existing.State -ne 'Off') { Stop-VM -Name $VmName -TurnOff -Force }
    Remove-VM -Name $VmName -Force
}

New-Item -ItemType Directory -Path $VmRoot -Force | Out-Null
$vhdPath = Join-Path $VmRoot "$VmName.vhdx"

# ---------- 5. 创建虚拟机 ----------
Write-Step "创建虚拟机 $VmName（${MemoryGB}GB 内存 / $CpuCount vCPU / ${DiskGB}GB 磁盘）..."
New-VM -Name $VmName `
       -MemoryStartupBytes ($MemoryGB * 1GB) `
       -Generation 2 `
       -NewVHDPath $vhdPath `
       -NewVHDSizeBytes ($DiskGB * 1GB) `
       -SwitchName $SwitchName | Out-Null

Set-VM -Name $VmName -ProcessorCount $CpuCount -DynamicMemory:$false
Set-VMMemory -VMName $VmName -StartupBytes ($MemoryGB * 1GB) -MinimumBytes (2GB) -MaximumBytes ($MemoryGB * 1GB)

# 启用 TPM 2.0（Windows 11 硬性要求）
try {
    Set-VMKeyProtector -VMName $VmName -NewLocalKeyProtector
    Enable-VMTPM -VMName $VmName
    Write-OK "vTPM 2.0 已启用"
} catch {
    Write-Warn "vTPM 启用失败（可能缺少密钥保护器）：$($_.Exception.Message)"
}

# 安全启动（Win11 要求，用微软模板）
try {
    Set-VMFirmware -VMName $VmName -EnableSecureBoot On -SecureBootTemplate "MicrosoftWindows"
    Write-OK "安全启动已启用（MicrosoftWindows 模板）"
} catch {
    Write-Warn "安全启动设置失败：$($_.Exception.Message)"
}

# ---------- 6. 挂载 ISO 并设为启动项 ----------
Write-Step "挂载 ISO 并配置启动顺序..."
$mount = Mount-DiskImage -ImagePath $iso.FullName -PassThru
Start-Sleep -Seconds 2
$drive = ($mount | Get-Volume).DriveLetter
if (-not $drive) {
    Dismount-DiskImage -ImagePath $iso.FullName | Out-Null
    Fail "ISO 挂载失败，请确认镜像完好"
}
$dvd = Get-VM DVDDrive -VMName $VmName | Select-Object -First 1
Set-VMDvdDrive -VMName $VmName -Path "$($drive):\"
Write-OK "ISO 已挂载到 $($drive):"

# 启动顺序：DVD 优先，装完后自动从硬盘启动
$dvdObj = Get-VM DVDDrive -VMName $VmName | Select-Object -First 1
$hddObj = Get-VM HardDiskDrive -VMName $VmName | Select-Object -First 1
Set-VMFirmware -VMName $VmName -FirstBootDevice $dvdObj

# ---------- 7. 启动 ----------
Write-Step "启动虚拟机..."
Start-VM -Name $VmName

Write-Host ""
Write-Host "=================================================="
Write-Host "  部署完成" -ForegroundColor Green
Write-Host "=================================================="
Write-Host ""
Write-Host "【下一步】"
Write-Host "  1. 运行： vmconnect localhost $VmName"
Write-Host "     或在 Hyper-V 管理器里双击 $VmName"
Write-Host "  2. 出现 'Press any key to boot from CD or DVD' 时按一下空格"
Write-Host "  3. Win11 OOBE 要求联网+微软账户，绕过方法："
Write-Host "     Shift+F10 → 输入 oobe\bypassnro → 回车 → 重启后可选「我没有 Internet 连接」"
Write-Host ""
Write-Host "【虚拟机信息】"
Write-Host "  名称:   $VmName"
Write-Host "  磁盘:   $vhdPath"
Write-Host "  内存:   ${MemoryGB} GB"
Write-Host "  vCPU:   $CpuCount"
Write-Host "  vTPM:   $((Get-VMTPM -VMName $VmName -ErrorAction SilentlyContinue) ? '启用' : '未启用')"
Write-Host ""
Write-Host "【管理命令】"
Write-Host "  Get-VM $VmName               # 查看状态"
Write-Host "  Start-VM $VmName             # 启动"
Write-Host "  Stop-VM $VmName -TurnOff     # 强制关机"
Write-Host "  Checkpoint-VM $VmName        # 创建快照"
Write-Host ""

# 提示：卸载 ISO 的方法（安装完成后）
Write-Host "【安装完成后】卸载 ISO 以加快启动：" -ForegroundColor Yellow
Write-Host "  Set-VMDvdDrive -VMName $VmName -Path `$null"
Write-Host "  Dismount-DiskImage -ImagePath `"$($iso.FullName)`""
Write-Host ""
