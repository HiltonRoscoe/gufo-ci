#Requires -Version 7.0
<#
    Rewrite one pin in a ci/upstream.lock file.

    Usage:
      pwsh -NoProfile -File scripts/bump-lock.ps1 -LockPath ci/upstream.lock -Dependency gufo-harness -Ref <sha-or-tag>
#>
[CmdletBinding()]
param(
    [string] $LockPath = '',
    [string] $Dependency = '',
    [string] $Ref = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Update-UpstreamLockPin {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $Dep,

        [Parameter(Mandatory = $true)]
        [string] $NewRef
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Lock file not found: $Path"
    }
    $before = [System.IO.File]::ReadAllText($Path)
    $escaped = [regex]::Escape($Dep)
    $pattern = "(?m)^${escaped}=[^\r\n]*"
    if (-not [regex]::IsMatch($before, $pattern)) {
        throw "No pin for $Dep in $Path"
    }
    $after = [regex]::Replace($before, $pattern, "${Dep}=${NewRef}", 1)
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($Path, $after, $utf8)
    return ($after -cne $before)
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $LockPath -or -not $Dependency -or -not $Ref) {
        throw 'Usage: bump-lock.ps1 -LockPath <lockfile> -Dependency <dep> -Ref <sha-or-tag>'
    }
    $changed = Update-UpstreamLockPin -Path $LockPath -Dep $Dependency -NewRef $Ref
    if ($changed) {
        Write-Host "bumped $Dependency -> $Ref"
    } else {
        Write-Host "$Dependency already at $Ref"
    }
}
