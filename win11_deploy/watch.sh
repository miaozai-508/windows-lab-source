#!/usr/bin/env bash
cd /workspace/win11_deploy || exit 1
mkdir -p shots
for i in $(seq 1 45); do
  ts=$(date +%H:%M:%S)
  vncdotool -s 127.0.0.1::5900 capture "shots/s_$i.png" >/dev/null 2>&1
  ds=$(qemu-img info -U win11.qcow2 2>/dev/null | awk '/disk size/{print $3$4}')
  rip=$(printf 'info registers\n' | timeout 5 socat - UNIX-CONNECT:/tmp/win11-mon.sock 2>/dev/null | grep -m1 '^RIP=' | cut -d' ' -f1)
  sz=$(stat -c%s "shots/s_$i.png" 2>/dev/null)
  echo "$ts #$i png=${sz}B disk=${ds:-?} $rip"
  sleep 60
done
echo "watch done"
