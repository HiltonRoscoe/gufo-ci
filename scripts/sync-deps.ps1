#Requires -Version 7.0
<#
    Regenerate deps.yaml from every non-archived <Org>/gufo-* repository's
    root ci/upstream.lock via the GitHub REST API, and verify the resulting
    dependency graph is acyclic.

    Usage:
      pwsh -NoProfile -File scripts/sync-deps.ps1 [-Org HiltonRoscoe] [-OutPath deps.yaml] [-DryRun]
#>
[CmdletBinding()]
param(
    [string] $Org = 'HiltonRoscoe',
    [string] $OutPath = 'deps.yaml',
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-GitHubToken {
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
    throw 'Set GUFO_TOKEN, GH_TOKEN, or authenticate with gh.'
}

function Invoke-GitHubApiJson {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Uri,

        [Parameter(Mandatory = $true)]
        [hashtable] $Headers,

        [switch] $AllowNotFound
    )

    try {
        return Invoke-RestMethod -Uri $Uri -Headers $Headers -Method Get
    } catch {
        $statusCode = $null
        if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) {
            $statusCode = [int] $_.Exception.Response.StatusCode
        }
        if ($AllowNotFound -and $statusCode -eq 404) {
            return $null
        }
        throw "GitHub API request failed for $Uri (HTTP $statusCode): $($_.Exception.Message)"
    }
}

function Parse-UpstreamLockPins {
    param(
        [AllowEmptyString()]
        [string] $Content
    )

    $pins = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace($Content)) {
        return @()
    }
    foreach ($raw in ($Content -split '\r?\n')) {
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -le 0) { continue }
        $dep = $line.Substring(0, $eq).Trim()
        if ($dep) {
            $pins.Add($dep)
        }
    }
    return @($pins)
}

function Find-DependencyCycle {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable] $Graph
    )

    # 0/absent = unvisited, 1 = visiting, 2 = visited
    $state = @{}
    $stack = [System.Collections.Generic.List[string]]::new()
    $found = $null

    function Visit-Node {
        param([string] $Node)
        $s = if ($state.ContainsKey($Node)) { $state[$Node] } else { 0 }
        if ($s -eq 1) {
            $idx = $stack.IndexOf($Node)
            $cycleList = [System.Collections.Generic.List[string]]::new()
            for ($i = $idx; $i -lt $stack.Count; $i++) {
                $cycleList.Add($stack[$i])
            }
            $cycleList.Add($Node)
            $script:found = @($cycleList)
            return $true
        }
        if ($s -eq 2) { return $false }
        $state[$Node] = 1
        $stack.Add($Node)
        $nexts = if ($Graph.ContainsKey($Node)) { @($Graph[$Node]) } else { @() }
        foreach ($next in $nexts) {
            if (Visit-Node -Node $next) { return $true }
        }
        $stack.RemoveAt($stack.Count - 1)
        $state[$Node] = 2
        return $false
    }

    $script:found = $null
    foreach ($node in @($Graph.Keys | Sort-Object)) {
        if (Visit-Node -Node $node) {
            return $script:found
        }
    }
    return $null
}

function Format-DepsYaml {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable] $DepMap
    )

    $coreOrder = @('gufo-citation', 'gufo-coverage', 'gufo-harness', 'gufo-markup')
    $coreKeys = @($coreOrder | Where-Object { $DepMap.ContainsKey($_) })
    $otherKeys = @($DepMap.Keys | Where-Object { $coreOrder -notcontains $_ } | Sort-Object -Culture 'en-US')
    $sortedKeys = @($coreKeys + $otherKeys)

    $graph = @{}
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# gufo-* family dependency graph — direct dependents per repository.')
    $lines.Add('# Single source of truth for cascade fan-out (gufo-notify workflow).')
    $lines.Add("# Generated from each repository's root ci/upstream.lock via: pwsh -NoProfile -File scripts/sync-deps.ps1")
    $lines.Add('# The archetype template lock is not a repository and is not included.')
    $lines.Add('# The graph must stay acyclic.')
    $lines.Add('# Verify with: node scripts/lint-deps.mjs')
    $lines.Add('')

    foreach ($key in $sortedKeys) {
        $dependents = @($DepMap[$key] | Sort-Object -Unique -Culture 'en-US')
        $graph[$key] = $dependents
        $lines.Add("${key}: [$($dependents -join ', ')]")
    }
    $lines.Add('')

    $cycle = Find-DependencyCycle -Graph $graph
    if ($cycle) {
        throw "Cycle detected: $($cycle -join ' -> ')"
    }

    return ($lines -join "`n")
}

