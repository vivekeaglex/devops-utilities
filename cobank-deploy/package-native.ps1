# Builds one NATIVE deployable folder: the compiled cbsapi.exe (no Java needed on the client),
# its sidecar DLLs, the built frontend, Windows start/stop scripts and the per-client license
# workflow.
#
#   deploy\out\cobank-native\
#     cbsapi.exe        the whole backend+API as one native Windows binary (no JVM)
#     *.dll             JDK support libraries the exe needs at runtime (ship them together)
#     static\           built coBankFrontend, served by the exe on the same port
#     start.ps1 / .bat  start (license enforced); stop.ps1 / .bat; fingerprint.bat
#     README.md, .env.example
#
#   deploy\out\cobank-native-<yyyyMMdd-HHmm>.zip   the same folder without .env, license.key and
#                                                  logs: the package to hand to a client.
#
# The native exe is a Windows x64 binary, so this bundle is Windows-only. The client needs NO
# Java, Node, Maven or source code - only PostgreSQL and a license.key you issue for their machine.
#
# Usage:  .\package-native.ps1 [-Build] [-SkipFrontend] [-BackendDir C:\vc\github\coBankBackend] [-FrontendDir ..\coBankFrontend]
param(
    [switch]$Build,                 # run build-native.bat first to (re)compile the exe
    [switch]$SkipFrontend,          # keep an existing static\ instead of rebuilding the frontend
    [string]$BackendDir  = 'C:\vc\github\coBankBackend',
    [string]$FrontendDir = (Join-Path $BackendDir '..\coBankFrontend')
)
$ErrorActionPreference = 'Stop'

function Invoke-Native([scriptblock]$Command) {
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $saved }
}

if (-not (Test-Path (Join-Path $BackendDir 'mvnw.cmd'))) {
    throw "coBankBackend not found at '$BackendDir'. Pass -BackendDir <path to your coBankBackend checkout>."
}
$backendDir = Resolve-Path $BackendDir
$targetDir  = Join-Path $backendDir 'cbsapi\target'
$outDir     = Join-Path $PSScriptRoot 'out\cobank-native'

if ($Build) {
    Write-Host '[0/4] Compiling native image (build-native.bat)...' -ForegroundColor Cyan
    $env:BACKEND_DIR = $backendDir
    Invoke-Native { & (Join-Path $PSScriptRoot 'build-native.bat') }
    if ($LASTEXITCODE -ne 0) { throw "Native build failed (exit $LASTEXITCODE)" }
}

$exe = Join-Path $targetDir 'cbsapi.exe'
if (-not (Test-Path $exe)) {
    throw "No $exe. Run '.\deploy\package-native.ps1 -Build' (or deploy\build-native.bat) first to compile it."
}

New-Item -ItemType Directory -Force $outDir | Out-Null

Write-Host '[1/4] Copying native exe and its runtime DLLs...' -ForegroundColor Cyan
Copy-Item $exe $outDir -Force
$dlls = Get-ChildItem $targetDir -Filter '*.dll' -ErrorAction SilentlyContinue
foreach ($d in $dlls) { Copy-Item $d.FullName $outDir -Force }
Write-Host ("      cbsapi.exe ({0} MB) + {1} DLL(s)" -f [math]::Round((Get-Item $exe).Length/1MB), @($dlls).Count)

if (-not $SkipFrontend) {
    Write-Host '[2/4] Building frontend (vite build, API at /api/v1)...' -ForegroundColor Cyan
    $frontendDir = Resolve-Path $FrontendDir
    $staticDir = Join-Path $outDir 'static'
    Push-Location $frontendDir
    $prev = $env:VITE_API_BASE_URL
    $deployEnv = $null
    try {
        if (-not (Test-Path 'node_modules')) { Invoke-Native { npm install --no-audit --no-fund }; if ($LASTEXITCODE -ne 0) { throw 'npm install failed' } }
        $deployEnv = Join-Path $frontendDir '.env.deploy.local'
        Remove-Item env:VITE_API_BASE_URL -ErrorAction SilentlyContinue
        Set-Content -Path $deployEnv -Value 'VITE_API_BASE_URL=/api/v1' -Encoding ascii
        Invoke-Native { npx vite build --mode deploy --outDir $staticDir --emptyOutDir }
        if ($LASTEXITCODE -ne 0) { throw "Frontend build failed (exit $LASTEXITCODE)" }
    } finally {
        if ($deployEnv) { Remove-Item $deployEnv -Force -ErrorAction SilentlyContinue }
        if ($prev) { $env:VITE_API_BASE_URL = $prev }
        Pop-Location
    }
} elseif (-not (Test-Path (Join-Path $outDir 'static\index.html'))) {
    Write-Warning "No static\index.html in $outDir and -SkipFrontend given: the bundle will serve the API only."
}

Write-Host '[3/4] Copying start/stop scripts, README and settings...' -ForegroundColor Cyan
$nativeTemplates = Join-Path $PSScriptRoot 'native'
foreach ($f in 'start.ps1', 'start.bat', 'stop.ps1', 'stop.bat', 'fingerprint.bat', 'README.md') {
    Copy-Item (Join-Path $nativeTemplates $f) $outDir -Force
}
Copy-Item (Join-Path $PSScriptRoot '.env.example') $outDir -Force

Write-Host '[4/4] Creating shareable archive (no .env, license.key or logs)...' -ForegroundColor Cyan
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$zip = Join-Path $PSScriptRoot "out\cobank-native-$stamp.zip"
$bsdtar = Join-Path $env:SystemRoot 'System32\tar.exe'
Push-Location (Join-Path $PSScriptRoot 'out')
try {
    if (Test-Path $bsdtar) {
        Invoke-Native { & $bsdtar -a -c -f $zip --exclude 'cobank-native/.env' --exclude 'cobank-native/license.key' --exclude '*.log' --exclude 'cobank-native/public-url.txt' cobank-native }
        if ($LASTEXITCODE -ne 0) { throw "Creating $zip failed (exit $LASTEXITCODE)" }
    } else {
        $share = Join-Path $env:TEMP "cobank-native-share-$stamp\cobank-native"
        New-Item -ItemType Directory -Force $share | Out-Null
        Get-ChildItem $outDir -Force | Where-Object { $_.Name -notin '.env','license.key','public-url.txt' -and $_.Name -notlike '*.log' } |
            Copy-Item -Destination $share -Recurse -Force
        Compress-Archive -Path $share -DestinationPath $zip -Force
        Remove-Item (Split-Path $share) -Recurse -Force
    }
} finally { Pop-Location }

Write-Host ''
Write-Host "Native deployable ready: $outDir" -ForegroundColor Green
Write-Host "Shareable package:       $zip  ($([math]::Round((Get-Item $zip).Length / 1MB)) MB)" -ForegroundColor Green
Write-Host ''
Write-Host "Per-client license: the client runs fingerprint.bat and sends you fingerprint.txt;" -ForegroundColor Cyan
Write-Host "then you issue a license with:" -ForegroundColor Cyan
Write-Host "  .\issue-license.ps1 -ClientId ACME -Fingerprint <value> -Expires 2027-12-31" -ForegroundColor Cyan
