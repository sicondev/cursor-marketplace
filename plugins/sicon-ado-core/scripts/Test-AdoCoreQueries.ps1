#Requires -Version 5.1
<#
.SYNOPSIS
  Scripted HTTP checks for Get-AdoCoreQueries. No live ADO calls.
.EXAMPLE
  & "$PSScriptRoot\Test-AdoCoreQueries.ps1"
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'ado-core.ps1')

$script:StubCalls = New-Object 'System.Collections.Generic.List[object]'
$script:StubResponses = New-Object 'System.Collections.Generic.List[object]'
$script:StubIndex = 0

function Reset-AdoCoreQueryStub {
    param([object[]]$Responses)
    $script:StubCalls = New-Object 'System.Collections.Generic.List[object]'
    $script:StubResponses = New-Object 'System.Collections.Generic.List[object]'
    foreach ($response in @($Responses)) {
        [void]$script:StubResponses.Add($response)
    }
    $script:StubIndex = 0
}

function New-StubHttpResponse {
    param(
        [object]$BodyObject,
        [int]$StatusCode = 200
    )
    $json = if ($null -eq $BodyObject) { '' } else { $BodyObject | ConvertTo-Json -Depth 10 -Compress }
    return [pscustomobject]@{
        StatusCode = $StatusCode
        Content    = $json
    }
}

function New-StubHttpError {
    param(
        [int]$StatusCode,
        [string]$Message = 'HTTP error'
    )
    $resp = [pscustomobject]@{ StatusCode = $StatusCode }
    $ex = New-Object System.Net.WebException($Message)
    Add-Member -InputObject $ex -MemberType NoteProperty -Name 'Response' -Value $resp -Force
    return $ex
}

