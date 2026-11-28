@echo off
chcp 65001 >nul
title Windows 原生应用与系统工具一键启动
rem ============================================================
rem  启动系统内置原生工具（Win32/UWP 均为原生进程）
rem  用法：双击本文件，或从下方列表选择
rem ============================================================

echo ==========================================================
echo   Windows 原生工具启动器
echo ==========================================================
echo  [1]  设备管理器            devmgmt.msc
echo  [2]  磁盘管理              diskmgmt.msc
echo  [3]  注册表编辑器          regedit
echo  [4]  服务管理              services.msc
echo  [5]  事件查看器            eventvwr.msc
echo  [6]  性能监视器            perfmon
echo  [7]  资源监视器            resmon
echo  [8]  本地组策略            gpedit.msc
echo  [9]  控制面板              control
echo  [10] 系统信息              msinfo32
echo  [11] 远程桌面连接          mstsc
echo  [12] DirectX 诊断          dxdiag
echo  [13] 画图                  mspaint
echo  [14] 计算器                calc
echo  [15] 截图工具              snippingtool
echo  [16] 写字板                write
echo  [17] 字体管理              control fonts
echo  [18] 关于本机              winver
echo  [19] 命令行                cmd
echo  [20] PowerShell            powershell
echo.
echo  [0]  全部依次启动
echo  [Q]  退出
echo.

set /p CHO=请选择 (数字，回车直接退出)：
if "%CHO%"=="" goto :end
if /i "%CHO%"=="q" goto :end

if "%CHO%"=="1"  start devmgmt.msc
if "%CHO%"=="2"  start diskmgmt.msc
if "%CHO%"=="3"  start regedit
if "%CHO%"=="4"  start services.msc
if "%CHO%"=="5"  start eventvwr.msc
if "%CHO%"=="6"  start perfmon
if "%CHO%"=="7"  start resmon
if "%CHO%"=="8"  start gpedit.msc
if "%CHO%"=="9"  start control
if "%CHO%"=="10" start msinfo32
if "%CHO%"=="11" start mstsc
if "%CHO%"=="12" start dxdiag
if "%CHO%"=="13" start mspaint
if "%CHO%"=="14" start calc
if "%CHO%"=="15" start snippingtool
if "%CHO%"=="16" start write
if "%CHO%"=="17" start control fonts
if "%CHO%"=="18" start winver
if "%CHO%"=="19" start cmd
if "%CHO%"=="20" start powershell

if "%CHO%"=="0"  (
  for %%m in (devmgmt.msc diskmgmt.msc regedit services.msc eventvwr.msc perfmon resmon msinfo32 dxdiag control) do start %%m
  echo 已批量启动系统原生工具。
)
:end
echo.
pause
