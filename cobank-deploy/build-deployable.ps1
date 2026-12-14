# Builds one deployable folder holding the backend jar and the built frontend.
#
#   deploy\out\cobank\
#     app.jar     Spring Boot API (cbsapi)
#     static\     built coBankFrontend, served by the same jar on the same port
#     start.ps1   starts the jar and, unless -NoTunnel, a Cloudflare quick tunnel
#     start.sh / start.bat, README.md, .env.example, Dockerfile
#     .env        datasource settings copied from the backend .env (stays local: never share it)
#
#   deploy\out\cobank-<yyyyMMdd-HHmm>.zip   the same folder without .env and logs: the package
#                                           to hand to another machine (see README.md inside)
#
# The frontend is built with VITE_API_BASE_URL=/api/v1, so the browser calls the API on the
# origin it loaded the page from: one port locally, one trycloudflare.com link publicly.
#
# Usage:  .\build-deployable.ps1 [-BackendDir C:\vc\github\coBankBackend] [-FrontendDir ..\coBankFrontend] [-SkipBackend] [-SkipFrontend]
param(
    [string]$BackendDir  = 'C:\vc\github\coBankBackend',
    [string]$FrontendDir = (Join-Path $BackendDir '..\coBankFrontend'),
    [switch]$SkipBackend,
    [switch]$SkipFrontend
)
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 turns any stderr line of a native tool (Maven, Vite warnings) into a
# terminating error under 'Stop'; run them under 'Continue' and judge them by exit code.
function Invoke-Native([scriptblock]$Command) {
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $saved }
}

if (-not (Test-Path (Join-Path $BackendDir 'mvnw.cmd'))) {
    throw "coBankBackend not found at '$BackendDir'. Pass -BackendDir <path to your coBankBackend checkout>."
}
$backendDir  = Resolve-Path $BackendDir
$frontendDir = Resolve-Path $FrontendDir
$outDir      = Join-Path $PSScriptRoot 'out\cobank'
New-Item -ItemType Directory -Force $outDir | Out-Null

if (-not $SkipBackend) {
    Write-Host '[1/3] Building backend (mvnw package, tests skipped)...' -ForegroundColor Cyan
    Push-Location $backendDir
    try {
        Invoke-Native { & .\mvnw.cmd -B -q -DskipTests package }
        if ($LASTEXITCODE -ne 0) { throw "Maven build failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
    $jar = Get-ChildItem (Join-Path $backendDir 'cbsapi\target') -Filter '*.jar' |
        Where-Object { $_.Name -notlike '*.original' -and $_.Name -notlike '*-plain.jar' } |
        Sort-Object Length -Descending | Select-Object -First 1
    if (-not $jar) { throw 'No runnable jar in cbsapi\target' }
    Copy-Item $jar.FullName (Join-Path $outDir 'app.jar') -Force
    Write-Host "      app.jar <- $($jar.Name)"
}

if (-not $SkipFrontend) {
    Write-Host '[2/3] Building frontend (vite build, API at /api/v1)...' -ForegroundColor Cyan
    $staticDir = Join-Path $outDir 'static'
    Push-Location $frontendDir
    $prev = $env:VITE_API_BASE_URL
    try {
        if (-not (Test-Path 'node_modules')) { Invoke-Native { npm install --no-audit --no-fund }; if ($LASTEXITCODE -ne 0) { throw 'npm install failed' } }
        # The API base goes in through a throwaway env file for a "deploy" mode (same as
        # build-deployable.sh): .env.deploy.local outranks the frontend's own .env files and is
        # gitignored there (.env.*). A VITE_ variable in the environment would still win, so clear it.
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
    # The built app must call /api/v1 on its own origin; anything else would break every call.
    if (-not (Select-String -Path (Join-Path $staticDir 'assets\*.js') -Pattern '"/api/v1"' -SimpleMatch -List)) {
        throw 'Built frontend does not use /api/v1 as its API base'
    }
}

Write-Host '[3/4] Packaging start scripts, README and settings...' -ForegroundColor Cyan
foreach ($f in 'start.ps1', 'start.sh', 'start.bat', 'stop.ps1', 'stop.sh', 'stop.bat', 'restart.ps1', 'restart.sh', 'restart.bat', 'README.md', '.env.example', 'Dockerfile') {
    Copy-Item (Join-Path $PSScriptRoot $f) $outDir -Force
}
$envFile = Join-Path $backendDir '.env'
if (Test-Path $envFile) { Copy-Item $envFile (Join-Path $outDir '.env') -Force }
else { Write-Warning "No ${envFile}: put SPRING_DATASOURCE_URL/USERNAME/PASSWORD in ${outDir}\.env before starting." }

# The shareable archive leaves out .env (database password), logs and the last tunnel link.
Write-Host '[4/4] Creating shareable archive (no .env, no logs)...' -ForegroundColor Cyan
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$zip = Join-Path $PSScriptRoot "out\cobank-$stamp.zip"
$bsdtar = Join-Path $env:SystemRoot 'System32\tar.exe'
Push-Location (Join-Path $PSScriptRoot 'out')
try {
    if (Test-Path $bsdtar) {
        Invoke-Native { & $bsdtar -a -c -f $zip --exclude 'cobank/.env' --exclude '*.log' --exclude 'cobank/public-url.txt' cobank }
        if ($LASTEXITCODE -ne 0) { throw "Creating $zip failed (exit $LASTEXITCODE)" }
    } else {
        $share = Join-Path $env:TEMP "cobank-share-$stamp\cobank"
        New-Item -ItemType Directory -Force $share | Out-Null
        Get-ChildItem $outDir -Force | Where-Object { $_.Name -ne '.env' -and $_.Name -notlike '*.log' -and $_.Name -ne 'public-url.txt' } |
            Copy-Item -Destination $share -Recurse -Force
        Compress-Archive -Path $share -DestinationPath $zip -Force
        Remove-Item (Split-Path $share) -Recurse -Force
    }
} finally { Pop-Location }

Write-Host ''
Write-Host "Deployable ready: $outDir" -ForegroundColor Green
Write-Host "Start it (with a public Cloudflare link):  & '${outDir}\start.ps1'"
Write-Host "Local only:                                & '${outDir}\start.ps1' -NoTunnel"
Write-Host "Shareable package (for any machine):       $zip  ($([math]::Round((Get-Item $zip).Length / 1MB)) MB)" -ForegroundColor Green
