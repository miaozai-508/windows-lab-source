#!/bin/bash
P=/workspace/win11_deploy/pack/apps
cd "$P" || exit 1
dl() { 
  f="$2"
  if [ -s "$f" ] && [ $(stat -c%s "$f") -gt 100000 ]; then echo "SKIP $f ($(stat -c%s "$f")B)"; return; fi
  echo "GET $f <- $1"
  curl -L --retry 3 --retry-delay 2 -m 1800 -o "$f" "$1" -w "    -> %{http_code} %{size_download}B\n" 2>&1 | tail -1
}
dl "https://download3.videolan.org/videolan/vlc/3.0.21/win64/vlc-3.0.21-win64.exe" vlc-3.0.21-win64.exe
dl "https://github.com/notepad-plus-plus/notepad-plus-plus/releases/download/v8.7.5/npp.8.7.5.Installer.x64.exe" npp.8.7.5.Installer.x64.exe
dl "https://github.com/obsproject/obs-studio/releases/download/30.2.3/OBS-Studio-30.2.3-Full-Installer-x64.exe" OBS-Studio-30.2.3-Full-Installer-x64.exe
dl "https://www.sumatrapdfreader.org/dl/SumatraPDF-3.5.2-64-install.exe" sumatrapdinst.exe
dl "https://dldir1.qq.com/qqfile/qq/QQNT/QQ9.9.18.29025/QQ9.9.18.29025_x64.exe" QQSetup.exe
dl "https://dldir1.qq.com/qqfile/qq/QQNT/Windows/QQ_9.9.17_240926_x64_01.exe" QQSetup2.exe
echo "=== 批次3完成 ==="
