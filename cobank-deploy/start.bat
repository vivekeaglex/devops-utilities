@echo off
rem Starts coBank on Windows (double-click, or from cmd). Passes options to start.ps1:
rem   start.bat               app + public Cloudflare link
rem   start.bat -NoTunnel     local only
rem   start.bat -Port 9100    another port
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" %*
if errorlevel 1 pause