function Invoke-WebRequest {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri,
        [string]$Method,
        [switch]$UseDefaultCredentials,
        [switch]$UseBasicParsing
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

$witBase = 'https://tfs.sicon.co.uk:8443/tfs/SiconProductsGit/Sicon/_apis/wit'

try {
    Assert-True ((Get-AdoCoreLibraryVersion) -ge [version]'0.13.0') 'library version is at least 0.13.0'
    Assert-True ($null -ne (Get-Command Get-AdoCoreQueries -ErrorAction SilentlyContinue)) 'Get-AdoCoreQueries is defined'

    # 1. Root call (-FolderPath omitted) returns both My Queries and Shared Queries flattened.
    Reset-AdoCoreQueryStub -Responses @(
        (New-StubHttpResponse -BodyObject @{
            count = 2
            value = @(
                @{
                    id          = '11111111-1111-1111-1111-111111111111'
                    name        = 'My Queries'
                    path        = 'My Queries'
                    isFolder    = $true
                    isPublic    = $false
                    hasChildren = $true
                    children    = @(
                        @{
                            id        = '11111111-1111-1111-1111-111111111112'
                            name      = 'Personal Bugs'
                            path      = 'My Queries/Personal Bugs'
                            isFolder  = $false
                            isPublic  = $false
                            queryType = 'flat'
                            url       = 'u-my-1'
                        }
                    )
                },
                @{
                    id          = '22222222-2222-2222-2222-222222222221'
                    name        = 'Shared Queries'
                    path        = 'Shared Queries'
                    isFolder    = $true
                    isPublic    = $true
                    hasChildren = $true
                    children    = @(
                        @{
                            id        = '22222222-2222-2222-2222-222222222222'
                            name      = 'All Bugs'
                            path      = 'Shared Queries/All Bugs'
                            isFolder  = $false
                            isPublic  = $true
                            queryType = 'flat'
                            url       = 'u-sh-1'
                        }
                    )
                }
            )
        })
    )
    $root = Get-AdoCoreQueries -WitApiBase $witBase
    Assert-True ($script:StubCalls.Count -eq 1) 'root call issues one request'
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/queries?`$depth=2&api-version=6.0") "root URI was $($script:StubCalls[0].Uri)"
    Assert-True ($root.count -eq 4 -and @($root.queries).Count -eq 4) "root count was $($root.count)"
    Assert-True ([string]$root.queries[0].path -eq 'My Queries' -and $root.queries[0].isPublic -eq $false) 'My Queries preserved'
    Assert-True ([string]$root.queries[3].path -eq 'Shared Queries/All Bugs' -and $root.queries[3].isPublic -eq $true) 'Shared Queries child preserved'

    # 2. Scoped -FolderPath with spaces and nested segment + -IncludeWiql + recursion on unexpanded child folder.
    Reset-AdoCoreQueryStub -Responses @(
        (New-StubHttpResponse -BodyObject @{
            id          = '33333333-3333-3333-3333-333333333331'
            name        = 'Website team'
            path        = 'Shared Queries/Website team'
            isFolder    = $true
            isPublic    = $true
            hasChildren = $true
            children    = @(
                @{
                    id          = '33333333-3333-3333-3333-333333333332'
                    name        = 'Deep Folder'
                    path        = 'Shared Queries/Website team/Deep Folder'
                    isFolder    = $true
                    isPublic    = $true
                    hasChildren = $true
                }
            )
        }),
        (New-StubHttpResponse -BodyObject @{
            id          = '33333333-3333-3333-3333-333333333332'
            name        = 'Deep Folder'
            path        = 'Shared Queries/Website team/Deep Folder'
            isFolder    = $true
            isPublic    = $true
            hasChildren = $true
            children    = @(
                @{
                    id        = '33333333-3333-3333-3333-333333333333'
                    name      = 'Tagged Items'
                    path      = 'Shared Queries/Website team/Deep Folder/Tagged Items'
                    isFolder  = $false
                    isPublic  = $true
                    queryType = 'flat'
                    wiql      = "SELECT [System.Id] FROM WorkItems WHERE [System.Tags] CONTAINS '221.1'"
                    url       = 'u-deep-1'
                }
            )
        })
    )
    $scoped = Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries/Website team' -IncludeWiql
    Assert-True ($script:StubCalls.Count -eq 2) "scoped recursive call issued $($script:StubCalls.Count) requests"
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/queries/Shared%20Queries/Website%20team?`$depth=2&`$expand=wiql&api-version=6.0") `
        "scoped URI was $($script:StubCalls[0].Uri)"
    Assert-True ($script:StubCalls[1].Uri -eq "$witBase/queries/33333333-3333-3333-3333-333333333332?`$depth=2&`$expand=wiql&api-version=6.0") `
        "recursive child URI was $($script:StubCalls[1].Uri)"
    Assert-True ($scoped.count -eq 3 -and @($scoped.queries).Count -eq 3) "deduped recursive count was $($scoped.count)"
    Assert-True ([string]$scoped.queries[2].wiql -like "*CONTAINS '221.1'*") 'wiql text passes through'

    # 3. -Depth 0 does not recurse even when hasChildren = true.
    Reset-AdoCoreQueryStub -Responses @(
        (New-StubHttpResponse -BodyObject @{
            id          = '44444444-4444-4444-4444-444444444441'
            name        = 'Shared Queries'
            path        = 'Shared Queries'
            isFolder    = $true
            hasChildren = $true
        })
    )
    $depth0 = Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries' -Depth 0
    Assert-True ($script:StubCalls.Count -eq 1) 'Depth 0 issues only one request'
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/queries/Shared%20Queries?`$depth=0&api-version=6.0") "Depth 0 URI was $($script:StubCalls[0].Uri)"
    Assert-True ($depth0.count -eq 1) 'Depth 0 returns only the folder itself'

    # 4. -MaxRequests cap throws AdoCoreResultTruncated.
    Reset-AdoCoreQueryStub -Responses @(
        (New-StubHttpResponse -BodyObject @{
            id          = '55555555-5555-5555-5555-555555555551'
            name        = 'Shared Queries'
            path        = 'Shared Queries'
            isFolder    = $true
            hasChildren = $true
            children    = @(
                @{
                    id          = '55555555-5555-5555-5555-555555555552'
                    name        = 'Sub'
                    path        = 'Shared Queries/Sub'
                    isFolder    = $true
                    hasChildren = $true
                }
            )
        })
    )
    $trunc = Get-ThrownError -Script { Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries' -MaxRequests 1 }
    Assert-True ($null -ne $trunc -and $trunc.FullyQualifiedErrorId -eq 'AdoCoreResultTruncated') `
        "MaxRequests cap error was $($trunc.FullyQualifiedErrorId)"

    # 5. -ErrorPolicy Fail vs Omit on 404, and 500 -> AdoCoreReadFailed.
    Reset-AdoCoreQueryStub -Responses @((New-StubHttpError -StatusCode 404 -Message 'Not Found'))
    $notFoundFail = Get-ThrownError -Script { Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries/Missing' }
    Assert-True ($null -ne $notFoundFail -and $notFoundFail.FullyQualifiedErrorId -eq 'AdoCoreResourceNotFound') `
        "404 Fail error was $($notFoundFail.FullyQualifiedErrorId)"

    Reset-AdoCoreQueryStub -Responses @((New-StubHttpError -StatusCode 404 -Message 'Not Found'))
    $notFoundOmit = Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries/Missing' -ErrorPolicy Omit
    Assert-True ($null -eq $notFoundOmit) '404 Omit returns $null'

    Reset-AdoCoreQueryStub -Responses @((New-StubHttpError -StatusCode 500 -Message 'Server Error'))
    $serverErr = Get-ThrownError -Script { Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries' -ErrorPolicy Omit }
    Assert-True ($null -ne $serverErr -and $serverErr.FullyQualifiedErrorId -eq 'AdoCoreReadFailed') `
        "500 Omit error was $($serverErr.FullyQualifiedErrorId)"

    # 6. Untrusted WitApiBase and dot-segment traversal in FolderPath throw.
    $untrusted = Get-ThrownError -Script { Get-AdoCoreQueries -WitApiBase 'https://evil.example.com/tfs/C/P/_apis/wit' }
    Assert-True ($null -ne $untrusted) 'untrusted WitApiBase throws'

    Reset-AdoCoreQueryStub -Responses @()
    $dotDot = Get-ThrownError -Script { Get-AdoCoreQueries -WitApiBase $witBase -FolderPath 'Shared Queries/../workitems' }
    Assert-True ($null -ne $dotDot) 'FolderPath with .. segment throws'
    Assert-True ($script:StubCalls.Count -eq 0) 'invalid FolderPath does not issue a request'
}
catch {
    [void]$failures.Add("unhandled: $($_.Exception.Message)")
}

if ($failures.Count -gt 0) {
    $sep = [Environment]::NewLine + ' - '
    Write-Error ('Test-AdoCoreQueries FAILED:' + [Environment]::NewLine + ' - ' + ($failures -join $sep))
    exit 1
}

Write-Output 'OK: ado-core saved queries inventory'
exit 0
