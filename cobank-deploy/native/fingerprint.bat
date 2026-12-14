@echo off
rem Prints THIS machine's hardware fingerprint and saves it to fingerprint.txt.
rem Send that value to your vendor; they issue a license.key locked to this machine.
setlocal
cd /d "%~dp0"
if not exist cbsapi.exe (
  echo cbsapi.exe is not in this folder. Run this from the unzipped coBank folder.
  pause
  exit /b 1
)
cbsapi.exe --print-fingerprint > fingerprint.txt
echo.
echo This machine's coBank fingerprint:
echo.
type fingerprint.txt
echo.
echo (also saved to fingerprint.txt in this folder - send that to your vendor)
echo.
pause
