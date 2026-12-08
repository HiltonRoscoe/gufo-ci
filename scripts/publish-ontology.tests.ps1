#Requires -Version 7.0
# pwsh -NoProfile -File scripts/publish-ontology.tests.ps1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'publish-ontology.ps1')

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

$alignmentIri = 'https://hiltonroscoe.com/ns/gufo/xproc#alignment'
$spineIri = 'https://hiltonroscoe.com/ns/gufo/xproc#'
$alignmentStamp = Get-ReleaseTurtle -OntologyIri $alignmentIri -VersionDate '2026-12-08' -PriorDate '2026-12-05'
if ($alignmentStamp -notmatch '<https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/alignment>' -or
    $alignmentStamp -notmatch '<https://hiltonroscoe.com/ns/gufo/xproc/2026-12-05/alignment>') {
    throw "alignment Turtle was not stamped with its version IRI: $alignmentStamp"
}
$spineStamp = Get-ReleaseTurtle -OntologyIri $spineIri -VersionDate '2026-12-08' -PriorDate '2026-12-05'
if ($spineStamp -notmatch '<https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08>' -or
    $spineStamp -match '/alignment') {
    throw "bare hash Turtle gained a fragment segment: $spineStamp"
}
Assert-Equal (Get-StampedVersionIri -OntologyIri 'http://purl.org/nemo/gufo#alignment' -Date '2026-12-08') 'http://purl.org/nemo/gufo/2026-12-08/alignment' 'external fragment version IRI'

$root = Join-Path ([IO.Path]::GetTempPath()) ("publish-ontology-test-" + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $root | Out-Null
try {
    $published = @(
        [pscustomobject]@{ Iri = $spineIri; Rdf = 'foundational.rdf' }
        [pscustomobject]@{ Iri = $alignmentIri; Rdf = 'alignment.rdf' }
        [pscustomobject]@{ Iri = 'https://hiltonroscoe.com/ns/gufo/xproc#pipeline'; Rdf = 'pipeline.rdf' }
        [pscustomobject]@{ Iri = 'https://hiltonroscoe.com/ns/gufo/xproc#pipeline-abox'; Rdf = 'pipeline-abox.rdf' }
    )
    Write-ProtegeCatalogs -RdfRoot $root -RdfRelativePaths @($published.Rdf) -Published $published -VersionDate '2026-12-08' -PriorDate '2026-12-05'
    $catalogPath = Join-Path $root 'catalog-v001.xml'
    $xml = [xml]([IO.File]::ReadAllText($catalogPath))
    $namespaces = [System.Xml.XmlNamespaceManager]::new($xml.NameTable)
    $namespaces.AddNamespace('c', 'urn:oasis:names:tc:entity:xmlns:xml:catalog')
    $rows = @(foreach ($node in $xml.SelectNodes('/c:catalog/c:rewriteURI', $namespaces)) {
            [pscustomobject]@{
                Start  = $node.GetAttribute('uriStartString')
                Prefix = $node.GetAttribute('rewritePrefix')
            }
        })
    $byStart = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    foreach ($row in $rows) {
        if ($byStart.ContainsKey($row.Start)) {
            throw "duplicate uriStartString $($row.Start)"
        }
        $byStart[$row.Start] = $row.Prefix
    }
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08'] 'foundational.rdf' 'bare version IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/alignment'] 'alignment.rdf' 'alignment version IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/pipeline'] 'pipeline.rdf' 'pipeline version IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/pipeline-abox'] 'pipeline-abox.rdf' 'pipeline-abox version IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc#'] 'foundational.rdf' 'bare ontology IRI'
    Assert-Equal $byStart[$alignmentIri] 'alignment.rdf' 'alignment ontology IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc#pipeline-abox'] 'pipeline-abox.rdf' 'longer ontology IRI'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc'] 'foundational.rdf' 'document URL'
    Assert-Equal $byStart['https://hiltonroscoe.com/ns/gufo/xproc/2026-12-05/alignment'] 'https://hiltonroscoe.com/ns/gufo/xproc/2026-12-05/alignment' 'prior alignment stays remote'
    $documentRewrites = @($rows | Where-Object { $_.Start -ceq 'https://hiltonroscoe.com/ns/gufo/xproc' })
    if ($documentRewrites.Count -ne 1 -or $documentRewrites[0].Prefix -cne 'foundational.rdf') {
        throw 'the bare document URL was rewritten to more than the primary file'
    }
    $previousLength = [int]::MaxValue
    foreach ($row in $rows) {
        if ($row.Start.Length -gt $previousLength) {
            throw "rewrite $($row.Start) is longer than the rewrite before it"
        }
        $previousLength = $row.Start.Length
    }
    $alignmentAt = [array]::IndexOf(@($rows.Start), $alignmentIri)
    $spineAt = [array]::IndexOf(@($rows.Start), $spineIri)
    if ($alignmentAt -lt 0 -or $spineAt -lt 0 -or $alignmentAt -ge $spineAt) {
        throw '#alignment is not before the bare # rewrite'
    }

    $conflict = Join-Path $root 'conflict'
    Assert-Throws {
        Write-ProtegeCatalogs -RdfRoot $conflict -RdfRelativePaths @('foundational.rdf', 'other.rdf') -Published @(
            [pscustomobject]@{ Iri = $spineIri; Rdf = 'foundational.rdf' }
            [pscustomobject]@{ Iri = 'https://hiltonroscoe.com/ns/gufo/xproc'; Rdf = 'other.rdf' }
        ) -VersionDate '2026-12-08' -PriorDate $null
    } 'catalog rewrite' 'shared version IRI still throws'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}

Write-Output 'publish-ontology tests passed'
