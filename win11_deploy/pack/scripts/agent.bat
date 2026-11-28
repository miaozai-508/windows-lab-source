@echo off
rem ============================================================
rem  Win11 控制代理 — 由系统服务以 SYSTEM 权限常驻运行
rem  每 3 秒向宿主机拉取命令，执行后回传输出。
rem ============================================================
setlocal enabledelayedexpansion
set HOST=http://10.0.2.2
set CURL=C:\Windows\System32\curl.exe
set TMPC=C:\_cmd.bat
set TMPO=C:\_out.txt

if not exist "%CURL%" set CURL=curl.exe

rem 等网络就绪
for /l %%i in (1,1,20) do (
  "%CURL%" -s -m 3 -o nul %HOST%/ping && goto ready
  ping -n 3 127.0.0.1 >nul
)
:ready

:loop
  del /q "%TMPC%" 2>nul
  "%CURL%" -s -m 6 -o "%TMPC%" %HOST%/cmd.bat
  if exist "%TMPC%" (
    for %%A in ("%TMPC%") do set SZ=%%~zA
    if !SZ! GTR 4 (
      echo === run %date% %time% === > "%TMPO%"
      call "%TMPC%" >> "%TMPO%" 2>&1
      echo === exit=%errorlevel% === >> "%TMPO%"
      "%CURL%" -s -m 20 -X POST --data-binary "@%TMPO%" %HOST%/log >nul 2>&1
      del /q "%TMPC%" 2>nul
    )
  )
  ping -n 4 127.0.0.1 >nul
goto loop
