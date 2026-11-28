#!/bin/bash
# 下载 Windows 全套安装包到本地暂存区
P=/workspace/win11_deploy/pack
cd $P
dl() { # url outfile
  if [ -s "$2" ]; then echo "SKIP $2"; return; fi
  echo "GET  $2"
  curl -L --retry 3 --retry-delay 3 -m 1800 -C - -o "$2" "$1" -w "    -> %{http_code} %{size_download}B\n" 2>&1 | tail -1
}
dl "https://www.7-zip.org/a/7z2409-x64.exe" apps/7z2409-x64.exe
dl "https://www.rarlab.com/rar/rarw64.exe" apps/rarw64.exe
dl "https://aka.ms/vs/17/release/vc_redist.x64.exe" runtime/vc_redist.x64.exe
dl "https://aka.ms/vs/17/release/vc_redist.x86.exe" runtime/vc_redist.x86.exe
dl "https://go.microsoft.com/fwlink/?linkid=2085155" runtime/nt48-x86-x64-allos-enu.exe
dl "https://download.microsoft.com/download/8/4/A/84A35BF1-DAFE-4AE8-82AF-AD2AE20B6B14/directx_Jun2010_redist.exe" runtime/directx_Jun2010_redist.exe
dl "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso" drivers/virtio-win.iso
dl "https://dldir1v6.qq.com/weixin/Windows/WeChatSetup.exe" apps/WeChatSetup.exe
dl "https://potplayer.daum.net/64/PotPlayer64.exe" apps/PotPlayer64.exe
dl "https://go.microsoft.com/fwlink/?LinkID=691129" win/MediaCreationTool-Win10.exe
echo "=== 完成 ==="; ls -lhR $P | head -60
