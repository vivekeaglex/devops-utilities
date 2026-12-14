# Restarts coBank: stops the running app and tunnel on the port (stop.ps1), then starts them
# again in this window (start.ps1). Run it from another window than the one running the app.
# The public link changes on every restart (Cloudflare quick tunnels are temporary).
#
# Usage:  .\restart.ps1 [-Port 9001] [-NoTunnel]
param(
    [int]$Port = 9001,
    [switch]$NoTunnel
)
$ErrorActionPreference = 'Stop'

& (Join-Path $PSScriptRoot 'stop.ps1') -Port $Port
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "Could not stop coBank on port $Port" }

Write-Host ''
& (Join-Path $PSScriptRoot 'start.ps1') -Port $Port -NoTunnel:$NoTunnel
