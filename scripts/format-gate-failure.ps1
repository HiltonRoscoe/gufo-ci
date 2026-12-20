#Requires -Version 7.0
<#
    Extract a concise, agent-ready structured failure summary from a Maven gate log
    (or setup/PDF-guard/coverage failure log). Reads complete GATE RESULT blocks
    before compacting passing CQs so late Coverage/Reference failures are never dropped.

    Usage:
      pwsh -NoProfile -File scripts/format-gate-failure.ps1 -LogPath gate-output.log [-Dependency gufo-harness] [-Sha abcdef1234] [-RunUrl https://...] [-MaxLines 40]
#>
[CmdletBinding()]
param(
    [string] $LogPath = '',
    [string] $Dependency = '',
    [string] $Sha = '',
    [string] $RunUrl = '',
    [int] $MaxLines = 40
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Compact-GateFailureBlock {
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $BlockLines,

        [int] $Limit = 40
    )

    if ($BlockLines.Count -le $Limit) {
        return ($BlockLines -join "`n").Trim()
    }

    # Preserve header, every failing section (including its indented detail lines),
    # failing CQ lines, and the Remediation line; drop passing CQ/check lines first.
    $kept = [System.Collections.Generic.List[string]]::new()
    $omittedPassing = 0
    $inFailingSection = $false

    for ($i = 0; $i -lt $BlockLines.Count; $i++) {
        $line = $BlockLines[$i]
        $trimmed = $line.Trim()

        if ($i -eq 0 -or $trimmed.StartsWith('Remediation:')) {
            $inFailingSection = $false
            $kept.Add($line)
            continue
        }
        if ($trimmed -eq '--- Competency Questions ---') {
            $inFailingSection = $false
            continue
        }
        if ($trimmed -match '^CQ\[.+\]:\s*PASS\b') {
            $inFailingSection = $false
            $omittedPassing++
            continue
        }
        if ($trimmed -match '^CQ\[.+\]:\s*FAIL\b') {
            $inFailingSection = $false
            $kept.Add($line)
            continue
        }
        if ($trimmed -match '^(OWL 2 DL Profile|HermiT|SHACL \(gUFO shapes\)|gUFO use rules|Coverage|Reference procedure):\s*PASS\b') {
            $inFailingSection = $false
            $omittedPassing++
            continue
        }
        if ($trimmed -match '^(OWL 2 DL Profile|HermiT|SHACL \(gUFO shapes\)|gUFO use rules|Coverage|Reference procedure):\s*FAIL\b') {
            $inFailingSection = $true
            $kept.Add($line)
            continue
        }
        if ($inFailingSection) {
            $kept.Add($line)
        }
    }

    if ($omittedPassing -gt 0) {
        $kept.Insert(1, "  (... $omittedPassing passing checks/CQs omitted ...)")
    }

    if ($kept.Count -gt $Limit) {
        $head = @($kept | Select-Object -First ([Math]::Max(1, $Limit - 1)))
        $omitted = $kept.Count - $head.Count
        $head += "  (... $omitted additional failure lines truncated; see gate-failure-log artifact ...)"
        return ($head -join "`n").Trim()
    }

    return ($kept -join "`n").Trim()
}

function Format-GateFailureReport {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $LogText,

        [string] $Dep = '',
        [string] $CommitSha = '',
        [string] $WorkflowRunUrl = '',
        [int] $LineLimit = 40
    )

    $lines = @($LogText -split '\r?\n')

    # Read complete === GATE RESULT: FAIL === blocks (no premature line cap!)
    # and deduplicate identical blocks printed twice by Maven Surefire.
    $gateBlocks = [System.Collections.Generic.List[string]]::new()
    $seenBlocks = [System.Collections.Generic.HashSet[string]]::new()

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $idx = $lines[$i].IndexOf('=== GATE RESULT: FAIL ===')
        if ($idx -ge 0) {
            $block = [System.Collections.Generic.List[string]]::new()
            $block.Add($lines[$i].Substring($idx).Trim())
            for ($j = $i + 1; $j -lt $lines.Count; $j++) {
                $l = $lines[$j]
                if ($l -match '^\s*==>\s*expected:' -or
                    $l -match '^\s*at\s+' -or
                    $l.StartsWith('[INFO] Running ') -or
                    $l.StartsWith('[INFO] Results:') -or
                    $l.StartsWith('[INFO] -------------------------------------------------------')) {
                    break
                }
                $block.Add($l)
                $i = $j
            }
            $compacted = Compact-GateFailureBlock -BlockLines @($block) -Limit $LineLimit
            if ($seenBlocks.Add($compacted)) {
                $gateBlocks.Add($compacted)
            }
        }
    }

    $errorLines = @($lines | Where-Object {
            ($_.StartsWith('[ERROR]') -or $_.StartsWith('::error::')) -and
            $_ -notmatch 'To see the full stack trace|Re-run Maven|For more information|\[Help 1\]'
        } | Select-Object -First $LineLimit)

    $ruleTags = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($m in [regex]::Matches($LogText, '\[(particular|stereotype|quality|process|object-kind|powertype|owner|alignsWith|edition)\]')) {
        [void] $ruleTags.Add($m.Groups[1].Value)
    }

    $out = [System.Collections.Generic.List[string]]::new()
    $out.Add('<!-- gufo-ci-gate-red -->')
    $out.Add('## Gate Remediation Required')
    $out.Add('')
    if ($Dep -and $CommitSha) {
        $short = if ($CommitSha.Length -ge 10) { $CommitSha.Substring(0, 10) } else { $CommitSha }
        $out.Add("- **Trigger:** ``${Dep}@${short}``")
    }
    if ($WorkflowRunUrl) {
        $out.Add("- **Workflow run:** $WorkflowRunUrl")
    }
    if ($ruleTags.Count -gt 0) {
        $tagList = (@($ruleTags | Sort-Object) | ForEach-Object { "``[$_]``" }) -join ', '
        $out.Add("- **Violated rule tags:** $tagList")
    }
    $out.Add('- **Canonical skills synced:** `skills/ontology-inconsistency-triage/SKILL.md`, `skills/ontologize-spec/SKILL.md`, `skills/eventb-spec-reading/SKILL.md`')
    $out.Add('')
    $out.Add('### Failure Report')
    $out.Add('')
    $out.Add('```text')
    if ($gateBlocks.Count -gt 0) {
        $out.Add(($gateBlocks -join "`n`n"))
    } elseif ($errorLines.Count -gt 0) {
        $out.Add(($errorLines -join "`n"))
    } else {
        $tail = @($lines | Select-Object -Last $LineLimit)
        $out.Add(($tail -join "`n"))
    }
    $out.Add('```')
    $out.Add('')
    $out.Add('### Agent Instructions')
    $out.Add('')
    $out.Add('1. Read `skills/ontology-inconsistency-triage/SKILL.md` and classify each failure (Class 1 mechanical fix vs. Class 2 spec ambiguity vs. Class 3 expressivity/policy decision).')
    $out.Add('2. Apply fixes strictly conforming to `skills/ontologize-spec/SKILL.md` and `gufo-harness/docs/gufo-use-rules.md`. Stop and report if any failure is Class 2 or Class 3.')
    $out.Add('3. Verify locally with `sh ./mvnw -B -ntp test` and push to this branch.')
    $out.Add('')

    return ($out -join "`n")
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $LogPath) {
        throw 'Usage: format-gate-failure.ps1 -LogPath <gate-output.log> [-Dependency <name>] [-Sha <sha>] [-RunUrl <url>]'
    }
    if (-not (Test-Path -LiteralPath $LogPath -PathType Leaf)) {
        throw "Log file not found: $LogPath"
    }
    $raw = [System.IO.File]::ReadAllText($LogPath)
    $report = Format-GateFailureReport -LogText $raw -Dep $Dependency -CommitSha $Sha -WorkflowRunUrl $RunUrl -LineLimit $MaxLines
    [Console]::Out.Write($report)
}
