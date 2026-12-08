#Requires -Version 7.0
<#
    Stage the RDF/XML GitHub Pages will serve for one ontology release.

    Reads catalog.xml in ontology.zip. Each local rdfxml/ entry whose
    ontology IRI is on https://hiltonroscoe.com/ns/ is copied:

      <document>.rdf                   current RDF/XML of the primary ontology
      <document>/<YYYY-MM-DD>          primary version, at that version IRI
      <document>/<YYYY-MM-DD>.rdf      the same bytes, as application/rdf+xml
      <document>/<YYYY-MM-DD>/<fragment>  a fragment ontology's version IRI
      <document>/index.html            short links for the primary ontology

    The primary ontology owns the bare document URL. That is the bare #
    ontology, foundational.rdf when the fragment files are published
    beside it. A fragment version is one path segment under the date.
    When that segment needs the date path as a directory, the primary
    version bytes stay at <date>.rdf and the extensionless date path is
    the directory. Imported ontologies are catalog links, not rdfxml/
    entries, and are not written. Nothing in this script is added to
    the zip.
#>
[CmdletBinding()]
param(
    [string] $ZipPath,
    [string] $Tag,
    [string] $Repository,
    [string] $Destination
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'document-path.ps1')

function Test-GitHubRepository {
    param([string] $Name)

    $parts = @($Name -split '/')
    if ($parts.Count -ne 2 -or $parts[0] -notmatch '^[A-Za-z0-9_.-]+$' -or $parts[1] -notmatch '^[A-Za-z0-9_.-]+$') {
        throw "not a repository name: $Name"
    }
    if ($parts[0] -in '.', '..' -or $parts[1] -in '.', '..') {
        throw "not a repository name: $Name"
    }
}

