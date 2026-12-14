@echo off
rem Restarts coBank: stops it, then starts it again in this window. Options go to restart.ps1:
rem   restart.bat               app + public Cloudflare link
rem   restart.bat -NoTunnel     local only
rem   restart.bat -Port 9100    another port
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0restart.ps1" %*
if errorlevel 1 pause
