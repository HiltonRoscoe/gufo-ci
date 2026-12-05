#Requires -Version 7.0
<#
    Build ontology.zip from ontology/**/*.ttl.

    Turtle sources are copied under turtle/ with paths under ontology/
    preserved. RDF/XML is written under rdfxml/ by Apache Jena riot 4.10.0.
    catalog.xml is an OASIS XML catalog of uri entries. An ontology IRI
    names the RDF/XML file in the zip. When that IRI is shared only by
    smoke-test.ttl and one other file, the name points at the other file.
    Any other duplicate ontology IRI fails. An owl:imports IRI that this
    zip does not declare stays a link. A pin of a hiltonroscoe.com
    ontology uses that pin's version IRI. Any other import keeps the
    import IRI. The zip does not copy imported ontologies, and it does
    not point at raw.githubusercontent.com. No POM dependency is added.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

. (Join-Path $PSScriptRoot 'document-path.ps1')

$JenaVersion = '4.10.0'
$JenaSha512 = 'c1097988fda802d157d031ba79007fd949a8ca2556bb383134021f48b44ade511ba6e2690ac4b1548c57df0476267f18ffce94101a87e094c0a161a78766d341'
$RdfType = 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type'
$OwlOntology = 'http://www.w3.org/2002/07/owl#Ontology'
$OwlImports = 'http://www.w3.org/2002/07/owl#imports'
$TriplePattern = '^<((?:[^>\\]|\\.)*)>\s+<((?:[^>\\]|\\.)*)>\s+<((?:[^>\\]|\\.)*)>\s+\.\s*$'

function ConvertFrom-NTriplesIri {
    param([string] $Text)

    $builder = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Text.Length; ) {
        if ($Text[$i] -ne '\') {
            [void]$builder.Append($Text[$i])
            $i++
            continue
        }
        if ($i + 1 -ge $Text.Length) {
            throw 'truncated IRI escape'
        }
        $escape = $Text[$i + 1]
        # -ceq: -eq is case-insensitive, so \U was decoded as a four-digit \u.
        if ($escape -ceq 'u') {
            if ($i + 6 -gt $Text.Length) { throw 'truncated IRI escape' }
            $hex = $Text.Substring($i + 2, 4)
            [void]$builder.Append([char][Convert]::ToInt32($hex, 16))
            $i += 6
        } elseif ($escape -ceq 'U') {
            if ($i + 10 -gt $Text.Length) { throw 'truncated IRI escape' }
            $hex = $Text.Substring($i + 2, 8)
            [void]$builder.Append([char]::ConvertFromUtf32([Convert]::ToInt32($hex, 16)))
            $i += 10
        } elseif ($escape -ceq '\') {
            [void]$builder.Append('\')
            $i += 2
        } else {
            [void]$builder.Append($escape)
            $i += 2
        }
    }
    return $builder.ToString()
}

