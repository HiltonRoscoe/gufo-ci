#Requires -Version 7.0
<#
    Paths for a hiltonroscoe.com ontology document.

    The ontology IRI is the unversioned series. Its document URL is that
    IRI with the fragment removed. The version IRI is the document URL
    plus /YYYY-MM-DD. GitHub Pages does not negotiate Accept, and a
    version IRI is a child of the document path, so that path is a
    directory. The current RDF/XML is the sibling file Pages serves as
    application/rdf+xml (<document>.rdf). The version file is the
    extensionless version IRI path, and the same bytes are also written
    at <version>.rdf. index.html sits in the document directory, beside
    the version file.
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
    return "$document/$VersionDate"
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
    $title = ConvertTo-HtmlText (($VersionIri -split '/')[-2])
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
