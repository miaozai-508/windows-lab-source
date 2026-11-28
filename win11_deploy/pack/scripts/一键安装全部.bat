@echo off
chcp 65001 >nul
title 一键安装全部
set ROOT=%~dp0
echo ============================================
echo   批量静默安装 F 盘全部安装包
echo ============================================
call :inst "%ROOT%apps\7z2409-x64.exe" "/S"
call :inst "%ROOT%apps\rarw64.exe" "/S"
call :inst "%ROOT%runtime\vc_redist.x64.exe" "/install /quiet /norestart"
call :inst "%ROOT%runtime\vc_redist.x86.exe" "/install /quiet /norestart"
call :inst "%ROOT%runtime\nt48-x86-x64-allos-enu.exe" "/q /norestart"
call :inst "%ROOT%runtime\directx_Jun2010_redist.exe" "/Q /T:DXR"
call :inst "%ROOT%apps\WeChatSetup.exe" "/S"
call :inst "%ROOT%apps\PotPlayer64.exe" "/S"
call :inst "%ROOT%apps\kugou.exe" "/S"
call :inst "%ROOT%apps\ne.exe" "/S"
call :inst "%ROOT%apps\douyin.exe" "/S"
echo.
echo 全部安装指令已下发。
timeout /t 20
exit 0

:inst
if not exist "%~1" (
  echo   [跳过] %~nx1 不存在
  exit /b 0
)
echo   [安装] %~nx1 ...
start /wait "" "%~1" %~2
echo          退出码 %errorlevel%
exit /b 0
