@echo off
cd /d C:\
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v CertificateRevocation /t REG_DWORD /d 0 /f
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings" /v CertificateRevocation /t REG_DWORD /d 0 /f
reg add "HKCU\Software\Policies\Microsoft\Windows\CurrentVersion\Internet Settings" /v CertificateRevocation /t REG_DWORD /d 0 /f
echo [1] revocation-off
curl -s 10.0.2.2/c -o c.pem
certutil -addstore -f Root c.pem
echo [2] ca-imported
curl -o nul https://www.baidu.com && echo BAIDU-OK || echo BAIDU-FAIL
curl -o nul https://dl.todesk.com && echo TODESK-OK || echo TODESK-FAIL
echo === END ===
