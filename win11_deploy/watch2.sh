#!/usr/bin/env bash
cd /workspace/win11_deploy || exit 1
mkdir -p shots2
for i in $(seq 1 40); do
  ts=$(date +%H:%M:%S)
  vncdotool -s 127.0.0.1::5900 capture "shots2/w_$i.png" >/dev/null 2>&1
  col=$(python3 -c "
from PIL import Image
try:
    im=Image.open('shots2/w_$i.png').convert('RGB'); print(len(im.getcolors(maxcolors=2000000)))
except Exception as e: print('err')
" 2>/dev/null)
  ds=$(qemu-img info -U win11.qcow2 2>/dev/null | awk -F': ' '/disk size/{print $2}')
  rip=$(printf 'info registers\n' | timeout 5 socat - UNIX-CONNECT:/tmp/win11-mon.sock 2>/dev/null | grep -m1 '^RIP=' | cut -d' ' -f1)
  echo "$ts #$i colors=$col disk=${ds:-?} $rip"
  sleep 120
done
echo done
