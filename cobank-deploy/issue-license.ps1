# VENDOR-ONLY: issue a node-locked license.key for one client machine.
#
# The client runs fingerprint.bat (in their bundle) and sends you the 64-character fingerprint.
# You run this with that value; it writes a signed license.key to hand back. They drop it next to
# cbsapi.exe and start - the app verifies it is signed by you AND locked to that machine.
#
#   .\issue-license.ps1 -ClientId ACME -Fingerprint e5519c87... -Expires 2027-12-31
#
# Requires: a JDK 21+ on PATH (your GraalVM is fine) and the vendor private key at
# .license-vendor\vendor-private.key. NEVER ship or commit that key.
param(
    [Parameter(Mandatory)][string]$ClientId,
    [Parameter(Mandatory)][string]$Fingerprint,
    [Parameter(Mandatory)][string]$Expires,          # YYYY-MM-DD
    [string]$Out = (Join-Path (Get-Location) 'license.key'),
    [string]$PrivateKey
)
$ErrorActionPreference = 'Stop'
if (-not $PrivateKey) { $PrivateKey = Join-Path $PSScriptRoot '.license-vendor\vendor-private.key' }

if ($Fingerprint -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Fingerprint must be 64 hex characters (what 'cbsapi.exe --print-fingerprint' prints). Got: '$Fingerprint'"
}
if ($Expires -notmatch '^\d{4}-\d{2}-\d{2}$') { throw "Expires must be YYYY-MM-DD. Got: '$Expires'" }
if (-not (Test-Path $PrivateKey)) {
    throw "Vendor private key not found at $PrivateKey. Generate the vendor key pair once with:`n  java license\com\eaglex\cbs\devops\IssueLicense.java keygen .license-vendor"
}

$java = Get-Command java -ErrorAction SilentlyContinue
if (-not $java) { throw 'No java on PATH. Use your GraalVM/JDK 21+ (e.g. set JAVA_HOME\bin on PATH).' }

$issuer = Join-Path $PSScriptRoot 'license\com\eaglex\cbs\devops\IssueLicense.java'
Write-Host "Issuing license: client '$ClientId', machine $Fingerprint, expires $Expires" -ForegroundColor Cyan
& $java.Source $issuer issue $PrivateKey $ClientId $Fingerprint $Expires $Out
if ($LASTEXITCODE -ne 0) { throw "IssueLicense failed (exit $LASTEXITCODE)" }

Write-Host ''
Write-Host "Wrote $Out" -ForegroundColor Green
Write-Host 'Hand this file to the client; they place it next to cbsapi.exe (same folder as start.bat).'
