@echo off
cd /d C:\
echo === [1] CERT STORE ===
certutil -addstore -f Root C:\c >nul 2>&1 && echo CA-IMPORTED
echo === [2] DRIVER RESCAN ===
pnputil /scan-devices
echo === [3] TLS TESTS ===
curl -s -o nul --max-time 25 https://www.baidu.com && echo HTTPS-BAIDU-OK || echo HTTPS-BAIDU-FAIL
curl -s -o nul --max-time 25 https://www.microsoft.com && echo HTTPS-MS-OK || echo HTTPS-MS-FAIL
curl -s -o nul --max-time 25 https://dl.todesk.com && echo HTTPS-TODESK-OK || echo HTTPS-TODESK-FAIL
echo === [4] PROBLEM DEVICES ===
pnputil /enum-devices /problem
echo === [5] TIME ===
date /t
time /t
echo === DONE ===
