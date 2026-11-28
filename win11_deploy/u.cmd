@echo off
cd /d C:\
echo ==== STEP1: CA CERT UPDATE ====
curl -s -o cacert.pem http://10.0.2.2/cacert.pem
if exist cacert.pem certutil -addstore -f Root cacert.pem
echo ==== STEP2: MS ROOT LIST ====
certutil -generateSSTFromWU roots.sst
if exist roots.sst certutil -addstore -f Root roots.sst
echo ==== STEP3: DRIVER RESCAN ====
pnputil /scan-devices
echo ==== STEP4: PROBLEM DEVICES ====
pnputil /enum-devices /problem
echo ==== STEP5: ALL DEVICES ====
pnputil /enum-devices /connected
echo ==== DONE ====
