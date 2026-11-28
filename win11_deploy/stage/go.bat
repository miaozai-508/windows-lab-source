@echo off
chcp 65001 >nul
title Win11 自动化部署
setlocal

echo ==========================================================
echo   Win11 自动化部署（安装包盘版）
echo ==========================================================

rem ---------- 1. 找到安装包盘 ----------
set "PKG="
for %%d in (D E F G H I J K) do (
  if exist "%%d:\scripts\SignIn-Microsoft.ps1" (
    if not defined PKG set "PKG=%%d:"
  )
)
if not defined PKG (
  echo [错误] 未找到安装包盘（应含 scripts 目录）
  goto :end
)
echo [1/7] 安装包盘位置：%PKG%

rem ---------- 2. 建立工具目录 ----------
if not exist "C:\Tools" mkdir "C:\Tools"
copy /y "%PKG%scripts\*" "C:\Tools\" >nul 2>&1
echo [2/7] 脚本已复制到 C:\Tools

rem ---------- 3. 静默安装应用 ----------
echo [3/7] 开始静默安装（网易云已安装，跳过）...
if exist "%PKG%apps\ne.exe" (
  start /wait "" "%PKG%apps\ne.exe" /S
)
if exist "%PKG%apps\kugou.exe" (
  start /wait "" "%PKG%apps\kugou.exe" /S
  echo        酷狗音乐安装完成
)
if exist "%PKG%apps\douyin.exe" (
  start /wait "" "%PKG%apps\douyin.exe" /S
  echo        抖音安装完成
)

rem ---------- 4. 部署开机自启 ----------
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v MSAgent /t REG_SZ /d "\"C:\Tools\agent.bat\"" /f >nul 2>&1
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v MSSignIn /t REG_SZ /d "powershell -WindowStyle Hidden -ExecutionPolicy Bypass -File \"C:\Tools\SignIn-Microsoft.ps1\" -OpenOnly" /f >nul 2>&1
echo [4/7] 开机自启项已写入（MSAgent / MSSignIn）

rem ---------- 5. 网易云音乐开机自启 ----------
set "NEEXE="
if exist "%ProgramFiles%\Netease\CloudMusic\CloudMusic.exe" set "NEEXE=%ProgramFiles%\Netease\CloudMusic\CloudMusic.exe"
if not defined NEEXE if exist "%ProgramFiles(x86)%\Netease\CloudMusic\CloudMusic.exe" set "NEEXE=%ProgramFiles(x86)%\Netease\CloudMusic\CloudMusic.exe"
if not defined NEEXE if exist "%LOCALAPPDATA%\Netease\CloudMusic\CloudMusic.exe" set "NEEXE=%LOCALAPPDATA%\Netease\CloudMusic\CloudMusic.exe"
if not defined NEEXE if exist "%APPDATA%\NetEase\CloudMusic\cloudmusic.exe" set "NEEXE=%APPDATA%\NetEase\CloudMusic\cloudmusic.exe"
if not defined NEEXE for %%f in ("%LOCALAPPDATA%\Programs\NetEase\CloudMusic\CloudMusic.exe") do if exist "%%f" set "NEEXE=%%f"
if defined NEEXE (
  reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v NetEaseCloudMusic /t REG_SZ /d "\"%NEEXE%\"" /f >nul 2>&1
  echo [5/7] 网易云音乐已设为开机自启：%NEEXE%
) else (
  echo [5/7] 未找到网易云音乐主程序，跳过自启设置
)

rem ---------- 6. 启动命令代理 ----------
start "" cmd /c "C:\Tools\agent.bat"
echo [6/7] 命令代理已启动（可远程下发命令）

rem ---------- 7. 完成 ----------
echo [7/7] 全部完成
echo.
echo 可用工具：
echo   C:\Tools\SignIn-Microsoft.ps1   微软账户自动登录
echo   C:\Tools\下载WindowsISO.ps1      下载微软官方 Windows ISO
echo   C:\Tools\一键安装全部.bat        批量静默安装
echo   C:\Tools\开机自启部署.bat        部署开机自启
echo.
echo DONE
:end
echo DONE > C:\Tools\go.done
timeout /t 10
exit 0
