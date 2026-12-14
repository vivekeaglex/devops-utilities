# Stops a running native coBank (cbsapi.exe on the port) and its Cloudflare quick tunnel.
# Only those two are touched: other programs and other tunnels keep running.
#
# Usage:  .\stop.ps1 [-Port 9001]
param(
    [int]$Port = 9001
)
$ErrorActionPreference = 'Stop'

$targets = @{}

# The app: whatever cbsapi.exe listens on the port.
foreach ($c in @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)) {
    $p = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -eq 'cbsapi') { $targets[$p.Id] = "app (cbsapi.exe, port $Port)" }
    elseif ($p) { Write-Warning "Port $Port is held by $($p.ProcessName) (PID $($p.Id)), not coBank: left running" }
}
# The tunnel: cloudflared pointed at this port.
foreach ($proc in Get-CimInstance Win32_Process -Filter "Name = 'cloudflared.exe'" -ErrorAction SilentlyContinue) {
    $cmd = [string]$proc.CommandLine
    if ($cmd -match "localhost:$Port(\s|$|/)") { $targets[[int]$proc.ProcessId] = "Cloudflare tunnel to port $Port" }
}

if ($targets.Count -eq 0) {
    Write-Host "coBank is not running on port $Port." -ForegroundColor Yellow
    exit 0
}

foreach ($id in $targets.Keys) {
    Write-Host "Stopping $($targets[$id]) (PID $id)..."
    Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
}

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
