@echo off
rem Starts the native coBank on Windows (double-click, or from cmd). Passes options to start.ps1:
rem   start.bat               app + public Cloudflare link (license enforced)
rem   start.bat -NoTunnel     local only
rem   start.bat -Port 9100    another port
rem No Java is needed - cbsapi.exe is self-contained. A license.key must be in this folder.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" %*
if errorlevel 1 pause
