# Starts the coBank deployable (app.jar + static\ beside this script) on one port and, unless
# -NoTunnel, opens a Cloudflare quick tunnel to it and prints the public trycloudflare.com link.
# Ctrl+C stops the backend and the tunnel together.
#
# Usage:  .\start.ps1 [-Port 9001] [-NoTunnel]
param(
    [int]$Port = 9001,
    [switch]$NoTunnel
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

$jar = Join-Path $here 'app.jar'
$static = Join-Path $here 'static'
if (-not (Test-Path $jar))    { throw "Missing ${jar}: run deploy\build-deployable.ps1 first" }
if (-not (Test-Path (Join-Path $static 'index.html'))) { throw "Missing ${static}\index.html: run deploy\build-deployable.ps1 first" }

# Datasource settings: KEY=VALUE lines, # for comments; the last uncommented line of a key wins.
$envFile = Join-Path $here '.env'
if (Test-Path $envFile) {
    foreach ($line in Get-Content $envFile) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            Set-Item -Path "env:$($Matches[1])" -Value $Matches[2].Trim().Trim('"')
        }
    }
}
if (-not $env:SPRING_DATASOURCE_URL) {
    throw "SPRING_DATASOURCE_URL is not set: copy .env.example to .env in $here and fill in the database settings"
}

# Java 21 or newer runs app.jar; say so plainly rather than with a JVM stack trace.
$javaCmd = Get-Command java -ErrorAction SilentlyContinue
if (-not $javaCmd) { throw 'Java is not installed or not on PATH: install Java 21+ (winget install EclipseAdoptium.Temurin.21.JRE), then open a new terminal' }
$savedPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$javaVersionLine = (& $javaCmd.Source -version 2>&1 | ForEach-Object { "$_" } | Select-Object -First 1)
$ErrorActionPreference = $savedPref
if ($javaVersionLine -match 'version "(\d+)(\.(\d+))?') {
    $javaMajor = [int]$Matches[1]; if ($javaMajor -eq 1) { $javaMajor = [int]$Matches[3] }
    if ($javaMajor -lt 21) { throw "Java $javaMajor found ($($javaCmd.Source)); coBank needs Java 21 or newer" }
}

$tunnel = $null
$publicUrl = $null
$origins = @("http://localhost:$Port", "http://127.0.0.1:$Port")

try {
    if (-not $NoTunnel) {
        $cf = Get-Command cloudflared -ErrorAction SilentlyContinue
        if (-not $cf) { throw 'cloudflared is not installed or not on PATH (winget install Cloudflare.cloudflared), or pass -NoTunnel' }
        $cfLog = Join-Path $here 'cloudflared.log'
        if (Test-Path $cfLog) { Remove-Item $cfLog -Force }
        Write-Host "Opening Cloudflare quick tunnel to http://localhost:$Port ..." -ForegroundColor Cyan
        $tunnel = Start-Process -FilePath $cf.Source -PassThru -WindowStyle Hidden `
            -ArgumentList @('tunnel', '--url', "http://localhost:$Port", '--no-autoupdate') `
            -RedirectStandardError $cfLog -RedirectStandardOutput (Join-Path $here 'cloudflared.out.log')
        for ($i = 0; $i -lt 60 -and -not $publicUrl; $i++) {
            Start-Sleep -Milliseconds 500
            if (Test-Path $cfLog) {
                $m = Select-String -Path $cfLog -Pattern 'https://[a-z0-9-]+\.trycloudflare\.com' | Select-Object -First 1
                if ($m) { $publicUrl = $m.Matches[0].Value }
            }
            if ($tunnel.HasExited) { break }
        }
        if ($publicUrl) { $origins += $publicUrl }
        else { Write-Warning "No tunnel URL yet: see $cfLog. The app still starts locally." }
    }

    # The page and the API share one origin, so CORS only matters for other callers; the tunnel
    # URL is added anyway in case a proxy rewrites the Host header.
    $env:CORS_ALLOWED_ORIGINS = ($origins -join ',')
    $staticUri = ([Uri]((Resolve-Path $static).Path + '\')).AbsoluteUri

    Write-Host ''
    Write-Host '=================================================================' -ForegroundColor Green
    Write-Host "  Local   : http://localhost:$Port" -ForegroundColor Green
    if ($publicUrl) { Write-Host "  Public  : $publicUrl" -ForegroundColor Green }
    Write-Host "  Swagger : http://localhost:$Port/swagger-ui.html"
    Write-Host '  (the public link may take ~30s after the backend is up to resolve)'
    Write-Host '=================================================================' -ForegroundColor Green
    if ($publicUrl) { Set-Content -Path (Join-Path $here 'public-url.txt') -Value $publicUrl -Encoding ascii }
    Write-Host ''

    & java -jar $jar "--server.port=$Port" "--spring.web.resources.static-locations=$staticUri"
} finally {
    if ($tunnel -and -not $tunnel.HasExited) { Stop-Process -Id $tunnel.Id -Force -ErrorAction SilentlyContinue }
}
