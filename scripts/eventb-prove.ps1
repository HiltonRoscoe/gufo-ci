#Requires -Version 7.0
<#
    Pack one Rodin zip per development under eventb/.

    Camille text is translated by the specification's CamilleToRodin.
    A committed Rodin save fails the run. Rodin discharges the proofs
    into each zip.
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

$javaRoot = Join-Path $root 'src/test/java'
if (-not (Test-Path -LiteralPath $javaRoot -PathType Container)) {
    throw 'CamilleToRodin.java is missing'
}
$translator = Get-ChildItem -LiteralPath $javaRoot -Recurse -Filter 'CamilleToRodin.java' |
    Select-Object -First 1
if (-not $translator) {
    throw 'CamilleToRodin.java is missing'
}
$packageLine = Select-String -LiteralPath $translator.FullName -Pattern '^package ([^;]+);' |
    Select-Object -First 1
if (-not $packageLine) {
    throw 'CamilleToRodin.java has no package'
}
$package = $packageLine.Matches[0].Groups[1].Value
$classes = Join-Path ([System.IO.Path]::GetTempPath()) ("camille-classes-" + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $classes | Out-Null
& javac -d $classes $translator.FullName
if ($LASTEXITCODE -ne 0) {
    throw 'javac failed'
}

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
    & java -cp $classes "$package.CamilleToRodin" $dir.FullName $work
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
