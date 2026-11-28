@echo off
reg add "HKCU\Console\%%Startup" /v DelegationConsole /t REG_SZ /d {00000000-0000-0000-0000-000000000000} /f
reg add "HKCU\Console\%%Startup" /v DelegationTerminal /t REG_SZ /d {00000000-0000-0000-0000-000000000000} /f
echo [1] default-terminal=conhost
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings" /v CertificateRevocation /t REG_DWORD /d 0 /f
echo [2] revocation=off
echo === FIX4-DONE ===
