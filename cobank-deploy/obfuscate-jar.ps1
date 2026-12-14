# Obfuscates a built coBank Spring Boot jar (cbsapi) with ProGuard and writes a new runnable jar.
#
# Only coBank's own code is processed: BOOT-INF\classes and the coBank module jars inside
# BOOT-INF\lib (common, settings, accounts, ...: any nested jar holding com/eaglex classes).
# Third-party libraries are left as they are and only used as ProGuard's library classpath.
# Rules: obfuscate\cobank.pro. The mapping file (needed to read obfuscated stack traces) is
# written next to the output jar as <name>.mapping.txt: keep it, never ship it.
#
# By default the seed snapshot (BOOT-INF\classes\db\snapshot\, a dump of a migrated client book)
# is removed from the jar so one client's data never ships to another; pass -KeepSnapshot to keep it.
#
# Needs a JDK 21+ (with jmods\) as JAVA_HOME or on PATH, and the coBankBackend checkout's Maven
# wrapper (to download ProGuard once into obfuscate\.proguard\).
#
# Usage:  .\obfuscate-jar.ps1 -InputJar <cbsapi.jar> -OutputJar <app.jar> [-BackendDir C:\vc\github\coBankBackend] [-KeepSnapshot]
param(
    [Parameter(Mandatory = $true)][string]$InputJar,
    [Parameter(Mandatory = $true)][string]$OutputJar,
    [string]$BackendDir = 'C:\vc\github\coBankBackend',
    [switch]$KeepSnapshot
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Invoke-Native([scriptblock]$Command) {
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $saved }
}

$inputJar = (Resolve-Path $InputJar).Path
$outputJar = [IO.Path]::GetFullPath($OutputJar)
$mapping = [IO.Path]::ChangeExtension($outputJar, '.mapping.txt')
New-Item -ItemType Directory -Force (Split-Path $outputJar) | Out-Null

# --- JDK (ProGuard needs the platform classes from jmods\ to check the code) ---
$jdk = $env:JAVA_HOME
if (-not $jdk -or -not (Test-Path (Join-Path $jdk 'jmods'))) {
    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if ($javaCmd) {
        $props = Invoke-Native { & $javaCmd.Source -XshowSettings:properties -version }
        $line = $props | Where-Object { $_ -match '^\s*java\.home\s*=' } | Select-Object -First 1
        if ($line) { $jdk = ($line -split '=', 2)[1].Trim() }
    }
}
if (-not $jdk -or -not (Test-Path (Join-Path $jdk 'jmods'))) {
    throw 'Need a JDK 21+ with a jmods folder: set JAVA_HOME to it (a JRE is not enough).'
}
$java = Join-Path $jdk 'bin\java.exe'
$jarTool = Join-Path $jdk 'bin\jar.exe'
Write-Host "[obfuscate] JDK: $jdk"

