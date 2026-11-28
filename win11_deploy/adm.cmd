@echo off
cd /d C:\
echo [1] proxy cert
curl -s 10.0.2.2/zp.crt -o z.crt
certutil -addstore -f Root z.crt
echo [2] full ca bundle
curl -s 10.0.2.2/c -o c.pem
certutil -addstore -f Root c.pem
echo [3] device rescan
pnputil /scan-devices
echo [4] tls
curl -s -o nul --max-time 25 https://www.baidu.com && echo TLS-BAIDU-OK || echo TLS-BAIDU-FAIL
curl -s -o nul --max-time 25 https://www.microsoft.com && echo TLS-MS-OK || echo TLS-MS-FAIL
curl -s -o nul --max-time 25 https://dl.todesk.com && echo TLS-TODESK-OK || echo TLS-TODESK-FAIL
echo [5] remaining problem devices
pnputil /enum-devices /problem
echo === ADMIN-DONE ===
