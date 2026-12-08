#Requires -Version 7.0
<#
    Paths for a hiltonroscoe.com ontology document.

    The ontology IRI is the unversioned series. Its document URL is that
    IRI with the fragment removed. The version IRI is the document URL
    plus /YYYY-MM-DD. A non-empty fragment is one more path segment, so
    #alignment is <document>/YYYY-MM-DD/alignment. A bare # stays
    <document>/YYYY-MM-DD. GitHub Pages does not negotiate Accept, and a
    version IRI is a child of the document path, so that path is a
    directory. The current RDF/XML is the sibling file Pages serves as
    application/rdf+xml (<document>.rdf), and only the primary ontology
    is written there. The version file is the extensionless version IRI
    path, and the same bytes are also written at <version>.rdf. When a
    fragment version needs the bare date path as a directory, the
    primary version stays at that .rdf file. index.html sits in the
    document directory for the primary ontology.
#>

function ConvertTo-CalendarDate {
    param(
        [string] $Year,
        [string] $Month,
        [string] $Day
    )

    $text = '{0}-{1}-{2}' -f $Year, $Month, $Day
    $parsed = [datetime]::MinValue
    $styles = [Globalization.DateTimeStyles]::None
    $culture = [cultureinfo]::InvariantCulture
    $ok = [datetime]::TryParseExact($text, 'yyyy-MM-dd', $culture, $styles, [ref]$parsed)
    if (-not $ok) {
        throw "not a calendar date: $text"
    }
    return $parsed.ToString('yyyy-MM-dd')
}

function Get-VersionDateFromRef {
    param([string] $Ref)

    if ($Ref -notmatch '^v(\d{4})\.(\d{2})\.(\d{2})\.[1-9]\d*$') {
        return $null
    }
    return ConvertTo-CalendarDate $Matches[1] $Matches[2] $Matches[3]
}

function ConvertTo-VersionDate {
    param([datetimeoffset] $Instant)

    return $Instant.ToUniversalTime().ToString('yyyy-MM-dd')
}

