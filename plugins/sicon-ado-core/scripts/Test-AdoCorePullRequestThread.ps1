#Requires -Version 5.1
<#
.SYNOPSIS
  Scripted HTTP checks for Get-AdoCorePullRequestThread. No live ADO calls.
.EXAMPLE
  & "$PSScriptRoot\Test-AdoCorePullRequestThread.ps1"
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'ado-core.ps1')

$script:StubCalls = New-Object 'System.Collections.Generic.List[object]'
$script:StubResponses = New-Object 'System.Collections.Generic.List[object]'
$script:StubIndex = 0

function Reset-AdoCoreThreadGetStub {
    param([object[]]$Responses)
    $script:StubCalls = New-Object 'System.Collections.Generic.List[object]'
    $script:StubResponses = New-Object 'System.Collections.Generic.List[object]'
    foreach ($response in @($Responses)) {
        [void]$script:StubResponses.Add($response)
    }
    $script:StubIndex = 0
}

function Invoke-RestMethod {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri,
        [string]$Method,
        [switch]$UseDefaultCredentials
    )

    [void]$script:StubCalls.Add([pscustomobject]@{ Uri = $Uri; Method = $Method })
    if ($script:StubIndex -ge $script:StubResponses.Count) {
        throw "No scripted response for $Method $Uri"
    }
    $next = $script:StubResponses[$script:StubIndex]
    $script:StubIndex++
    if ($next -is [System.Exception]) { throw $next }
    return $next
}

$failures = New-Object 'System.Collections.Generic.List[string]'

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { [void]$failures.Add($Message) }
}

function Get-ThrownError {
    param([Parameter(Mandatory = $true)][scriptblock]$Script)
    try {
        & $Script | Out-Null
        return $null
    }
    catch {
        return $_
    }
}

$endpointArgs = @{
    Collection = 'SiconProductsGit'
    Project    = 'Sicon'
    Repository = 'Repo'
    ServerUrl  = 'https://tfs.sicon.co.uk:8443'
}
$expectedUri = 'https://tfs.sicon.co.uk:8443/tfs/SiconProductsGit/Sicon/_apis/git/repositories/Repo/pullRequests/12/threads/34?api-version=7.0'

try {
    Assert-True ((Get-AdoCoreLibraryVersion) -ge [version]'0.14.0') 'library version is at least 0.14.0'
    Assert-True ($null -ne (Get-Command Get-AdoCorePullRequestThread -ErrorAction SilentlyContinue)) 'Get-AdoCorePullRequestThread is defined'

    $thread = [pscustomobject]@{
        id           = 34
        status       = 'active'
        customMarker = 'untouched'
        comments     = @(
            [pscustomobject]@{ id = 5; content = 'Same reply' }
        )
    }

    Reset-AdoCoreThreadGetStub -Responses @($thread)
    $got = Get-AdoCorePullRequestThread -PullRequestId 12 -ThreadId 34 @endpointArgs
    Assert-True ($script:StubCalls.Count -eq 1) 'one thread GET issues one request'
    Assert-True ($script:StubCalls[0].Method -eq 'Get') 'thread GET uses GET'
    Assert-True ($script:StubCalls[0].Uri -eq $expectedUri) "thread GET URI was $($script:StubCalls[0].Uri)"
    Assert-True ([int]$got.id -eq 34) 'thread id passes through'
    Assert-True ([string]$got.status -eq 'active') 'thread status passes through unclassified'
    Assert-True ([string]$got.customMarker -eq 'untouched') 'extra API fields pass through unclassified'
    Assert-True (@($got.comments).Count -eq 1) 'comments pass through'
    Assert-True ([string]$got.comments[0].content -eq 'Same reply') 'comment content passes through unclassified'

    $untrusted = Get-ThrownError -Script {
        Get-AdoCorePullRequestThread -PullRequestId 12 -ThreadId 34 `
            -Collection 'SiconProductsGit' -Project 'Sicon' -Repository 'Repo' `
            -ServerUrl 'https://example.invalid'
    }
    Assert-True ($null -ne $untrusted) 'untrusted host throws'
    Assert-True ($script:StubCalls.Count -eq 1) 'untrusted host does not call REST'
}
finally {
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
}

Write-Output 'Test-AdoCorePullRequestThread: pass'
exit 0
