@echo off
set LOG=C:\music_log.txt
echo === start %date% %time% === > %LOG%
echo [1/4] netease install >> %LOG%
start /wait "" "%~dp0ne.exe" /S
echo ne-exit=%errorlevel% >> %LOG%
echo [2/4] kugou install >> %LOG%
start /wait "" "%~dp0kg.exe" /S
echo kg-exit=%errorlevel% >> %LOG%
echo [3/4] verify >> %LOG%
if exist "C:\Program Files (x86)\Netease\CloudMusic\cloudmusic.exe" (echo NETEASE-OK >> %LOG%) else (echo NETEASE-MISSING >> %LOG%)
if exist "C:\Program Files (x86)\KuGou\KGMusic\KuGou.exe" (echo KUGOU-OK >> %LOG%) else (echo KUGOU-MISSING >> %LOG%)
echo [4/4] done >> %LOG%
echo ALLDONE >> %LOG%
