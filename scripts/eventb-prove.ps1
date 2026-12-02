#Requires -Version 7.0
<#
    Pack one Rodin zip per development under eventb/.

    Camille text is translated by com.hiltonroscoe.gufo:gufo-harness-eventb
    at the gufo-harness pin in ci/upstream.lock. A committed Rodin save
    fails the run. Rodin discharges the proofs into each zip.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $OutputDirectory,

    [Parameter(Mandatory = $true)]
    [string] $RodinImage
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = (Get-Location).Path
$eventb = Join-Path $root 'eventb'
if (-not (Test-Path -LiteralPath $eventb -PathType Container)) {
    throw 'eventb/ is missing'
}

$saveExtensions = @('.buc', '.bum', '.bpr', '.bps', '.bpo', '.bcm', '.bcc')
$saves = @(Get-ChildItem -LiteralPath $eventb -Recurse -File |
    Where-Object { $saveExtensions -contains $_.Extension.ToLowerInvariant() })
if ($saves.Count -gt 0) {
    $listed = ($saves | ForEach-Object {
            $_.FullName.Substring($root.Length).TrimStart([char[]]@('\', '/'))
        }) -join ', '
    throw "committed Rodin save: $listed"
}

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem

$lock = Join-Path $root 'ci/upstream.lock'
if (-not (Test-Path -LiteralPath $lock -PathType Leaf)) {
    throw 'ci/upstream.lock is missing'
}
$pinLine = Select-String -LiteralPath $lock -Pattern '^gufo-harness=(.+)$' | Select-Object -First 1
if (-not $pinLine) {
    throw 'ci/upstream.lock has no gufo-harness pin'
}
$pin = $pinLine.Matches[0].Groups[1].Value.Trim()
if (-not $env:GUFO_TOKEN) {
    throw 'gufo-token is required to fetch gufo-harness'
}
$checkout = Join-Path ([System.IO.Path]::GetTempPath()) ("gufo-harness-" + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $checkout | Out-Null
$pair = "x-access-token:$($env:GUFO_TOKEN)"
$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($pair))
$header = "Authorization: Basic $basic"
& git -C $checkout -c "http.https://github.com/.extraheader=$header" init -q
if ($LASTEXITCODE -ne 0) { throw 'git init failed' }
& git -C $checkout -c "http.https://github.com/.extraheader=$header" fetch -q --depth 1 "https://github.com/HiltonRoscoe/gufo-harness.git" $pin
if ($LASTEXITCODE -ne 0) { throw "could not fetch gufo-harness $pin" }
& git -C $checkout checkout -q FETCH_HEAD
if ($LASTEXITCODE -ne 0) { throw 'could not check out gufo-harness' }
Push-Location $checkout
try {
    & sh ./mvnw -q -B -ntp -pl eventb -am -DskipTests package
    if ($LASTEXITCODE -ne 0) { throw 'gufo-harness-eventb build failed' }
} finally {
    Pop-Location
}
$jar = Join-Path $checkout 'eventb/target/gufo-harness-eventb-0.1.0-SNAPSHOT.jar'
if (-not (Test-Path -LiteralPath $jar -PathType Leaf)) {
    throw 'gufo-harness-eventb jar is missing'
}
$translator = 'com.hiltonroscoe.gufo.harness.eventb.CamilleToRodin'

$directories = @(Get-ChildItem -LiteralPath $eventb -Directory)
if ($directories.Count -eq 0) {
    throw 'no Event-B development under eventb/'
}

foreach ($dir in $directories) {
    $camille = @(Get-ChildItem -LiteralPath $dir.FullName -Filter '*.camille' -File)
    if ($camille.Count -eq 0) {
        throw "$($dir.Name) has no Camille files"
    }
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ("rodin-" + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Force -Path $work | Out-Null
    & java -cp $jar $translator $dir.FullName $work
    if ($LASTEXITCODE -ne 0) {
        throw "translation failed for $($dir.Name)"
    }

    $zip = Join-Path $OutputDirectory "$($dir.Name).zip"
    if (Test-Path -LiteralPath $zip) {
        Remove-Item -LiteralPath $zip
    }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)

    & docker run --rm -v "${OutputDirectory}:/models" $RodinImage autoprove --strict "$($dir.Name).zip"
    if ($LASTEXITCODE -ne 0) {
        throw "Rodin failed for $($dir.Name)"
    }
}
