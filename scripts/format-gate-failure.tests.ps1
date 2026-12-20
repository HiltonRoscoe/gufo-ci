#Requires -Version 7.0
# pwsh -NoProfile -File scripts/format-gate-failure.tests.ps1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'format-gate-failure.ps1')

function Assert-Contains {
    param([string] $Haystack, [string] $Needle, [string] $Label)
    if (-not $Haystack.Contains($Needle)) {
        throw "$Label : expected output to contain [$Needle]`n--- actual ---`n$Haystack"
    }
}

function Assert-NotContains {
    param([string] $Haystack, [string] $Needle, [string] $Label)
    if ($Haystack.Contains($Needle)) {
        throw "$Label : expected output NOT to contain [$Needle]`n--- actual ---`n$Haystack"
    }
}

# 1. Late Coverage & Reference failures after 45 passing CQs MUST be preserved (never cut off at line 40).
$cqLines = 1..45 | ForEach-Object { "  CQ[q$_]: PASS (expected=1, actual=1)" }
$longLog = @(
    '=== GATE RESULT: FAIL ==='
    '  OWL 2 DL Profile: PASS'
    '  HermiT: PASS (consistent=true, coherent=true)'
    '  SHACL (gUFO shapes): PASS (conforms)'
    '  gUFO use rules: FAIL (1 violations)'
    '  [powertype] https://hiltonroscoe.com/ns/gufo/xml11#ElementType is a powertype (gufo:Type) without rdfs:subClassOf gufo:Type (e.g. gufo:EndurantType)'
    '  --- Competency Questions ---'
) + $cqLines + @(
    '  Coverage: FAIL (1 missing: [2.11])'
    '  Reference procedure: FAIL (1 violations)'
    '  [edition] imports https://hiltonroscoe.com/ns/gufo/xml# but cited edition "4e" is not modeled edition "5e"'
    '  Remediation: triage with skills/ontology-inconsistency-triage/SKILL.md.'
    ' ==> expected: <true> but was: <false>'
)
$report1 = Format-GateFailureReport -LogText ($longLog -join "`n") -Dep 'gufo-harness' -CommitSha '1234567890abcdef' -WorkflowRunUrl 'https://example.test/run/1'
Assert-Contains $report1 '<!-- gufo-ci-gate-red -->' 'marker present'
Assert-Contains $report1 '`[edition]`, `[powertype]`' 'rule tags extracted and sorted'
Assert-Contains $report1 'gUFO use rules: FAIL (1 violations)' 'use rules failure kept'
Assert-Contains $report1 '[powertype]' 'powertype detail kept'
Assert-Contains $report1 'Coverage: FAIL (1 missing: [2.11])' 'late Coverage failure kept'
Assert-Contains $report1 'Reference procedure: FAIL (1 violations)' 'late Reference failure kept'
Assert-Contains $report1 '[edition] imports' 'late Reference detail kept'
Assert-NotContains $report1 'CQ[q1]: PASS' 'passing CQs compacted out'

# 2. Duplicate Surefire GATE RESULT blocks are deduplicated to one.
$dupLog = @"
org.opentest4j.AssertionFailedError:
=== GATE RESULT: FAIL ===
  HermiT: FAIL (consistent=false, coherent=false)
 ==> expected: <true> but was: <false>
[ERROR] Failures:
[ERROR]   FoundationalGateTest.spine:42 === GATE RESULT: FAIL ===
  HermiT: FAIL (consistent=false, coherent=false)
 ==> expected: <true> but was: <false>
"@
$report2 = Format-GateFailureReport -LogText $dupLog
$matches = [regex]::Matches($report2, '=== GATE RESULT: FAIL ===')
if ($matches.Count -ne 1) {
    throw "expected 1 deduplicated gate block, found $($matches.Count)"
}

# 3. Maven / setup / PDF-guard fallback when no GATE RESULT block appears.
$setupFailLog = @"
[INFO] Fetching upstream gufo-harness
::error::PDFs are committed; the iso policy forbids them:
[ERROR] Failed to fetch gufo-harness
[ERROR] To see the full stack trace of the errors, re-run Maven with the -e switch.
"@
$report3 = Format-GateFailureReport -LogText $setupFailLog
Assert-Contains $report3 '::error::PDFs are committed' 'CI error captured in fallback'
Assert-Contains $report3 '[ERROR] Failed to fetch gufo-harness' 'Maven error captured in fallback'
Assert-NotContains $report3 'To see the full stack trace' 'Maven boilerplate filtered'

Write-Host 'format-gate-failure tests passed.'
