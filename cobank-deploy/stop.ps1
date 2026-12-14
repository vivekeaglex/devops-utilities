# Stops a running coBank (the java app.jar on the port) and its Cloudflare quick tunnel.
# Only those two are touched: other Java programs and other tunnels keep running.
#
# Usage:  .\stop.ps1 [-Port 9001]
param(
    [int]$Port = 9001
)
$ErrorActionPreference = 'Stop'

function Get-CommandLines {
    Get-CimInstance Win32_Process -Filter "Name = 'java.exe' OR Name = 'javaw.exe' OR Name = 'cloudflared.exe'" |
        Select-Object ProcessId, Name, CommandLine
}

$targets = @{}

# The app: whatever java listens on the port, plus any java started for app.jar on that port.
foreach ($c in @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)) {
    $p = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -match '^javaw?$') { $targets[$p.Id] = "app (java, port $Port)" }
    elseif ($p) { Write-Warning "Port $Port is held by $($p.ProcessName) (PID $($p.Id)), not coBank: left running" }
}
foreach ($proc in Get-CommandLines) {
    $cmd = [string]$proc.CommandLine
    if ($proc.Name -match '^javaw?\.exe$' -and $cmd -match 'app\.jar' -and $cmd -match "--server\.port=$Port(\s|$)") {
        $targets[[int]$proc.ProcessId] = "app (java, port $Port)"
    }
    if ($proc.Name -eq 'cloudflared.exe' -and $cmd -match "localhost:$Port(\s|$|/)") {
        $targets[[int]$proc.ProcessId] = "Cloudflare tunnel to port $Port"
    }
}

if ($targets.Count -eq 0) {
    Write-Host "coBank is not running on port $Port." -ForegroundColor Yellow
    exit 0
}

foreach ($id in $targets.Keys) {
    Write-Host "Stopping $($targets[$id]) (PID $id)..."
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
}

# Wait until the processes are gone and the port is free, so a start right after can bind it.
for ($i = 0; $i -lt 40; $i++) {
    $alive = @($targets.Keys | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
    $listening = @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
    if ($alive.Count -eq 0 -and $listening.Count -eq 0) { break }
    Start-Sleep -Milliseconds 250
}

Remove-Item (Join-Path $PSScriptRoot 'public-url.txt') -ErrorAction SilentlyContinue
if (@(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Warning "Port $Port is still in use."
    exit 1
}
Write-Host "coBank stopped (port $Port is free)." -ForegroundColor Green
