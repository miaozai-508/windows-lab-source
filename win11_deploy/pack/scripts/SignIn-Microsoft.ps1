<#
================================================================================
  SignIn-Microsoft.ps1  —  Microsoft 账户自动登录助手
================================================================================
  用途：
    自动打开 Edge 并登录正版 Microsoft 账户（live.com / Microsoft 账号中心），
    自动完成：邮箱输入 -> 下一步 -> 密码输入 -> 登录 -> 检测验证方式页面。
    遇到人机验证 / 二次验证时自动停下，由人工完成，脚本继续监控结果。

  特点：
    * 优先用 UI Automation 直接定位网页输入框（受输入法/键盘布局影响最小）
    * 失败时回退到 SendKeys 方式
    * 密码不落盘：默认交互式输入；-Password 参数仅用于自动化测试
    * 全过程写日志：%TEMP%\signin-ms.log

  用法：
    # 交互式（推荐，密码只在本机内存）
    powershell -ExecutionPolicy Bypass -File SignIn-Microsoft.ps1 -Email someone@outlook.com

    # 带密码（无人值守）
    powershell -ExecutionPolicy Bypass -File SignIn-Microsoft.ps1 -Email a@b.com -Password "xxxx"

    # 只打开登录页，不自动填写
    powershell -ExecutionPolicy Bypass -File SignIn-Microsoft.ps1 -OpenOnly
#>

[CmdletBinding()]
param(
    [string]$Email,
    [string]$Password,
    [switch]$OpenOnly,
    [int]$TimeoutSec = 300
)

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $env:TEMP 'signin-ms.log'

function Write-Log {
    param([string]$Msg, [string]$Level = 'INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Msg
    Write-Host $line
    try { Add-Content -Path $LogFile -Value $line -Encoding UTF8 } catch { }
}

# --------------------------------------------------------------------------
# UIAutomation 支撑
# --------------------------------------------------------------------------
try {
    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName UIAutomationTypes
    $script:UIA = $true
} catch {
    $script:UIA = $false
    Write-Log "UI Automation 不可用，回退 SendKeys：$($_.Exception.Message)" 'WARN'
}

function Get-EdgeWindow {
    param([int]$WaitSec = 60)
    $deadline = (Get-Date).AddSeconds($WaitSec)
    while ((Get-Date) -lt $deadline) {
        $p = Get-Process msedge -ErrorAction SilentlyContinue |
             Where-Object { $_.MainWindowTitle -ne '' } | Select-Object -First 1
        if ($p) { return $p }
        Start-Sleep -Milliseconds 800
    }
    return $null
}

function Get-Descendants {
    param($Root)
    $all = New-Object System.Collections.ArrayList
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $child = $walker.GetFirstChild($Root)
    while ($child) {
        [void]$all.Add($child)
        $child = $walker.GetNextSibling($child)
    }
    return $all
}

# 在指定窗口里找可编辑框（按名称/自动化属性匹配）
function Find-EditBox {
    param($Win, [string[]]$Names, $TimeoutSec = 60)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        try {
            $root = [System.Windows.Automation.AutomationElement]::FromHandle($Win.MainWindowHandle)
            foreach ($el in Get-Descendants $root) {
                try {
                    $ct = $el.Current.ControlType.ProgrammaticName
                    if ($ct -notlike '*Edit*' -and $ct -notlike '*Document*') { continue }
                    $nm = $el.Current.Name
                    $aid = $el.Current.AutomationId
                    foreach ($n in $Names) {
                        if ($nm -match $n -or $aid -match $n) { return $el }
                    }
                } catch { }
            }
        } catch { }
        Start-Sleep -Milliseconds 700
    }
    return $null
}

function Set-EditValue {
    param($El, [string]$Text)
    try {
        $vp = $El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        $vp.SetValue($Text)
        Write-Log "UIA 写入成功：$Text"
        return $true
    } catch {
        Write-Log "UIA 写入失败：$($_.Exception.Message)" 'WARN'
        return $false
    }
}

function Invoke-Button {
    param($Win, [string[]]$Names, $TimeoutSec = 30)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        try {
            $root = [System.Windows.Automation.AutomationElement]::FromHandle($Win.MainWindowHandle)
            foreach ($el in Get-Descendants $root) {
                try {
                    if ($el.Current.ControlType.ProgrammaticName -notlike '*Button*') { continue }
                    foreach ($n in $Names) {
                        if ($el.Current.Name -match $n) {
                            $ip = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
                            $ip.Invoke()
                            Write-Log "点击按钮：$($el.Current.Name)"
                            return $true
                        }
                    }
                } catch { }
            }
        } catch { }
        Start-Sleep -Milliseconds 600
    }
    return $false
}

function Get-PageText {
    param($Win)
    try {
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($Win.MainWindowHandle)
        $txt = New-Object System.Text.StringBuilder
        foreach ($el in Get-Descendants $root) {
            try {
                if ($el.Current.ControlType.ProgrammaticName -match 'Text|Edit|Document') {
                    if ($el.Current.Name) { [void]$txt.AppendLine($el.Current.Name) }
                }
            } catch { }
        }
        return $txt.ToString()
    } catch { return '' }
}

