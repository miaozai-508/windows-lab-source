#!/usr/bin/env bash
set -euo pipefail
cd /workspace/win11_deploy

IMG=bootfat.img
OFFSET_SECTORS=2048
OFFSET_BYTES=$((OFFSET_SECTORS * 512))

echo "[1/7] 创建 2GB 镜像..."
rm -f "$IMG"
dd if=/dev/zero of="$IMG" bs=1M count=2048 status=none

echo "[2/7] 写入 MBR 分区表..."
python3 - <<'PY'
import struct
IMG='bootfat.img'
TOTAL=2048*1024*1024//512
START=2048
SECT=TOTAL-START
with open(IMG,'r+b') as f:
    f.seek(0); mbr=bytearray(512)
    def chs(lba):
        h,spt=255,63
        c=lba//(h*spt); hh=(lba//spt)%h; ss=(lba%spt)+1
        if c>1023: c,hh,ss=1023,254,63
        return bytes([hh&0xFF, ((c>>2)&0xC0)|(ss&0x3F), c&0xFF])
    e=bytearray(16)
    e[0]=0x80; e[1:4]=chs(START); e[4]=0x0C
    e[5:8]=chs(START+SECT-1)
    e[8:12]=struct.pack('<I',START); e[12:16]=struct.pack('<I',SECT)
    mbr[446:462]=e; mbr[510]=0x55; mbr[511]=0xAA
    f.write(mbr)
print("  分区表: 起始 2048 扇区, 大小", SECT, "扇区")
PY

echo "[3/7] 写入 syslinux MBR 引导代码..."
dd if=/usr/lib/syslinux/mbr/mbr.bin of="$IMG" bs=1 count=440 conv=notrunc status=none

echo "[4/7] 格式化分区为 FAT32..."
mkfs.fat -F32 --offset "$OFFSET_SECTORS" -n BOOTPE "$IMG" >/dev/null 2>&1

echo "[5/7] 复制引导文件..."
export MTOOLSRC=/tmp/mtoolsrc
cat > /tmp/mtoolsrc <<EOF
drive z: file="$PWD/$IMG" offset=$OFFSET_BYTES
EOF
mcopy -s /tmp/bootfat/boot      z:/
mcopy -s /tmp/bootfat/sources   z:/
mcopy    /tmp/bootfat/bootmgr    z:/
mcopy    autounattend.xml        z:/autounattend.xml
# syslinux 运行时模块
MOD=/usr/lib/syslinux/modules/bios
for m in ldlinux.c32 libcom32.c32 libutil.c32 chain.c32 menu.c32; do
    [ -f "$MOD/$m" ] && mcopy "$MOD/$m" z:/
done
# syslinux 配置
cat > /tmp/syslinux.cfg <<'EOF'
DEFAULT win
PROMPT 1
TIMEOUT 10
LABEL win
  MENU LABEL Windows 11 Setup
  COM32 chain.c32
  APPEND ntldr=/bootmgr
LABEL hd
  MENU LABEL Boot from hard disk
  COM32 chain.c32
  APPEND hd1 0
EOF
mcopy /tmp/syslinux.cfg z:/syslinux.cfg

echo "[6/7] 安装 syslinux 到分区引导记录..."
syslinux --install --offset "$OFFSET_SECTORS" "$IMG" 2>&1

echo "[7/7] 验证..."
mdir z:/ 2>/dev/null | head -12
echo "--- 关键文件 ---"
for f in /bootmgr /boot/BCD /boot/boot.sdi /sources/boot.wim /syslinux.cfg /ldlinux.c32 /chain.c32 /autounattend.xml; do
    if mdir "z:$f" >/dev/null 2>&1; then echo "  [OK] $f"; else echo "  [MISS] $f"; fi
done
