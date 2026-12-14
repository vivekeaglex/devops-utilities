@echo off
rem Builds the coBank deployable and the shareable zip in deploy\out. Options go to build-deployable.ps1:
rem   build-deployable.bat                  backend + frontend + zip
rem   build-deployable.bat -SkipBackend     frontend changed only
rem   build-deployable.bat -SkipFrontend    backend changed only
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-deployable.ps1" %*
set RC=%errorlevel%
echo.
pause
exit /b %RC%