function Read-ZipBytes {
    param(
        $Zip,
        [string] $EntryName
    )

    if ($EntryName -match '(^|/)\.\.(/|$)' -or $EntryName.StartsWith('/') -or $EntryName.Contains('\')) {
        throw "zip entry is not a catalog path: $EntryName"
    }
    $entry = $Zip.GetEntry($EntryName)
    if (-not $entry) {
        throw "catalog entry is missing from the zip: $EntryName"
    }
    $stream = $entry.Open()
    try {
        $memory = [System.IO.MemoryStream]::new()
        try {
            $stream.CopyTo($memory)
            return ,$memory.ToArray()
        } finally {
            $memory.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
}

function Write-SiteFile {
    param(
        [string] $Root,
        [string] $Relative,
        [byte[]] $Bytes,
        [System.Collections.Generic.HashSet[string]] $Written
    )

    if ($Relative -notmatch '^ns/.+' -or $Relative -match '(^|/)\.\.(/|$)') {
        throw "refusing to write outside ns/: $Relative"
    }
    if (-not $Written.Add($Relative)) {
        throw "two ontologies write $Relative"
    }
    $full = Join-Path $Root ($Relative -replace '/', [IO.Path]::DirectorySeparatorChar)
    $parent = Split-Path -Parent $full
    if ($parent) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    [System.IO.File]::WriteAllBytes($full, $Bytes)
}

function Write-OntologyDocuments {
    param(
        [string] $ZipPath,
        [string] $Tag,
        [string] $Repository,
        [string] $Destination
    )

    Test-GitHubRepository $Repository
    $versionDate = Get-VersionDateFromRef $Tag
    if (-not $versionDate) {
        throw "not a release tag: $Tag"
    }
    if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) {
        throw "ontology zip is missing: $ZipPath"
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $catalogEntry = $zip.GetEntry('catalog.xml')
        if (-not $catalogEntry) {
            throw 'ontology.zip has no catalog.xml'
        }
        $catalogStream = $catalogEntry.Open()
        try {
            $reader = [System.IO.StreamReader]::new($catalogStream, [System.Text.UTF8Encoding]::new($false), $true)
            try { $catalogText = $reader.ReadToEnd() } finally { $reader.Dispose() }
        } finally {
            $catalogStream.Dispose()
        }
        $catalog = [xml]$catalogText
        $namespaces = [System.Xml.XmlNamespaceManager]::new($catalog.NameTable)
        $namespaces.AddNamespace('c', 'urn:oasis:names:tc:entity:xmlns:xml:catalog')
        $nodes = @($catalog.SelectNodes('/c:catalog/c:uri', $namespaces) | Sort-Object { $_.GetAttribute('name') })
        $locals = [System.Collections.Generic.List[object]]::new()
        foreach ($node in $nodes) {
            $iri = $node.GetAttribute('name')
            $target = $node.GetAttribute('uri')
            # Imports are absolute URLs. They are not copied out of the zip
            # and they are not fetched.
            if ($target -notmatch '^rdfxml/[A-Za-z0-9_./-]+\.rdf$') {
                continue
            }
            $document = Get-DocumentUrl $iri
            if (-not $document) {
                continue
            }
            $versionIri = Get-VersionIri -OntologyIri $iri -VersionDate $versionDate
            $bytes = Read-ZipBytes -Zip $zip -EntryName $target
            $locals.Add([pscustomobject]@{
                    Iri             = $iri
                    Document        = $document
                    VersionIri      = $versionIri
                    Relative        = (Get-SiteRelativePath $document)
                    VersionRelative = (Get-SiteRelativePath $versionIri)
                    Bytes           = $bytes
                })
        }
        $byDocument = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        foreach ($local in $locals) {
            if (-not $byDocument.ContainsKey($local.Document)) {
                $byDocument[$local.Document] = [System.Collections.Generic.List[string]]::new()
            }
            $byDocument[$local.Document].Add($local.Iri)
        }
        $owners = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        foreach ($document in @($byDocument.Keys)) {
            $owners[$document] = Get-DocumentOwnerIri -OntologyIris @($byDocument[$document])
        }
        $versionPaths = @($locals | ForEach-Object { [string]$_.VersionRelative })
        $written = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $releaseUrl = "https://github.com/$Repository/releases/tag/$Tag"
        foreach ($local in $locals) {
            # A bare version IRI is a prefix of each fragment version IRI.
            # The date path has to be a directory, so the primary bytes
            # stay on the .rdf sibling.
            $holdsLonger = $false
            $nested = "$($local.VersionRelative)/"
            foreach ($other in $versionPaths) {
                if ($other.StartsWith($nested, [System.StringComparison]::Ordinal)) {
                    $holdsLonger = $true
                    break
                }
            }
            if (-not $holdsLonger) {
                Write-SiteFile -Root $Destination -Relative $local.VersionRelative -Bytes $local.Bytes -Written $written
            }
            Write-SiteFile -Root $Destination -Relative "$($local.VersionRelative).rdf" -Bytes $local.Bytes -Written $written
            $owner = $owners[$local.Document]
            if (-not ($owner -and ($owner -ceq $local.Iri))) {
                continue
            }
            Write-SiteFile -Root $Destination -Relative "$($local.Relative).rdf" -Bytes $local.Bytes -Written $written
            $versionLink = $local.VersionIri
            if ($holdsLonger) {
                $versionLink = "$($local.VersionIri).rdf"
            }
            $html = New-OntologyIndexHtml `
                -CurrentRdfUrl "$($local.Document).rdf" `
                -VersionIri $versionLink `
                -VersionDate $versionDate `
                -ReleaseUrl $releaseUrl `
                -Tag $Tag
            $htmlBytes = [System.Text.UTF8Encoding]::new($false).GetBytes($html.Replace("`r`n", "`n"))
            Write-SiteFile -Root $Destination -Relative "$($local.Relative)/index.html" -Bytes $htmlBytes -Written $written
        }
    } finally {
        $zip.Dispose()
    }
}

# Dot-sourcing defines the functions. -File runs the staging.
if ($MyInvocation.InvocationName -ne '.') {
    if ([string]::IsNullOrWhiteSpace($ZipPath) -or
        [string]::IsNullOrWhiteSpace($Tag) -or
        [string]::IsNullOrWhiteSpace($Repository) -or
        [string]::IsNullOrWhiteSpace($Destination)) {
        throw 'ZipPath, Tag, Repository, and Destination are required'
    }
    Write-OntologyDocuments -ZipPath $ZipPath -Tag $Tag -Repository $Repository -Destination $Destination
}
