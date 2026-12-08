#Requires -Version 7.0
# pwsh -NoProfile -File scripts/document-path.tests.ps1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'document-path.ps1')
. (Join-Path $PSScriptRoot 'publish-documents.ps1')

function Assert-Equal {
    param($Actual, $Expected, [string] $Label)
    if ($Actual -cne $Expected) {
        throw "$Label : expected [$Expected] actual [$Actual]"
    }
}

function Assert-Null {
    param($Actual, [string] $Label)
    if ($null -ne $Actual) {
        throw "$Label : expected null actual [$Actual]"
    }
}

function Assert-Throws {
    param([scriptblock] $Body, [string] $Label)
    $threw = $false
    try { & $Body } catch { $threw = $true }
    if (-not $threw) { throw "$Label : expected a throw" }
}

Assert-Equal (Get-VersionDateFromRef 'v2026.12.05.2') '2026-12-05' 'calver ref'
Assert-Null (Get-VersionDateFromRef 'v0.1.0') 'bootstrap tag is not a version date'
Assert-Null (Get-VersionDateFromRef '424a418244af04f5bcc0f4f54560c5c493710d12') 'sha ref'
Assert-Throws { Get-VersionDateFromRef 'v2026.02.31.1' } 'impossible calver day'
Assert-Equal (Get-PinVersionDate -Ref 'v2026.12.05.1' -CommitterIso '2026-01-02T00:00:00Z') '2026-12-05' 'tag date wins'
Assert-Equal (Get-PinVersionDate -Ref '424a4182' -CommitterIso '2026-12-05T22:30:00-05:00') '2026-12-06' 'sha uses UTC committer date'

$markup = 'https://hiltonroscoe.com/ns/gufo/markup#'
Assert-Equal (Get-DocumentUrl $markup) 'https://hiltonroscoe.com/ns/gufo/markup' 'fragment stripped'
Assert-Equal (Get-VersionIri $markup '2026-12-05') 'https://hiltonroscoe.com/ns/gufo/markup/2026-12-05' 'version IRI'
$alignment = 'https://hiltonroscoe.com/ns/gufo/xproc#alignment'
Assert-Equal (Get-VersionIri $alignment '2026-12-08') 'https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/alignment' 'fragment version IRI'
Assert-Equal (Get-VersionIri 'https://hiltonroscoe.com/ns/gufo/xproc#' '2026-12-08') 'https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08' 'bare hash version IRI'
Assert-Equal (Get-PinnedImportUri $alignment '2026-12-08') 'https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/alignment' 'pinned fragment import'
Assert-Throws { Get-VersionIri 'https://hiltonroscoe.com/ns/gufo/xproc#a/b' '2026-12-08' } 'fragment slash'
Assert-Equal (Get-DocumentOwnerIri @($alignment, 'https://hiltonroscoe.com/ns/gufo/xproc#')) 'https://hiltonroscoe.com/ns/gufo/xproc#' 'bare hash owns the document'
Assert-Equal (Get-PinnedImportUri $markup '2026-12-05') 'https://hiltonroscoe.com/ns/gufo/markup/2026-12-05' 'pinned hilton import'
Assert-Equal (Get-PinnedImportUri 'http://purl.org/nemo/gufo#' '2026-12-05') 'http://purl.org/nemo/gufo#' 'pinned external import stays the IRI'
Assert-Null (Get-DocumentUrl 'https://hiltonroscoe.com.evil/ns/gufo/markup#') 'lookalike host'
Assert-Null (Get-DocumentUrl 'http://hiltonroscoe.com/ns/gufo/markup#') 'http is not the site'
Assert-Null (Get-DocumentUrl 'https://user:pw@hiltonroscoe.com/ns/gufo/markup#') 'userinfo'
Assert-Throws { Get-SiteRelativePath 'https://hiltonroscoe.com/ns/../../CNAME' } 'path traversal'
Assert-Equal (Get-SiteRelativePath 'https://hiltonroscoe.com/ns/gufo/markup') 'ns/gufo/markup' 'site path'

