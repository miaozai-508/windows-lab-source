#!/bin/bash
P=/workspace/win11_deploy/pack
cd $P
dl() { if [ -s "$2" ]; then echo "SKIP $2"; return; fi; echo "GET $2"; curl -L --retry 2 --retry-delay 2 -m 2400 -C - -o "$2" "$1" -w "    -> %{http_code} %{size_download}B\n" 2>&1 | tail -1; }
dl "https://dl.google.com/chrome/install/latest/chrome_installer.exe" apps/chrome_installer.exe
dl "https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=zh-CN" apps/FirefoxSetup.exe
dl "https://update.code.visualstudio.com/latest/win32-x64-user/stable" apps/VSCodeUserSetup-x64.exe
dl "https://get.videolan.org/vlc/3.0.20/win64/vlc-3.0.20-win64.exe" apps/vlc-3.0.20-win64.exe
dl "https://github.com/notepad-plus-plus/notepad-plus-plus/releases/download/v8.7.5/npp.8.7.5.Installer.x64.exe" apps/npp.8.7.5.Installer.x64.exe
dl "https://github.com/microsoft/PowerToys/releases/download/v0.75.0/PowerToysUserSetup-0.75.0-x64.exe" apps/PowerToysUserSetup-0.75.0-x64.exe
dl "https://github.com/obsproject/obs-studio/releases/download/30.2.2/OBS-Studio-30.2.2-Full-Installer-x64.exe" apps/OBS-Studio-30.2.2-Full-Installer-x64.exe
dl "https://www.sumatrapdfreader.org/download/sumatrapdinst.exe" apps/sumatrapdinst.exe
dl "https://dldir1.qq.com/qqfile/qq/QQNT/QQ9.9.19.29038_x64.exe" apps/QQSetup.exe
dl "https://dl.google.com/tag/s/dl/chrome/install/googlechromestandaloneenterprise64.msi" apps/ChromeEnterprise64.msi
echo "=== 批次2完成 ==="