function Get-GufoOrgRepositories {
    param(
        [Parameter(Mandatory = $true)]
        [string] $OrgName,

        [Parameter(Mandatory = $true)]
        [hashtable] $Headers
    )

    $repos = [System.Collections.Generic.List[string]]::new()
    for ($page = 1; ; $page++) {
        $uri = "https://api.github.com/orgs/${OrgName}/repos?per_page=100&page=${page}&type=all"
        # Do NOT pass -AllowNotFound here: an org 404 or auth error must fail loudly,
        # never overwrite deps.yaml with an empty graph.
        $rawBatch = Invoke-GitHubApiJson -Uri $uri -Headers $Headers
        $batch = if ($null -eq $rawBatch) {
            @()
        } elseif ($rawBatch -is [System.Array]) {
            $rawBatch
        } else {
            @($rawBatch)
        }
        if ($batch.Count -eq 0) { break }
        foreach ($r in $batch) {
            if (-not $r.archived -and ([string] $r.name).StartsWith('gufo-')) {
                $repos.Add([string] $r.name)
            }
        }
        if ($batch.Count -lt 100) { break }
    }
    return @($repos | Sort-Object -Unique -Culture 'en-US')
}

function Get-RepoUpstreamPins {
    param(
        [Parameter(Mandatory = $true)]
        [string] $OrgName,

        [Parameter(Mandatory = $true)]
        [string] $RepoName,

        [Parameter(Mandatory = $true)]
        [hashtable] $Headers
    )

    $uri = "https://api.github.com/repos/${OrgName}/${RepoName}/contents/ci/upstream.lock"
    $data = Invoke-GitHubApiJson -Uri $uri -Headers $Headers -AllowNotFound
    if (-not $data -or -not $data.content) {
        return @()
    }
    $b64 = ($data.content -replace '\s+', '')
    $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
    return @(Parse-UpstreamLockPins -Content $text)
}

if ($MyInvocation.InvocationName -ne '.') {
    $token = Get-GitHubToken
    $headers = @{
        Authorization          = "Bearer $token"
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
        'User-Agent'           = 'gufo-ci-sync-deps'
    }

    $repos = @(Get-GufoOrgRepositories -OrgName $Org -Headers $headers)
    if ($repos.Count -eq 0) {
        throw "No non-archived ${Org}/gufo-* repositories found; refusing to overwrite ${OutPath}."
    }
    Write-Host "Found $($repos.Count) non-archived ${Org}/gufo-* repositories."

    $depMap = @{}
    $lockCount = 0
    foreach ($repo in $repos) {
        $pins = @(Get-RepoUpstreamPins -OrgName $Org -RepoName $repo -Headers $headers)
        if ($pins.Count -eq 0) { continue }
        $lockCount++
        foreach ($dep in $pins) {
            if (-not $depMap.ContainsKey($dep)) {
                $depMap[$dep] = [System.Collections.Generic.List[string]]::new()
            }
            $depMap[$dep].Add($repo)
        }
    }

    if ($depMap.Count -eq 0) {
        throw "No ci/upstream.lock pins discovered across $($repos.Count) repositories; refusing to overwrite ${OutPath}."
    }

    $output = Format-DepsYaml -DepMap $depMap
    Write-Host "Built acyclic graph: $($depMap.Count) upstream entries across $lockCount repositories with ci/upstream.lock."
    if ($DryRun) {
        Write-Output $output
    } else {
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($OutPath, $output, $utf8)
        Write-Host "Wrote $OutPath."
    }
}
