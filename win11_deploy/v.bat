@echo off
set LOG=C:\virtio_log.txt
echo === virtio driver install === > %LOG%
set ISO=
for %%d in (d e f g h) do if exist %%d:\viostor\w11\amd64\viostor.inf set ISO=%%d
echo ISO drive = %ISO% >> %LOG%
if "%ISO%"=="" goto nodrive
pnputil /add-driver %ISO%:\viostor\w11\amd64\viostor.inf /install >> %LOG% 2>&1
pnputil /add-driver %ISO%:\NetKVM\w11\amd64\netkvm.inf /install >> %LOG% 2>&1
pnputil /add-driver %ISO%:\Balloon\w11\amd64\balloon.inf /install >> %LOG% 2>&1
pnputil /add-driver %ISO%:\vioserial\w11\amd64\vioser.inf /install >> %LOG% 2>&1
echo INSTALL-DONE >> %LOG%
goto done
:nodrive
echo NO-ISO-DRIVE >> %LOG%
:done
curl -s -o nul http://10.0.2.2/done-virtio
echo FINISHED >> %LOG%
