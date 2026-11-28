@echo off
set LOG=C:\drv_log.txt
echo ==== driver+agent install ==== > %LOG%
set ISO=
for %%d in (d e f g h i j k l) do if exist %%d:\guest-agent\qemu-ga-x86_64.msi set ISO=%%d
if "%ISO%"=="" goto noiso
echo ISO=%ISO% >> %LOG%
echo [1] vioserial >> %LOG%
pnputil /add-driver %ISO%:\vioserial\w11\amd64\vioser.inf /install >> %LOG% 2>&1
echo [2] viostor >> %LOG%
pnputil /add-driver %ISO%:\viostor\w11\amd64\viostor.inf /install >> %LOG% 2>&1
echo [3] netkvm >> %LOG%
pnputil /add-driver %ISO%:\NetKVM\w11\amd64\netkvm.inf /install >> %LOG% 2>&1
echo [4] balloon >> %LOG%
pnputil /add-driver %ISO%:\Balloon\w11\amd64\balloon.inf /install >> %LOG% 2>&1
echo [5] qemu-ga msi >> %LOG%
msiexec /i %ISO%:\guest-agent\qemu-ga-x86_64.msi /qn /norestart /l*v C:\qga_install.log
echo QGA-EXIT=%errorlevel% >> %LOG%
sc config QEMU-GA start= auto >> %LOG% 2>&1
net start QEMU-GA >> %LOG% 2>&1
echo DONE-ALL >> %LOG%
goto end
:noiso
echo NO-ISO-FOUND >> %LOG%
:end
exit /b 0
