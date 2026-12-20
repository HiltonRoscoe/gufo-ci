#Requires -Version 7.0
# pwsh -NoProfile -File scripts/sync-skills.tests.ps1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'sync-skills.ps1')

function Assert-Equal {
    param($Actual, $Expected, [string] $Label)
    if ($Actual -cne $Expected) {
        throw "$Label : expected [$Expected] actual [$Actual]"
    }
}

$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ("sync-skills-test-" + [guid]::NewGuid().ToString('n'))
$target = Join-Path $tmpRoot 'skills'
try {
    # Target directory does not exist yet; Sync-SkillFiles must create it.
    if (Test-Path -LiteralPath $target) {
        throw 'target should not exist before test'
    }

    $entries = @(
        [pscustomobject]@{ RelativePath = 'ontologize-spec/SKILL.md'; Sha = 'sha-1' }
        [pscustomobject]@{ RelativePath = 'ontology-inconsistency-triage/SKILL.md'; Sha = 'sha-2' }
    )
    $blobs = @{
        'sha-1' = [System.Text.Encoding]::UTF8.GetBytes("# Ontologize`n")
        'sha-2' = [System.Text.Encoding]::UTF8.GetBytes("# Triage`n")
    }

    $written = @(Sync-SkillFiles -TargetRoot $target -Entries $entries -FetchBlobBytes {
            param([string] $sha)
            return $blobs[$sha]
        })

    Assert-Equal $written.Count 2 'two skill files written'
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $target 'ontologize-spec/SKILL.md'))) "# Ontologize`n" 'ontologize content'
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $target 'ontology-inconsistency-triage/SKILL.md'))) "# Triage`n" 'triage content'
} finally {
    if (Test-Path -LiteralPath $tmpRoot) {
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force
    }
}

Write-Host 'sync-skills tests passed.'
