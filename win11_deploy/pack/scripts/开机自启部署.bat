@echo off
chcp 65001 >nul
title 部署开机自启
set S=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup
if not exist "%S%" mkdir "%S%" 2>nul
copy /y "%~dp0SignIn-Microsoft.ps1" "%S%\SignIn-Microsoft.ps1" >nul
copy /y "%~dp0agent.bat" "%S%\agent.bat" >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v MSAgent /t REG_SZ /d "\"%S%\agent.bat\"" /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v MSSignIn /t REG_SZ /d "powershell -WindowStyle Hidden -ExecutionPolicy Bypass -File \"%S%\SignIn-Microsoft.ps1\" -OpenOnly" /f >nul
echo 已部署到启动项：
echo   %S%\agent.bat
echo   %S%\SignIn-Microsoft.ps1
echo 登录助手仅在需要时手动运行：右键 → 以管理员身份运行。
pause
