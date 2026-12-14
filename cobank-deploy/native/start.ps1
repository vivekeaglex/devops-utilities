# Starts the coBank native app (cbsapi.exe + static\ beside this script) on one port and, unless
# -NoTunnel, opens a Cloudflare quick tunnel and prints the public trycloudflare.com link.
# The per-client license is enforced: a missing or wrong-machine license.key stops the app at once.
# Ctrl+C stops the app and the tunnel together. No Java is needed - the exe is self-contained.
#
# Usage:  .\start.ps1 [-Port 9001] [-NoTunnel] [-NoLicense]
param(
    [int]$Port = 9001,
    [switch]$NoTunnel,
    [switch]$NoLicense      # vendor/testing only: run without license enforcement
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

$exe    = Join-Path $here 'cbsapi.exe'
$static = Join-Path $here 'static'
if (-not (Test-Path $exe)) { throw "Missing ${exe}: this folder must hold cbsapi.exe (from the native package)" }

# License pre-check: fail early with the machine fingerprint so the operator knows what to send.
if (-not $NoLicense) {
    $license = Join-Path $here 'license.key'
    if (-not (Test-Path $license)) {
        $fp = (& $exe --print-fingerprint 2>&1 | Select-Object -First 1)
        Write-Host ''
        Write-Host '=================================================================' -ForegroundColor Yellow
        Write-Host '  No license.key in this folder - coBank will not start.' -ForegroundColor Yellow
        Write-Host "  This machine's fingerprint:" -ForegroundColor Yellow
        Write-Host "    $fp" -ForegroundColor White
        Write-Host '  Send that value to your vendor and place the license.key they' -ForegroundColor Yellow
        Write-Host '  return into this folder, then start again.' -ForegroundColor Yellow
        Write-Host '=================================================================' -ForegroundColor Yellow
        exit 1
    }
}

# Datasource settings: KEY=VALUE lines, # for comments.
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

    $env:CORS_ALLOWED_ORIGINS = ($origins -join ',')

    $exeArgs = @("--server.port=$Port")
    if (Test-Path (Join-Path $static 'index.html')) {
        $staticUri = ([Uri]((Resolve-Path $static).Path + '\')).AbsoluteUri
        $exeArgs += "--spring.web.resources.static-locations=$staticUri"
    }
    if (-not $NoLicense) { $exeArgs += '--cobank.license.enforce=true' }

    Write-Host ''
    Write-Host '=================================================================' -ForegroundColor Green
    Write-Host "  Local   : http://localhost:$Port" -ForegroundColor Green
    if ($publicUrl) { Write-Host "  Public  : $publicUrl" -ForegroundColor Green }
    Write-Host "  Swagger : http://localhost:$Port/swagger-ui.html"
    Write-Host '=================================================================' -ForegroundColor Green
    if ($publicUrl) { Set-Content -Path (Join-Path $here 'public-url.txt') -Value $publicUrl -Encoding ascii }
    Write-Host ''

    & $exe @exeArgs
} finally {
    if ($tunnel -and -not $tunnel.HasExited) { Stop-Process -Id $tunnel.Id -Force -ErrorAction SilentlyContinue }
}