function ConvertTo-XmlAttribute {
    param([string] $Value)
    return ($Value -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;' -replace '"', '&quot;')
}

function New-IriMap {
    # RDF IRIs are case-sensitive. PowerShell's @{} is not.
    # The comma keeps the hashtable from streaming its entries.
    return ,[System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
}

function Get-OntologyRelative {
    param(
        [string] $Root,
        [string] $FullName
    )

    $rootPath = [System.IO.Path]::GetFullPath($Root).TrimEnd([char[]]@('\', '/'))
    $full = [System.IO.Path]::GetFullPath($FullName)
    $prefix = $rootPath + [System.IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
        throw "path is outside ${Root}: $FullName"
    }
    return ($full.Substring($prefix.Length) -replace '\\', '/')
}

function Join-PosixPath {
    param(
        [string] $Root,
        [string] $RelativePosix
    )

    $parts = @($Root) + @($RelativePosix -split '/')
    return [System.IO.Path]::Combine([string[]]$parts)
}

function Get-RdfRelative {
    param([string] $TurtleRelative)
    if (-not $TurtleRelative.EndsWith('.ttl', [System.StringComparison]::Ordinal)) {
        throw "not a Turtle path: $TurtleRelative"
    }
    return $TurtleRelative.Substring(0, $TurtleRelative.Length - 4) + '.rdf'
}

function Get-Riot {
    if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
        throw 'java is required to run Apache Jena riot'
    }
    if (-not (Get-Command bash -ErrorAction SilentlyContinue)) {
        throw 'bash is required to run Apache Jena riot'
    }

    $cache = Join-Path ([System.IO.Path]::GetTempPath()) "apache-jena-$JenaVersion"
    $riot = Join-Path $cache "apache-jena-$JenaVersion/bin/riot"
    if (Test-Path -LiteralPath $riot -PathType Leaf) {
        return $riot
    }

    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    $archive = Join-Path $cache "apache-jena-$JenaVersion.tar.gz"
    $url = "https://archive.apache.org/dist/jena/binaries/apache-jena-$JenaVersion.tar.gz"
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $url -OutFile $archive
    $hash = (Get-FileHash -Algorithm SHA512 -LiteralPath $archive).Hash.ToLowerInvariant()
    if ($hash -ne $JenaSha512) {
        Remove-Item -LiteralPath $archive -Force
        throw 'Apache Jena 4.10.0 download checksum did not match'
    }
    & tar -xzf $archive -C $cache
    if ($LASTEXITCODE -ne 0) { throw 'could not extract Apache Jena 4.10.0' }
    if (-not (Test-Path -LiteralPath $riot -PathType Leaf)) {
        throw 'Apache Jena riot is missing from the 4.10.0 distribution'
    }
    return $riot
}

function Invoke-Riot {
    param(
        [string] $Riot,
        [string] $Format,
        [string] $InputPath
    )

    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = 'bash'
    [void]$start.ArgumentList.Add($Riot)
    # Relative IRIs stay as written. Without this, riot resolves them
    # against the source file's file: URI and that path enters the zip.
    [void]$start.ArgumentList.Add('--nobase')
    [void]$start.ArgumentList.Add("--output=$Format")
    [void]$start.ArgumentList.Add($InputPath)
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.UseShellExecute = $false
    $start.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $start.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    [void]$process.WaitForExit()
    [void]$stdoutTask.Wait()
    [void]$stderrTask.Wait()
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    if ($process.ExitCode -ne 0) {
        $detail = ($stderr -replace '\s+', ' ').Trim()
        if ($detail.Length -gt 500) { $detail = $detail.Substring(0, 500) }
        # --nobase prints relative IRIs and exits 1 with empty stderr.
        # A parse error or warning writes stderr, and that still fails.
        if ($detail -ne '' -or [string]::IsNullOrEmpty($stdout)) {
            if ($detail -eq '') { $detail = "exit $($process.ExitCode)" }
            throw "riot failed for ${InputPath}: $detail"
        }
    }
    return $stdout
}

function Assert-AbsoluteIri {
    param(
        [string] $Iri,
        [string] $Label
    )

    if ($Iri -cmatch '^[A-Za-z][A-Za-z0-9+.-]*:') { return }
    throw "${Label} uses a relative IRI <$Iri>; use an absolute IRI or @base"
}

function Read-TurtleFacts {
    param(
        [string] $Riot,
        [string] $InputPath,
        [string] $Label
    )

    $triples = Invoke-Riot -Riot $Riot -Format 'N-Triples' -InputPath $InputPath
    $ontologies = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $imports = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($rawLine in ($triples -split "`n")) {
        $line = $rawLine.TrimEnd("`r").Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        if ($line -cmatch $TriplePattern) {
            $subject = ConvertFrom-NTriplesIri $Matches[1]
            $predicate = ConvertFrom-NTriplesIri $Matches[2]
            $object = ConvertFrom-NTriplesIri $Matches[3]
            if ($predicate -eq $RdfType -and $object -eq $OwlOntology) {
                Assert-AbsoluteIri -Iri $subject -Label $Label
                [void]$ontologies.Add($subject)
            } elseif ($predicate -eq $OwlImports) {
                Assert-AbsoluteIri -Iri $object -Label $Label
                [void]$imports.Add($object)
            }
            continue
        }
        $importToken = "<$OwlImports>"
        $typeToken = "<$RdfType>"
        $ontologyToken = "<$OwlOntology>"
        if ($line.Contains($importToken) -or ($line.Contains($typeToken) -and $line.Contains($ontologyToken))) {
            throw "could not read an ontology or import triple in ${Label}: $line"
        }
    }
    return [pscustomobject]@{
        Ontologies = @($ontologies)
        Imports = @($imports)
    }
}

function Resolve-OntologySource {
    param(
        [string] $Iri,
        [string[]] $RelativePaths,
        [string] $Where
    )

    $paths = @($RelativePaths | Select-Object -Unique)
    if ($paths.Count -eq 1) {
        return $paths[0]
    }
    $smoke = @($paths | Where-Object { [System.IO.Path]::GetFileName($_) -ceq 'smoke-test.ttl' })
    $other = @($paths | Where-Object { [System.IO.Path]::GetFileName($_) -cne 'smoke-test.ttl' })
    if ($smoke.Count -eq 1 -and $other.Count -eq 1) {
        return $other[0]
    }
    $listed = ($paths | Sort-Object) -join ', '
    throw "duplicate ontology IRI ${Iri} in ${Where}: $listed"
}

function Read-UpstreamLock {
    param([string] $Path)

    $pins = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Output -NoEnumerate @()
        return
    }
    foreach ($raw in [System.IO.File]::ReadAllLines($Path)) {
        $line = $raw.Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $equals = $line.IndexOf('=')
        if ($equals -lt 1) {
            throw "ci/upstream.lock has an unreadable pin: $line"
        }
        $name = $line.Substring(0, $equals).Trim()
        $ref = $line.Substring($equals + 1).Trim()
        if ($name -eq '' -or $name.StartsWith('#')) { continue }
        if ($ref -eq '') {
            throw "empty pin for $name"
        }
        $pins.Add([pscustomobject]@{ Name = $name; Ref = $ref })
    }
    Write-Output -NoEnumerate $pins.ToArray()
}

function Get-GitHubHeader {
    if (-not $env:GUFO_TOKEN) {
        throw 'gufo-token is required to fetch pins'
    }
    $pair = "x-access-token:$($env:GUFO_TOKEN)"
    $basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($pair))
    return "Authorization: Basic $basic"
}

function Import-Pin {
    param(
        [string] $Name,
        [string] $Ref,
        [string] $Destination
    )

    $header = Get-GitHubHeader
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    & git -C $Destination -c "http.https://github.com/.extraheader=$header" init -q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'git init failed' }
    & git -C $Destination -c "http.https://github.com/.extraheader=$header" fetch -q --depth 1 "https://github.com/HiltonRoscoe/$Name.git" $Ref | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "could not fetch $Name $Ref" }
    & git -C $Destination checkout -q FETCH_HEAD | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "could not check out $Name" }
    $sha = "$((& git -C $Destination rev-parse HEAD))".Trim()
    if ($LASTEXITCODE -ne 0 -or $sha -eq '') {
        throw "could not read the commit for $Name"
    }
    return $sha
}

