@echo off
chcp 65001 >nul
title Microsoft 账户自动登录
echo ============================================
echo   Microsoft 账户自动登录助手
echo   1) 打开 Edge 登录页
echo   2) 自动填写邮箱与密码
echo   3) 遇到验证时停下等你手动完成
echo ============================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0SignIn-Microsoft.ps1"
echo.
pause