# --- ProGuard (downloaded once from Maven Central through the backend's Maven wrapper) ---
$proguardDir = Join-Path $PSScriptRoot 'obfuscate\.proguard'
if (-not (Get-ChildItem $proguardDir -Filter 'proguard-base-*.jar' -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path (Join-Path $BackendDir 'mvnw.cmd'))) {
        throw "coBankBackend not found at '$BackendDir' (its Maven wrapper fetches ProGuard). Pass -BackendDir."
    }
    Write-Host '[obfuscate] fetching ProGuard from Maven Central...'
    $pom = Join-Path $PSScriptRoot 'obfuscate\pom.xml'
    Push-Location $BackendDir
    try {
        Invoke-Native { & .\mvnw.cmd -B -q -ntp -f $pom dependency:copy-dependencies "-DoutputDirectory=$proguardDir" }
        if ($LASTEXITCODE -ne 0) { throw "Fetching ProGuard failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
}

# --- unpack the boot jar ---
$work = Join-Path ([IO.Path]::GetTempPath()) ("cobank-obf-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$boot = Join-Path $work 'boot'
$obf = Join-Path $work 'obf'
New-Item -ItemType Directory -Force $boot, $obf | Out-Null
try {
    Write-Host "[obfuscate] unpacking $inputJar"
    [IO.Compression.ZipFile]::ExtractToDirectory($inputJar, $boot)
    $classesDir = Join-Path $boot 'BOOT-INF\classes'
    $libDir = Join-Path $boot 'BOOT-INF\lib'
    if (-not (Test-Path $classesDir)) { throw "$inputJar is not a Spring Boot jar (no BOOT-INF\classes)" }

    if (-not $KeepSnapshot) {
        $snap = Join-Path $classesDir 'db\snapshot'
        if (Test-Path $snap) {
            Remove-Item $snap -Recurse -Force
            Write-Host '[obfuscate] removed the seed snapshot (db\snapshot) from the jar'
        }
    }

    # Split nested jars into coBank modules (obfuscated) and third-party libraries (left alone).
    $modules = @(); $libraries = @()
    foreach ($j in Get-ChildItem $libDir -Filter '*.jar') {
        $zip = [IO.Compression.ZipFile]::OpenRead($j.FullName)
        try { $ours = [bool]($zip.Entries | Where-Object { $_.FullName -like 'com/eaglex/*.class' } | Select-Object -First 1) }
        finally { $zip.Dispose() }
        if ($ours) { $modules += $j } else { $libraries += $j }
    }
    Write-Host ("[obfuscate] coBank code: BOOT-INF\classes + {0} module jar(s): {1}" -f $modules.Count, (($modules | ForEach-Object { $_.Name }) -join ', '))

    # --- ProGuard configuration ---
    $q = { param($p) '"' + $p + '"' }
    $cfg = New-Object System.Collections.Generic.List[string]
    $cfg.Add('-include ' + (& $q (Join-Path $PSScriptRoot 'obfuscate\cobank.pro')))
    $cfg.Add('-injars ' + (& $q $classesDir))
    $cfg.Add('-outjars ' + (& $q (Join-Path $obf 'classes')))
    foreach ($m in $modules) {
        $cfg.Add('-injars ' + (& $q $m.FullName) + '(!META-INF/versions/**)')
        $cfg.Add('-outjars ' + (& $q (Join-Path $obf $m.Name)))
    }
    foreach ($l in $libraries) { $cfg.Add('-libraryjars ' + (& $q $l.FullName) + '(!META-INF/versions/**,!module-info.class)') }
    foreach ($jm in Get-ChildItem (Join-Path $jdk 'jmods') -Filter '*.jmod') {
        $cfg.Add('-libraryjars ' + (& $q $jm.FullName) + '(!**.jar;!module-info.class)')
    }
    $cfg.Add('-printmapping ' + (& $q $mapping))
    $cfgFile = Join-Path $work 'proguard.pro'
    [IO.File]::WriteAllLines($cfgFile, $cfg)

    Write-Host '[obfuscate] running ProGuard...'
    $cp = (Join-Path $proguardDir '*')
    $out = Invoke-Native { & $java -cp $cp proguard.ProGuard "@$cfgFile" }
    $out | Where-Object { $_ -match 'Error|Exception|Warning: there were' } | ForEach-Object { Write-Host "  $_" }
    if ($LASTEXITCODE -ne 0) { $out | Select-Object -Last 40 | ForEach-Object { Write-Host $_ }; throw "ProGuard failed (exit $LASTEXITCODE)" }

    # --- put the obfuscated code back and rebuild the boot jar ---
    Remove-Item $classesDir -Recurse -Force
    Copy-Item (Join-Path $obf 'classes') $classesDir -Recurse
    foreach ($m in $modules) { Copy-Item (Join-Path $obf $m.Name) $m.FullName -Force }

    $manifest = Join-Path $work 'MANIFEST.MF'
    Move-Item (Join-Path $boot 'META-INF\MANIFEST.MF') $manifest
    if (Test-Path $outputJar) { Remove-Item $outputJar -Force }
    # Stored (uncompressed) entries: Spring Boot reads the nested jars in BOOT-INF\lib in place.
    Invoke-Native { & $jarTool cfm0 $outputJar $manifest -C $boot . } | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Rebuilding $outputJar failed (exit $LASTEXITCODE)" }

    $renamed = 0
    foreach ($l in [IO.File]::ReadLines($mapping)) {
        if ($l -notmatch '^\s+(.+) -> (\S+)$') { continue }
        $old = ($Matches[1] -replace '\(.*$', '').Trim().Split(' ')[-1]
        if ($old -ne $Matches[2]) { $renamed++ }
    }
    Write-Host ("[obfuscate] done: {0} ({1} MB), {2} members renamed" -f $outputJar, [math]::Round((Get-Item $outputJar).Length / 1MB), $renamed) -ForegroundColor Green
    Write-Host "[obfuscate] mapping (vendor only, never ship): $mapping"
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