function Get-PinIndex {
    param(
        $Pins,
        [string] $Riot,
        [string] $Work
    )

    $index = New-IriMap
    foreach ($pin in $Pins) {
        $checkout = Join-Path $Work $pin.Name
        $sha = Import-Pin -Name $pin.Name -Ref $pin.Ref -Destination $checkout
        $ontology = Join-Path $checkout 'ontology'
        if (-not (Test-Path -LiteralPath $ontology -PathType Container)) {
            continue
        }
        $committed = "$((& git -C $checkout log -1 --format=%cI))".Trim()
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($committed)) {
            throw "could not read the committer date for $($pin.Name)"
        }
        # A CalVer pin is that release's version date. A SHA pin uses the
        # commit's UTC committer date, which is the date a release of that
        # commit would publish.
        $versionDate = Get-PinVersionDate -Ref $pin.Ref -CommitterIso $committed
        $declared = New-IriMap
        $files = @(Get-ChildItem -LiteralPath $ontology -Recurse -File -Filter '*.ttl')
        foreach ($file in $files) {
            $relative = Get-OntologyRelative -Root $ontology -FullName $file.FullName
            $facts = Read-TurtleFacts -Riot $Riot -InputPath $file.FullName -Label "$($pin.Name)/ontology/$relative"
            foreach ($iri in $facts.Ontologies) {
                if (-not $declared.ContainsKey($iri)) {
                    $declared[$iri] = [System.Collections.Generic.List[string]]::new()
                }
                if (-not $declared[$iri].Contains($relative)) {
                    $declared[$iri].Add($relative)
                }
            }
        }
        foreach ($iri in @($declared.Keys)) {
            $winner = Resolve-OntologySource -Iri $iri -RelativePaths @($declared[$iri]) -Where $pin.Name
            if ($index.ContainsKey($iri)) {
                $previous = $index[$iri].Repo
                throw "import IRI $iri is declared by $previous and $($pin.Name)"
            }
            $index[$iri] = [pscustomobject]@{
                Repo        = $pin.Name
                Sha         = $sha
                Path        = "ontology/$winner"
                VersionDate = $versionDate
            }
        }
    }
    return ,$index
}

function Write-Catalog {
    param(
        [string] $Path,
        $Entries
    )

    $builder = [System.Text.StringBuilder]::new()
    [void]$builder.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$builder.AppendLine('<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">')
    foreach ($entry in $Entries) {
        $name = ConvertTo-XmlAttribute $entry.Name
        $uri = ConvertTo-XmlAttribute $entry.Uri
        [void]$builder.AppendLine("  <uri name=`"$name`" uri=`"$uri`"/>")
    }
    [void]$builder.AppendLine('</catalog>')
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($Path, $builder.ToString(), $utf8)
}

function Write-OntologyZip {
    param(
        [string] $ZipPath,
        [string] $Stage
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force
    }
    $zip = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $files = @(Get-ChildItem -LiteralPath $Stage -Recurse -File | Sort-Object FullName)
        foreach ($file in $files) {
            $relative = Get-OntologyRelative -Root $Stage -FullName $file.FullName
            $entry = $zip.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
            $source = [System.IO.File]::OpenRead($file.FullName)
            try {
                $target = $entry.Open()
                try { $source.CopyTo($target) } finally { $target.Dispose() }
            } finally { $source.Dispose() }
        }
    } finally {
        $zip.Dispose()
    }
}