$html = New-OntologyIndexHtml `
    -CurrentRdfUrl 'https://hiltonroscoe.com/ns/gufo/markup.rdf' `
    -VersionIri 'https://hiltonroscoe.com/ns/gufo/markup/2026-12-05' `
    -VersionDate '2026-12-05' `
    -ReleaseUrl 'https://github.com/HiltonRoscoe/gufo-markup/releases/tag/v2026.12.05.1' `
    -Tag 'v2026.12.05.1'
if ($html -match 'owl:Class' -or $html -notmatch 'markup\.rdf' -or $html -notmatch 'releases/tag/v2026\.12\.05\.1' -or $html -notmatch '<title>markup</title>') {
    throw 'index.html is not the short link page'
}
$fragmentHtml = New-OntologyIndexHtml `
    -CurrentRdfUrl 'https://hiltonroscoe.com/ns/gufo/xproc.rdf' `
    -VersionIri 'https://hiltonroscoe.com/ns/gufo/xproc/2026-12-08/alignment' `
    -VersionDate '2026-12-08' `
    -ReleaseUrl 'https://github.com/HiltonRoscoe/gufo-xproc/releases/tag/v2026.12.08.1' `
    -Tag 'v2026.12.08.1'
if ($fragmentHtml -notmatch '<title>xproc</title>') {
    throw "fragment index title is not the document name: $fragmentHtml"
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Join-Path ([IO.Path]::GetTempPath()) ("document-path-test-" + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $root | Out-Null
try {
    $zipPath = Join-Path $root 'ontology.zip'
    $rdf = [Text.Encoding]::UTF8.GetBytes("<?xml version=`"1.0`"?>`n<rdf:RDF xmlns:rdf=`"http://www.w3.org/1999/02/22-rdf-syntax-ns#`"></rdf:RDF>`n")
    $imported = [Text.Encoding]::UTF8.GetBytes('<rdf:RDF>imported</rdf:RDF>')
    $catalog = @"
<?xml version="1.0" encoding="UTF-8"?>
<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">
  <uri name="https://hiltonroscoe.com/ns/gufo/example#" uri="rdfxml/example.rdf"/>
  <uri name="https://hiltonroscoe.com/ns/gufo/markup#" uri="https://hiltonroscoe.com/ns/gufo/markup/2026-11-01"/>
  <uri name="http://purl.org/nemo/gufo#" uri="http://purl.org/nemo/gufo#"/>
  <uri name="http://purl.org/co" uri="rdfxml/collections.rdf"/>
</catalog>
"@
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        function Add-ZipText {
            param($Archive, [string] $Name, [string] $Text)
            $entry = $Archive.CreateEntry($Name)
            $stream = $entry.Open()
            try {
                $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
                $stream.Write($bytes, 0, $bytes.Length)
            } finally { $stream.Dispose() }
        }
        function Add-ZipBytes {
            param($Archive, [string] $Name, [byte[]] $Bytes)
            $entry = $Archive.CreateEntry($Name)
            $stream = $entry.Open()
            try { $stream.Write($Bytes, 0, $Bytes.Length) } finally { $stream.Dispose() }
        }
        Add-ZipText $zip 'catalog.xml' $catalog
        Add-ZipBytes $zip 'rdfxml/example.rdf' $rdf
        Add-ZipBytes $zip 'rdfxml/collections.rdf' $imported
        Add-ZipBytes $zip 'turtle/example.ttl' ([Text.Encoding]::UTF8.GetBytes('@prefix owl: <http://www.w3.org/2002/07/owl#> .'))
    } finally { $zip.Dispose() }

    $dest = Join-Path $root 'site'
    Write-OntologyDocuments -ZipPath $zipPath -Tag 'v2026.12.05.1' -Repository 'HiltonRoscoe/gufo-example' -Destination $dest
    $versionFile = Join-Path $dest 'ns/gufo/example/2026-12-05'
    $versionRdf = Join-Path $dest 'ns/gufo/example/2026-12-05.rdf'
    $current = Join-Path $dest 'ns/gufo/example.rdf'
    $page = Join-Path $dest 'ns/gufo/example/index.html'
    foreach ($path in @($versionFile, $versionRdf, $current, $page)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "missing $path"
        }
    }
    $versionBytes = [IO.File]::ReadAllBytes($versionFile)
    $currentBytes = [IO.File]::ReadAllBytes($current)
    if ([Convert]::ToBase64String($versionBytes) -cne [Convert]::ToBase64String($rdf) -or
        [Convert]::ToBase64String($currentBytes) -cne [Convert]::ToBase64String($rdf)) {
        throw 'published bytes are not the zip RDF/XML'
    }
    $pageText = [IO.File]::ReadAllText($page)
    if ($pageText -notmatch 'ns/gufo/example\.rdf' -or $pageText -notmatch 'ns/gufo/example/2026-12-05' -or $pageText -notmatch 'releases/tag/v2026\.12\.05\.1') {
        throw "index.html links are wrong: $pageText"
    }
    if ($pageText -match 'owl:Class' -or $pageText -match 'imported') {
        throw 'index.html copied axioms or an import'
    }
    $extra = @(Get-ChildItem -LiteralPath $dest -Recurse -File | ForEach-Object { $_.FullName.Substring($dest.Length + 1) -replace '\\', '/' })
    $expected = @(
        'ns/gufo/example.rdf',
        'ns/gufo/example/2026-12-05',
        'ns/gufo/example/2026-12-05.rdf',
        'ns/gufo/example/index.html'
    )
    $left = @($extra | Sort-Object)
    $right = @($expected | Sort-Object)
    if (($left -join '|') -cne ($right -join '|')) {
        throw "site files [$($left -join ', ')]"
    }

    # A later release on another date keeps the earlier version file.
    Write-OntologyDocuments -ZipPath $zipPath -Tag 'v2026.12.06.1' -Repository 'HiltonRoscoe/gufo-example' -Destination $dest
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
        throw 'the earlier version file was removed'
    }
    $later = Join-Path $dest 'ns/gufo/example/2026-12-06'
    if (-not (Test-Path -LiteralPath $later -PathType Leaf)) {
        throw 'the later version file is missing'
    }

    # foundational.ttl (#) and alignment.ttl (#alignment) share a document
    # URL. The bare document file is foundational. Each version IRI is its
    # own file. The date path is a directory because alignment lives under it.
    $pairZip = Join-Path $root 'pair.zip'
    $foundational = [Text.Encoding]::UTF8.GetBytes('foundational-rdf')
    $aligned = [Text.Encoding]::UTF8.GetBytes('alignment-rdf')
    $pairCatalog = @"
