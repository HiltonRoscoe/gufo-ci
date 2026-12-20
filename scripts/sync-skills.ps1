#Requires -Version 7.0
<#
    Sync canonical agent skills from HiltonRoscoe/gufo-spec-archetype into a
    downstream repository's skills/ directory (creating it if absent).

    Usage:
      pwsh -NoProfile -File scripts/sync-skills.ps1 [-Target skills] [-Ref main] [-Repository HiltonRoscoe/gufo-spec-archetype]
#>
[CmdletBinding()]
param(
    [string] $Repository = 'HiltonRoscoe/gufo-spec-archetype',
    [string] $Ref = 'main',
    [string] $Target = 'skills'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SourcePrefix = 'src/main/resources/archetype-resources/skills/'

function Get-OptionalGitHubToken {
    foreach ($name in @('GUFO_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN')) {
        $val = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            return $val.Trim()
        }
    }
    $token = (& gh auth token 2>$null)
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($token)) {
        return "$token".Trim()
    }
    return ''
}

function Sync-SkillFiles {
    param(
        [Parameter(Mandatory = $true)]
        [string] $TargetRoot,

        [Parameter(Mandatory = $true)]
        [array] $Entries,

        [Parameter(Mandatory = $true)]
        [scriptblock] $FetchBlobBytes
    )

    if ($Entries.Count -eq 0) {
        throw 'No skill files found to sync.'
    }

    New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null
    $written = [System.Collections.Generic.List[string]]::new()
    foreach ($entry in $Entries) {
        $relPath = $entry.RelativePath
        $destPath = Join-Path $TargetRoot $relPath
        $parent = Split-Path -Parent $destPath
        if ($parent) {
            New-Item -ItemType Directory -Force -Path $parent | Out-Null
        }
        [byte[]] $bytes = & $FetchBlobBytes $entry.Sha
        [System.IO.File]::WriteAllBytes($destPath, $bytes)
        $written.Add($destPath)
    }
    return @($written)
}

if ($MyInvocation.InvocationName -ne '.') {
    $token = Get-OptionalGitHubToken
    $headers = @{
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
        'User-Agent'           = 'gufo-ci-sync-skills'
    }
    if ($token) {
        $headers['Authorization'] = "Bearer $token"
    }

    $encodedRef = [Uri]::EscapeDataString($Ref)
    $treeUri = "https://api.github.com/repos/${Repository}/git/trees/${encodedRef}?recursive=1"
    $treeData = Invoke-RestMethod -Uri $treeUri -Headers $headers -Method Get
    $entries = @($treeData.tree | Where-Object {
            $_.type -eq 'blob' -and $_.path.StartsWith($script:SourcePrefix)
        } | ForEach-Object {
            [pscustomobject]@{
                RelativePath = $_.path.Substring($script:SourcePrefix.Length)
                Sha          = $_.sha
            }
        })

    if ($entries.Count -eq 0) {
        throw "No skill files found under $($script:SourcePrefix) at ${Repository}@${Ref}"
    }

    $synced = Sync-SkillFiles -TargetRoot $Target -Entries $entries -FetchBlobBytes {
        param([string] $sha)
        $blobUri = "https://api.github.com/repos/${Repository}/git/blobs/${sha}"
        $blob = Invoke-RestMethod -Uri $blobUri -Headers $headers -Method Get
        $b64 = ($blob.content -replace '\s+', '')
        return [Convert]::FromBase64String($b64)
    }
    foreach ($path in $synced) {
        Write-Host "Synced $path from ${Repository}@${Ref}"
    }
}