$root = (Get-Location).Path
$ontologyRoot = Join-Path $root 'ontology'
if (-not (Test-Path -LiteralPath $ontologyRoot -PathType Container)) {
    throw 'ontology/ is missing'
}
$turtleFiles = @(Get-ChildItem -LiteralPath $ontologyRoot -Recurse -File -Filter '*.ttl')
if ($turtleFiles.Count -eq 0) {
    throw 'no ontology/**/*.ttl'
}

$riot = Get-Riot
$sources = @(foreach ($file in $turtleFiles) {
        $relative = Get-OntologyRelative -Root $ontologyRoot -FullName $file.FullName
        [pscustomobject]@{ FullName = $file.FullName; Relative = $relative }
    })
$sources = @($sources | Sort-Object Relative)

$declared = New-IriMap
$imports = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($source in $sources) {
    $facts = Read-TurtleFacts -Riot $riot -InputPath $source.FullName -Label "ontology/$($source.Relative)"
    foreach ($iri in $facts.Ontologies) {
        if (-not $declared.ContainsKey($iri)) {
            $declared[$iri] = [System.Collections.Generic.List[string]]::new()
        }
        if (-not $declared[$iri].Contains($source.Relative)) {
            $declared[$iri].Add($source.Relative)
        }
    }
    foreach ($iri in $facts.Imports) {
        [void]$imports.Add($iri)
    }
}

$external = @($imports | Where-Object { -not $declared.ContainsKey($_) } | Sort-Object)
$lockPath = Join-Path $root 'ci/upstream.lock'
$pins = Read-UpstreamLock -Path $lockPath

$stage = Join-Path ([System.IO.Path]::GetTempPath()) ("ontology-publish-" + [guid]::NewGuid().ToString('n'))
$tree = Join-Path $stage 'tree'
$pinWork = Join-Path $stage 'pins'
$partial = Join-Path $root 'ontology.zip.partial'
try {
    $pinIndex = New-IriMap
    if ($external.Count -gt 0 -and $pins.Count -gt 0) {
        $pinIndex = Get-PinIndex -Pins $pins -Riot $riot -Work $pinWork
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($iri in @($declared.Keys | Sort-Object)) {
        $winner = Resolve-OntologySource -Iri $iri -RelativePaths @($declared[$iri]) -Where 'ontology'
        $entries.Add([pscustomobject]@{
                Name = $iri
                Uri  = "rdfxml/$(Get-RdfRelative $winner)"
            })
    }
    foreach ($iri in $external) {
        $href = $iri
        if ($pinIndex.ContainsKey($iri)) {
            $hit = $pinIndex[$iri]
            $href = Get-PinnedImportUri -OntologyIri $iri -VersionDate $hit.VersionDate
        }
        $entries.Add([pscustomobject]@{ Name = $iri; Uri = $href })
    }

    New-Item -ItemType Directory -Force -Path (Join-Path $tree 'turtle') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $tree 'rdfxml') | Out-Null
    foreach ($source in $sources) {
        $turtleDest = Join-PosixPath -Root (Join-Path $tree 'turtle') -RelativePosix $source.Relative
        $rdfDest = Join-PosixPath -Root (Join-Path $tree 'rdfxml') -RelativePosix (Get-RdfRelative $source.Relative)
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $turtleDest) | Out-Null
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $rdfDest) | Out-Null
        # $sources are this repository's ontology files. Pin checkouts
        # stay under $pinWork and are not copied into the zip.
        [System.IO.File]::Copy($source.FullName, $turtleDest, $true)
        $rdf = Invoke-Riot -Riot $riot -Format 'RDF/XML' -InputPath $source.FullName
        if ([string]::IsNullOrWhiteSpace($rdf)) {
            throw "riot produced no RDF/XML for ontology/$($source.Relative)"
        }
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($rdfDest, $rdf, $utf8)
    }
    Write-Catalog -Path (Join-Path $tree 'catalog.xml') -Entries $entries
    Write-OntologyZip -ZipPath $partial -Stage $tree
    [System.IO.File]::Move($partial, (Join-Path $root 'ontology.zip'), $true)
} finally {
    if (Test-Path -LiteralPath $stage) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
    if (Test-Path -LiteralPath $partial) {
        Remove-Item -LiteralPath $partial -Force
    }
}
