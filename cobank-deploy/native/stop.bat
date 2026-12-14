@echo off
rem Stops the native coBank and its Cloudflare tunnel. Same port option as start:
rem   stop.bat            stop on the default port 9001
rem   stop.bat -Port 9100 stop on another port
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1" %*
if errorlevel 1 pause