<?xml version="1.0" encoding="UTF-8"?>
<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">
  <uri name="https://hiltonroscoe.com/ns/gufo/xproc#alignment" uri="rdfxml/alignment.rdf"/>
  <uri name="https://hiltonroscoe.com/ns/gufo/xproc#" uri="rdfxml/foundational.rdf"/>
</catalog>
"@
    $pair = [IO.Compression.ZipFile]::Open($pairZip, [IO.Compression.ZipArchiveMode]::Create)
    try {
        Add-ZipText $pair 'catalog.xml' $pairCatalog
        Add-ZipBytes $pair 'rdfxml/foundational.rdf' $foundational
        Add-ZipBytes $pair 'rdfxml/alignment.rdf' $aligned
    } finally { $pair.Dispose() }

    $pairDest = Join-Path $root 'pair-site'
    Write-OntologyDocuments -ZipPath $pairZip -Tag 'v2026.12.08.1' -Repository 'HiltonRoscoe/gufo-xproc' -Destination $pairDest
    $primary = Join-Path $pairDest 'ns/gufo/xproc.rdf'
    $primaryVersion = Join-Path $pairDest 'ns/gufo/xproc/2026-12-08.rdf'
    $datePath = Join-Path $pairDest 'ns/gufo/xproc/2026-12-08'
    $fragmentVersion = Join-Path $pairDest 'ns/gufo/xproc/2026-12-08/alignment'
    $fragmentRdf = Join-Path $pairDest 'ns/gufo/xproc/2026-12-08/alignment.rdf'
    foreach ($path in @($primary, $primaryVersion, $fragmentVersion, $fragmentRdf)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "missing $path"
        }
    }
    if (Test-Path -LiteralPath $datePath -PathType Leaf) {
        throw 'the primary version IRI path is a file and a directory'
    }
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($primary)) -cne [Convert]::ToBase64String($foundational) -or
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($primaryVersion)) -cne [Convert]::ToBase64String($foundational) -or
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($fragmentVersion)) -cne [Convert]::ToBase64String($aligned)) {
        throw 'fragment ontologies were copied onto the primary document'
    }
    $pairPage = [IO.File]::ReadAllText((Join-Path $pairDest 'ns/gufo/xproc/index.html'))
    if ($pairPage -notmatch 'ns/gufo/xproc\.rdf' -or $pairPage -notmatch 'ns/gufo/xproc/2026-12-08\.rdf' -or $pairPage -match 'alignment') {
        throw "primary index.html links are wrong: $pairPage"
    }
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}

Write-Output 'document-path tests passed'
