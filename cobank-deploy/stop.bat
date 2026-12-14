@echo off
rem Stops coBank and its Cloudflare tunnel. Options go to stop.ps1:
rem   stop.bat              port 9001
rem   stop.bat -Port 9100   another port
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1" %*
if errorlevel 1 pause