function Get-PinVersionDate {
    param(
        [string] $Ref,
        [string] $CommitterIso
    )

    $fromRef = Get-VersionDateFromRef $Ref
    if ($fromRef) {
        return $fromRef
    }
    if ([string]::IsNullOrWhiteSpace($CommitterIso)) {
        throw 'pinned commit has no committer date'
    }
    return ConvertTo-VersionDate ([datetimeoffset]::Parse(
            $CommitterIso,
            [cultureinfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind))
}

function Get-DocumentUrl {
    param([string] $OntologyIri)

    if ([string]::IsNullOrWhiteSpace($OntologyIri)) {
        return $null
    }
    $bare = ($OntologyIri -split '#', 2)[0]
    if ($bare.Contains('?')) {
        return $null
    }
    $uri = $null
    if (-not [Uri]::TryCreate($bare, [UriKind]::Absolute, [ref]$uri)) {
        return $null
    }
    if ($uri.Scheme -cne 'https' -or $uri.Host -cne 'hiltonroscoe.com') {
        return $null
    }
    if ($uri.UserInfo -or -not $uri.IsDefaultPort) {
        return $null
    }
    $path = $uri.AbsolutePath
    if ($path -notmatch '^/ns/.+') {
        return $null
    }
    return ('https://hiltonroscoe.com' + $path.TrimEnd('/'))
}

function Get-IriFragment {
    param([string] $OntologyIri)

    if ([string]::IsNullOrEmpty($OntologyIri)) {
        return $null
    }
    $hash = $OntologyIri.IndexOf('#')
    if ($hash -lt 0 -or $hash -ge ($OntologyIri.Length - 1)) {
        return $null
    }
    return $OntologyIri.Substring($hash + 1)
}

function Add-FragmentSegment {
    param(
        [string] $VersionBase,
        [string] $OntologyIri
    )

    $fragment = Get-IriFragment $OntologyIri
    if ([string]::IsNullOrEmpty($fragment)) {
        return $VersionBase
    }
    # One path segment. A slash would nest another directory, and '.' or
    # '..' would leave the version directory.
    if ($fragment -eq '.' -or $fragment -eq '..' -or
        $fragment.StartsWith('.') -or $fragment.StartsWith('_') -or
        $fragment -cmatch '[\\/#?\s]') {
        throw "ontology fragment is not a path segment: $OntologyIri"
    }
    return "$VersionBase/$fragment"
}

function Test-BareOntologyIri {
    param([string] $OntologyIri)

    return [string]::IsNullOrEmpty((Get-IriFragment $OntologyIri))
}

function Get-DocumentOwnerIri {
    param([string[]] $OntologyIris)

    # The bare '#' ontology owns the document URL. That file is
    # foundational.rdf when alignment and the other fragment files are
    # published beside it. A document with one ontology owns its URL
    # even when that ontology has a fragment.
    $iris = @($OntologyIris | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $bare = @($iris | Where-Object { Test-BareOntologyIri $_ } | Sort-Object)
    if ($bare.Count -ge 1) {
        return [string]$bare[0]
    }
    if ($iris.Count -eq 1) {
        return [string]$iris[0]
    }
    return $null
}

function Get-VersionIri {
    param(
        [string] $OntologyIri,
        [string] $VersionDate
    )

    $document = Get-DocumentUrl $OntologyIri
    if (-not $document) {
        return $null
    }
    if ($VersionDate -notmatch '^\d{4}-\d{2}-\d{2}$') {
        throw "bad version date: $VersionDate"
    }
    # Reject a date that is only digits and dashes, such as 2026-13-40.
    $null = ConvertTo-CalendarDate $VersionDate.Substring(0, 4) $VersionDate.Substring(5, 2) $VersionDate.Substring(8, 2)
    return (Add-FragmentSegment -VersionBase "$document/$VersionDate" -OntologyIri $OntologyIri)
}

function Get-PinnedImportUri {
    param(
        [string] $OntologyIri,
        [string] $VersionDate
    )

    if ([string]::IsNullOrWhiteSpace($VersionDate)) {
        throw 'pinned import is missing a version date'
    }
    $version = Get-VersionIri -OntologyIri $OntologyIri -VersionDate $VersionDate
    if ($version) {
        return $version
    }
    # Not a hiltonroscoe.com document. Leave the import IRI. Do not
    # substitute a raw GitHub URL, and do not copy the file into the zip.
    return $OntologyIri
}

function Get-SiteRelativePath {
    param([string] $DocumentUrl)

    $uri = $null
    if (-not [Uri]::TryCreate($DocumentUrl, [UriKind]::Absolute, [ref]$uri)) {
        throw "not a document URL: $DocumentUrl"
    }
    $decoded = [Uri]::UnescapeDataString($uri.AbsolutePath).Trim('/')
    $segments = @($decoded -split '/')
    if ($segments.Count -lt 2 -or $segments[0] -cne 'ns') {
        throw "ontology path is outside ns/: $DocumentUrl"
    }
    foreach ($segment in $segments) {
        if ($segment -eq '' -or $segment -eq '.' -or $segment -eq '..') {
            throw "ontology path is not a site path: $DocumentUrl"
        }
        if ($segment.StartsWith('.') -or $segment.StartsWith('_') -or $segment -cmatch '[\\:#?]') {
            throw "ontology path is not a site path: $DocumentUrl"
        }
    }
    return ($segments -join '/')
}

function ConvertTo-HtmlText {
    param([string] $Value)

    return ($Value -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;' -replace '"', '&quot;')
}

function New-OntologyIndexHtml {
    param(
        [string] $CurrentRdfUrl,
        [string] $VersionIri,
        [string] $VersionDate,
        [string] $ReleaseUrl,
        [string] $Tag
    )

    $current = ConvertTo-HtmlText $CurrentRdfUrl
    $version = ConvertTo-HtmlText $VersionIri
    $release = ConvertTo-HtmlText $ReleaseUrl
    $date = ConvertTo-HtmlText $VersionDate
    $tag = ConvertTo-HtmlText $Tag
    # A fragment version IRI ends in /YYYY-MM-DD/<fragment>, so the
    # second-to-last segment is the date. The document name is the
    # current RDF file.
    $rdfName = ($CurrentRdfUrl -split '/')[-1]
    $rdfSuffix = '.rdf'
    if ($rdfName.EndsWith($rdfSuffix, [System.StringComparison]::Ordinal)) {
        $rdfName = $rdfName.Substring(0, $rdfName.Length - $rdfSuffix.Length)
    }
    $title = ConvertTo-HtmlText $rdfName
    return @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>$title</title>
</head>
<body>
<p><a href="$current">Ontology</a></p>
<p><a href="$version">Version $date</a></p>
<p><a href="$release">Release $tag</a></p>
</body>
</html>
"@
}