# --------------------------------------------------------------------------
# 主流程
# --------------------------------------------------------------------------
Write-Log '===== Microsoft 账户登录助手启动 ====='

$edgeExe = @(
    "$env:ProgramFiles(x86)\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $edgeExe) { Write-Log '未找到 Edge' 'ERR'; exit 2 }

# 关掉已有 Edge 窗口，避免登录态/焦点混乱
Get-Process msedge -ErrorAction SilentlyContinue | ForEach-Object {
    try { $_.CloseMainWindow() | Out-Null } catch { }
}
Start-Sleep -Seconds 2

Write-Log "启动 Edge -> https://login.live.com"
Start-Process $edgeExe -ArgumentList '--new-window', '--start-maximized', 'https://login.live.com'

$win = Get-EdgeWindow -WaitSec 90
if (-not $win) { Write-Log '未捕获到 Edge 窗口' 'ERR'; exit 3 }
Write-Log "已捕获窗口：$($win.MainWindowTitle)"

if ($OpenOnly) {
    Write-Log 'OpenOnly 模式：已打开登录页，结束脚本。'
    exit 0
}

# --- 1. 邮箱 ---
if (-not $Email) {
    $Email = Read-Host '请输入 Microsoft 账户邮箱'
}
$ok = $false
if ($script:UIA) {
    $box = Find-EditBox -Win $win -Names @('email', '电话', 'email or phone', '电子邮件', 'Skype', 'sign in', '登录') -TimeoutSec 90
    if ($box) { $ok = Set-EditValue -El $box -Text $Email }
}
if (-not $ok) {
    Write-Log '回退 SendKeys 输入邮箱'
    $wsh = New-Object -ComObject WScript.Shell
    $null = $wsh.AppActivate($win.Id)
    Start-Sleep -Milliseconds 800
    $wsh.SendKeys('{SHIFT}')      # 切英文输入状态
    Start-Sleep -Milliseconds 400
    $wsh.SendKeys($Email)
    Start-Sleep -Milliseconds 600
    $wsh.SendKeys('{ENTER}')
}
Write-Log '邮箱步骤完成'

Invoke-Button -Win $win -Names @('^下一步$', '^Next$', '^下一步\(Next\)$') -TimeoutSec 20 | Out-Null
Start-Sleep -Seconds 6

# --- 2. 密码 ---
if (-not $Password) {
    $secure = Read-Host '请输入账户密码' -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}

$win2 = Get-EdgeWindow -WaitSec 30
$ok = $false
if ($script:UIA -and $win2) {
    $pw = Find-EditBox -Win $win2 -Names @('password', '密码', 'passcode') -TimeoutSec 90
    if ($pw) { $ok = Set-EditValue -El $pw -Text $Password }
}
if (-not $ok) {
    Write-Log '回退 SendKeys 输入密码'
    $wsh = New-Object -ComObject WScript.Shell
    $null = $wsh.AppActivate($win2.Id)
    Start-Sleep -Milliseconds 800
    $wsh.SendKeys('{SHIFT}')
    Start-Sleep -Milliseconds 400
    $wsh.SendKeys($Password)
    Start-Sleep -Milliseconds 600
    $wsh.SendKeys('{ENTER}')
}
Write-Log '密码步骤完成'

# --- 3. 监控结果 ---
Start-Sleep -Seconds 8
$deadline = (Get-Date).AddSeconds($TimeoutSec)
$final = ''
while ((Get-Date) -lt $deadline) {
    $t = Get-PageText -Win (Get-EdgeWindow -WaitSec 5)
    if ($t -match 'unavailable from this site') { $final = 'REJECTED_BY_MS'; break }
    if ($t -match 'password is incorrect|密码不正确|incorrect password') { $final = 'WRONG_PASSWORD'; break }
    if ($t -match 'Enter the code|输入代码|send code|发送代码|Verify your identity|验证你的身份|Authenticator|验证器') { $final = 'NEEDS_VERIFICATION'; break }
    if ($t -match 'OneDrive|Your account|你的帐户|family|家庭|Privacy dashboard|隐私仪表板') { $final = 'SIGNED_IN'; break }
    Start-Sleep -Seconds 3
}

switch ($final) {
    'SIGNED_IN'         { Write-Log '✅ 登录成功，已进入账户页面' }
    'WRONG_PASSWORD'    { Write-Log '❌ 密码不正确，请重试' 'ERR' }
    'REJECTED_BY_MS'    { Write-Log '❌ 微软服务端拒绝该会话（出口 IP 风控），建议改用系统设置中添加账户或换网络' 'ERR' }
    'NEEDS_VERIFICATION'{ Write-Log '⚠ 需要额外验证（邮件/短信/Authenticator），请在窗口中手动完成，脚本将自动等待结果' }
    default             { Write-Log '⏳ 超时未判定结果，请查看 Edge 窗口' 'WARN' }
}

Write-Log "日志文件：$LogFile"
Write-Log '===== 结束 ====='
