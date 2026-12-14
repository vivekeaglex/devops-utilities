@echo off
setlocal enabledelayedexpansion
rem ============================================================================
rem  VENDOR build: compile coBank to a native Windows executable (cbsapi.exe).
rem  Run on the vendor build machine (NOT on client machines). Produces
rem  cbsapi\target\cbsapi.exe + its sidecar DLLs, which deploy\package-native.ps1
rem  then bundles for a client.
rem
rem  Requirements on this build machine (see deploy\README-native.md):
rem    - GraalVM for JDK 25+  (Spring Boot 4's reachability metadata needs 23+)
rem    - Visual Studio 2019/2022/2026 Build Tools with the C++ workload (MSVC)
rem    - Smart App Control OFF  (SAC blocks native-image's helper exes: error 4551)
rem
rem  Overrides (optional environment variables):
rem    BACKEND_DIR    coBankBackend checkout (default C:\vc\github\coBankBackend)
rem    GRAALVM_HOME   path to GraalVM (else newest C:\Program Files\Java\graalvm*)
rem    GRAAL_TMP      scratch dir for the build (default C:\vc\graal-tmp)
rem ============================================================================

echo [build-native] checking Smart App Control...
for /f "tokens=3" %%A in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy" /v VerifiedAndReputablePolicyState 2^>nul ^| find "VerifiedAndReputablePolicyState"') do set "SAC=%%A"
if "!SAC!"=="0x1" (
  echo.
  echo   ERROR: Smart App Control is ON. It blocks native-image's helper exes
  echo   with "CreateProcess error=4551". Turn it OFF in Windows Security ^>
  echo   App ^& browser control ^> Smart App Control, reboot, and re-run.
  echo.
  exit /b 1
)

rem --- locate GraalVM ---
if not defined GRAALVM_HOME (
  for /f "delims=" %%D in ('dir /b /ad /o-n "C:\Program Files\Java\graalvm*" 2^>nul') do (
    if not defined GRAALVM_HOME set "GRAALVM_HOME=C:\Program Files\Java\%%D"
  )
)
if not defined GRAALVM_HOME (
  echo ERROR: no GraalVM found. Install GraalVM for JDK 25+ or set GRAALVM_HOME.
  exit /b 1
)
if not exist "%GRAALVM_HOME%\bin\native-image.cmd" (
  echo ERROR: %GRAALVM_HOME% has no bin\native-image.cmd ^(not a GraalVM?^).
  exit /b 1
)
set "JAVA_HOME=%GRAALVM_HOME%"
set "PATH=%GRAALVM_HOME%\bin;%PATH%"
echo [build-native] GraalVM: %GRAALVM_HOME%

rem --- locate and load MSVC (vcvars64.bat) via vswhere ---
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "VCVARS="
if exist "%VSWHERE%" (
  for /f "usebackq delims=" %%I in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do set "VSDIR=%%I"
  if defined VSDIR if exist "!VSDIR!\VC\Auxiliary\Build\vcvars64.bat" set "VCVARS=!VSDIR!\VC\Auxiliary\Build\vcvars64.bat"
)
if not defined VCVARS if exist "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" set "VCVARS=C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if not defined VCVARS (
  echo ERROR: MSVC not found. Install "Build Tools for Visual Studio" with the
  echo   "Desktop development with C++" workload.
  exit /b 1
)
echo [build-native] MSVC: %VCVARS%
call "%VCVARS%" >nul
if errorlevel 1 ( echo ERROR: failed to load MSVC environment & exit /b 1 )
where cl >nul 2>nul || ( echo ERROR: cl.exe not on PATH after vcvars & exit /b 1 )

rem --- scratch dir (keep it on a drive your antivirus excludes if Defender quarantines helpers) ---
if not defined GRAAL_TMP set "GRAAL_TMP=C:\vc\graal-tmp"
if not exist "%GRAAL_TMP%" mkdir "%GRAAL_TMP%"
set "TEMP=%GRAAL_TMP%"
set "TMP=%GRAAL_TMP%"
echo [build-native] scratch: %GRAAL_TMP%

if not defined BACKEND_DIR set "BACKEND_DIR=C:\vc\github\coBankBackend"
if not exist "%BACKEND_DIR%\mvnw.cmd" (
  echo ERROR: coBankBackend not found at "%BACKEND_DIR%".
  echo   Set BACKEND_DIR to your coBankBackend checkout and re-run.
  exit /b 1
)
cd /d "%BACKEND_DIR%"
echo [build-native] repo: %CD%

echo.
echo [build-native] (1/2) installing enhanced 'common' to local repo...
call mvnw.cmd -q -pl common clean install -DskipTests -Djacoco.skip=true -Dspotbugs.skip=true
if errorlevel 1 ( echo ERROR: common install failed & exit /b 1 )

echo.
echo [build-native] (2/2) compiling native image (this takes several minutes)...
call mvnw.cmd -Pnative -pl cbsapi -DskipTests -Djacoco.skip=true -Dspotbugs.skip=true clean package native:compile
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (
  echo [build-native] DONE: %CD%\cbsapi\target\cbsapi.exe
) else (
  echo [build-native] FAILED (exit %RC%). See the error above and any
  echo   cbsapi\target\svm_err_*.md report.
)
endlocal & exit /b %RC%
