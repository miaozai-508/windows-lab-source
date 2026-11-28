<#
================================================================================
  下载WindowsISO.ps1  —  自动获取微软官方 Windows ISO 直链并下载到本盘
================================================================================
  作用：
    调用微软软件下载接口（与浏览器上 microsoft.com/software-download 同一套接口），
    自动解析出官方 ISO 的真实下载地址（software-download.microsoft.com），
    再用 BITS/curl 把 ISO 存到本盘（默认 F:\ISO）。

  支持：
    -Windows 11 24H2/25H2 简体中文 x64
    - Windows 10 简体中文 x64
    - 可选 Windows 11 英文国际版

  用法（右键以管理员身份运行）：
    powershell -ExecutionPolicy Bypass -File 下载WindowsISO.ps1
    powershell -ExecutionPolicy Bypass -File 下载WindowsISO.ps1 -Product Win11 -Lang zh-cn
    powershell -ExecutionPolicy Bypass -File 下载WindowsISO.ps1 -Product Win10 -Lang zh-cn
    powershell -ExecutionPolicy Bypass -File 下载WindowsISO.ps1 -ListOnly
#>

[CmdletBinding()]
param(
    [ValidateSet('Win11', 'Win10')]
    [string]$Product = 'Win11',
    [string]$Lang = 'zh-cn',
    [string]$OutDir = 'C:\ISO',
    [switch]$ListOnly
)

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $env:TEMP 'win-iso.log'

function Write-Log {
    param([string]$m, [string]$l = 'INFO')
    $s = '{0} [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $l, $m
    Write-Host $s
    try { Add-Content $LogFile $s -Encoding UTF8 } catch { }
}

function Get-Page {
    param([string]$Url)
    try {
        Write-Log "抓取页面 $Url"
        $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 60 `
             -Headers @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/125 Safari/537.36' }
        return $r.Content
    } catch {
        Write-Log "页面抓取失败：$($_.Exception.Message)" 'ERR'
        return $null
    }
}

function Get-EditionIds {
    param([string]$Html)
    # 页面里内嵌了各版本的 id / sku / 名称
    $ids = @()
    foreach ($m in [regex]::Matches($Html, '\{[^{}]*?"sku"\s*:\s*"(?<sku>[^"]+)"[^{}]*?\}')) {
        $sku = $m.Groups['sku'].Value
        $idm = [regex]::Match($m.Value, '"(?:productEditionId|editionId|id)"\s*:\s*"(?<id>[^"]+)"')
        $nm = [regex]::Match($m.Value, '"(?:friendlyName|displayName|name)"\s*:\s*"(?<name>[^"]+)"')
        if ($idm.Success -and $sku) {
            $ids += [pscustomobject]@{
                Id   = $idm.Groups['id'].Value
                Sku  = $sku
                Name = if ($nm.Success) { $nm.Groups['name'].Value } else { '' }
            }
        }
    }
    return $ids
}

function Get-DownloadLinks {
    param([string]$Id, [string]$Sku, [string]$FriendlyName, [string]$Lang)
    $sid = [guid]::NewGuid().ToString()
    $url = 'https://www.microsoft.com/software-download-connector/api/getskuinformationbyproductedition' +
           "?profile=606624d44113&productEditionId=$([uri]::EscapeDataString($Id))" +
           "&SKU=$([uri]::EscapeDataString($Sku))" +
           "&friendlyFileName=$([uri]::EscapeDataString($FriendlyName))" +
           "&locale=$Lang&includeQualityUpdates=true&SessionID=$sid"
    Write-Log "查询接口：$($FriendlyName) [$Sku]"
    try {
        $j = Invoke-RestMethod -Uri $url -TimeoutSec 60 -Headers @{ 'User-Agent' = 'Mozilla/5.0' }
        $links = @()
        foreach ($p in $j) {
            if ($p.Files) {
                foreach ($f in $p.Files) {
                    if ($f.uri -and $f.uri -match '\.iso$') { $links += $f.uri }
                }
            }
        }
        return $links
    } catch {
        Write-Log "接口查询失败：$($_.Exception.Message)" 'WARN'
        return @()
    }
}

function Save-File {
    param([string]$Url, [string]$Dest)
    Write-Log "下载：$(Split-Path $Dest -Leaf)"
    try {
        if (Get-Command Start-BitsTransfer -ErrorAction SilentlyContinue) {
            Start-BitsTransfer -Source $Url -Destination $Dest -DisplayName 'Windows ISO' -ErrorAction Stop
        } else {
            & curl.exe -L --retry 3 -C - -o $Dest $Url
        }
        $len = (Get-Item $Dest).Length
        Write-Log ("完成：{0}  {1:N2} GB" -f (Split-Path $Dest -Leaf), ($len / 1GB))
        return $true
    } catch {
        Write-Log "下载失败：$($_.Exception.Message)" 'ERR'
        return $false
    }
}

# --------------------------------------------------------------------------
Write-Log '===== Windows ISO 获取器 ====='
$page = if ($Product -eq 'Win11') {
    'https://www.microsoft.com/software-download/windows11'
} else {
    'https://www.microsoft.com/software-download/windows10'
}

$html = Get-Page $page
if (-not $html) {
    Write-Log '无法访问微软下载页。请在浏览器中打开该页面手动选择版本下载，或检查网络。' 'ERR'
    exit 1
}

$eds = Get-EditionIds $html
if ($eds.Count -eq 0) {
    Write-Log '页面结构已变化，未能解析出版本列表。' 'ERR'
    Write-Log "备用办法：浏览器打开 $page 手动选择「简体中文」下载，保存到本盘 ISO 目录。"
    exit 2
}

Write-Log "解析到 $($eds.Count) 个版本"
$all = @()
foreach ($e in $eds) {
    Write-Log "· $($e.Name) [sku=$($e.Sku)]"
    $all += Get-DownloadLinks -Id $e.Id -Sku $e.Sku -FriendlyName $e.Name -Lang $Lang
}

$all = $all | Select-Object -Unique
if ($all.Count -eq 0) {
    Write-Log '未取到 ISO 直链，请改用浏览器手动下载。' 'ERR'
    exit 3
}

Write-Log "共取到 $($all.Count) 条直链："
$all | ForEach-Object { Write-Log "  $_" }

if ($ListOnly) { exit 0 }

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$OutDir = (Resolve-Path $OutDir).Path

foreach ($u in $all) {
    $name = [System.IO.Path]::GetFileName(([uri]$u).AbsolutePath)
    $dest = Join-Path $OutDir $name
    if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 1GB) {
        Write-Log "已存在，跳过：$name"
        continue
    }
    Save-File -Url $u -Dest $dest | Out-Null
}

Write-Log "ISO 目录：$OutDir"
Write-Log '===== 结束 ====='
