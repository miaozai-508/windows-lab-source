@echo off
curl --ssl-no-revoke -o nul https://dl.todesk.com && echo T1-OK || echo T1-FAIL
curl --ssl-no-revoke -o nul https://www.microsoft.com && echo T2-OK || echo T2-FAIL
curl --ssl-no-revoke -o nul https://www.baidu.com && echo T3-OK || echo T3-FAIL
echo === END2 ===
