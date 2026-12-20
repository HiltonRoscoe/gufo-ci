#Requires -Version 7.0
# pwsh -NoProfile -File scripts/sync-deps.tests.ps1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'sync-deps.ps1')
. (Join-Path $PSScriptRoot 'bump-lock.ps1')

function Assert-Equal {
    param($Actual, $Expected, [string] $Label)
    if ($Actual -cne $Expected) {
        throw "$Label : expected [$Expected] actual [$Actual]"
    }
}

function Assert-Throws {
    param([scriptblock] $Body, [string] $Pattern, [string] $Label)
    $message = ''
    try { & $Body } catch { $message = "$_" }
    if ($message -eq '' -or ($Pattern -and $message -notmatch $Pattern)) {
        throw "$Label : expected a throw matching [$Pattern] actual [$message]"
    }
}

# 1. Lock parsing ignores comments, blank lines, and trims CRLF.
$lockText = "# comment`r`n`r`ngufo-coverage=main`r`ngufo-harness=62538d9d`r`ngufo-markup=main`r`n"
$pins = @(Parse-UpstreamLockPins -Content $lockText)
Assert-Equal ($pins -join ',') 'gufo-coverage,gufo-harness,gufo-markup' 'Parse-UpstreamLockPins'

# 2. Cycle detection catches cycles and accepts DAGs.
$dag = @{ 'a' = @('b', 'c'); 'b' = @('d'); 'c' = @('d') }
Assert-Equal (Find-DependencyCycle -Graph $dag) $null 'acyclic graph returns null'

$cyclic = @{ 'a' = @('b'); 'b' = @('c'); 'c' = @('a') }
$cycle = Find-DependencyCycle -Graph $cyclic
if (-not $cycle -or ($cycle -join ' -> ') -ne 'a -> b -> c -> a') {
    throw "expected cycle a -> b -> c -> a, got [$($cycle -join ' -> ')]"
}

# 3. Format-DepsYaml puts core infra first and sorts dependents.
$depMap = @{
    'gufo-xml11'    = @('gufo-xmlns11')
    'gufo-harness'  = @('gufo-xml11', 'gufo-ascii')
    'gufo-coverage' = @('gufo-harness')
}
$yaml = Format-DepsYaml -DepMap $depMap
if ($yaml -notmatch '(?m)^gufo-coverage: \[gufo-harness\]$') {
    throw "missing gufo-coverage line: $yaml"
}
if ($yaml -notmatch '(?m)^gufo-harness: \[gufo-ascii, gufo-xml11\]$') {
    throw "dependents not sorted: $yaml"
}
if ($yaml.IndexOf('gufo-harness:') -gt $yaml.IndexOf('gufo-xml11:')) {
    throw "core infra keys should precede spec keys"
}

# 4. Update-UpstreamLockPin updates only the target pin and fails on missing dep.
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("bump-lock-test-" + [guid]::NewGuid().ToString('n') + '.lock')
try {
    [System.IO.File]::WriteAllText($tmp, "gufo-coverage=1111`ngufo-harness=2222`n")
    $changed = Update-UpstreamLockPin -Path $tmp -Dep 'gufo-harness' -NewRef '3333'
    Assert-Equal $changed $true 'Update-UpstreamLockPin reports change'
    $updated = [System.IO.File]::ReadAllText($tmp)
    Assert-Equal $updated "gufo-coverage=1111`ngufo-harness=3333`n" 'Update-UpstreamLockPin content'

    $changedAgain = Update-UpstreamLockPin -Path $tmp -Dep 'gufo-harness' -NewRef '3333'
    Assert-Equal $changedAgain $false 'Update-UpstreamLockPin idempotent'

    Assert-Throws { Update-UpstreamLockPin -Path $tmp -Dep 'gufo-missing' -NewRef '9999' } 'No pin for gufo-missing' 'missing dep throws'
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
}

Write-Host 'sync-deps & bump-lock tests passed.'
