#Requires -Version 5.1
<#
.SYNOPSIS
  Scripted HTTP checks for Get-AdoCoreWorkItemTags, Remove-AdoCoreWorkItemTag, and Get-AdoCoreWorkItems -Fields. No live ADO calls.
.EXAMPLE
  & "$PSScriptRoot\Test-AdoCoreWorkItemTags.ps1"
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'ado-core.ps1')

$script:StubCalls = New-Object 'System.Collections.Generic.List[object]'
$script:StubResponses = New-Object 'System.Collections.Generic.List[object]'
$script:StubIndex = 0

function Reset-AdoCoreTagStub {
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
        [object]$Body,
        [string]$ContentType,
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

$witBase = 'https://tfs.sicon.co.uk:8443/tfs/SiconProductsGit/Sicon/_apis/wit'
$tagId = 'f7605075-d625-49b2-bdba-0b5d2082f117'

try {
    Assert-True ((Get-AdoCoreLibraryVersion) -ge [version]'0.12.0') 'library version is at least 0.12.0'
    Assert-True ($null -ne (Get-Command Get-AdoCoreWorkItemTags -ErrorAction SilentlyContinue)) 'Get-AdoCoreWorkItemTags is defined'
    Assert-True ($null -ne (Get-Command Remove-AdoCoreWorkItemTag -ErrorAction SilentlyContinue)) 'Remove-AdoCoreWorkItemTag is defined'
    Assert-True ((Get-Command Get-AdoCoreWorkItems).Parameters.ContainsKey('Fields')) 'Get-AdoCoreWorkItems has -Fields'

    # List catalog: value -> { count; tags }, API objects unchanged, no prefix filtering.
    Reset-AdoCoreTagStub -Responses @(
        [pscustomobject]@{
            count = 2
            value = @(
                [pscustomobject]@{ id = $tagId; name = '221.1'; url = 'u1'; lastUpdated = '2024-01-01T00:00:00Z' },
                [pscustomobject]@{ id = 'a0000000-0000-0000-0000-000000000001'; name = 'Other'; url = 'u2'; lastUpdated = '2024-01-02T00:00:00Z' }
            )
        }
    )
    $list = Get-AdoCoreWorkItemTags -WitApiBase $witBase
    Assert-True ($script:StubCalls.Count -eq 1) 'list issues one request'
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/tags?api-version=7.1-preview.1") "list URI was $($script:StubCalls[0].Uri)"
    Assert-True ($script:StubCalls[0].Method -eq 'Get') 'list uses GET'
    Assert-True ($list.count -eq 2) 'list count is 2'
    Assert-True (@($list.tags).Count -eq 2) 'list returns both tags (no filtering)'
    Assert-True ([string]$list.tags[0].id -eq $tagId -and [string]$list.tags[0].name -eq '221.1') 'tag id and name pass through'
    Assert-True ([string]$list.tags[1].lastUpdated -eq '2024-01-02T00:00:00Z') 'lastUpdated passes through'

    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ count = 0; value = @() })
    $empty = Get-AdoCoreWorkItemTags -WitApiBase "$witBase/"
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/tags?api-version=7.1-preview.1") 'trailing slash on WitApiBase is trimmed'
    Assert-True ($empty.count -eq 0 -and @($empty.tags).Count -eq 0) 'empty catalog is count 0 and an empty array'

    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ count = 0 })
    $noValue = Get-AdoCoreWorkItemTags -WitApiBase $witBase
    Assert-True ($noValue.count -eq 0 -and @($noValue.tags).Count -eq 0) 'payload without value is an empty list'

    $untrusted = Get-ThrownError -Script { Get-AdoCoreWorkItemTags -WitApiBase 'https://evil.example.com/tfs/C/P/_apis/wit' }
    Assert-True ($null -ne $untrusted) 'untrusted WitApiBase throws'

    # Delete: expected URI + method, small return.
    Reset-AdoCoreTagStub -Responses @($null)
    $deleted = Remove-AdoCoreWorkItemTag -TagId $tagId.ToUpperInvariant() -WitApiBase $witBase
    Assert-True ($script:StubCalls.Count -eq 1) 'delete issues one request'
    Assert-True ($script:StubCalls[0].Method -eq 'Delete') 'delete uses DELETE'
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/tags/$tagId`?api-version=7.1-preview.1") "delete URI was $($script:StubCalls[0].Uri)"
    Assert-True ($deleted.tagId -eq $tagId -and $deleted.deleted -eq $true) 'delete returns normalised tagId and deleted = true'

    $badId = Get-ThrownError -Script { Remove-AdoCoreWorkItemTag -TagId 'not-a-guid' -WitApiBase $witBase }
    Assert-True ($null -ne $badId) 'non-GUID TagId throws'
    Assert-True ($script:StubCalls.Count -eq 1) 'invalid TagId does not issue a request'

    Reset-AdoCoreTagStub -Responses @([System.InvalidOperationException]::new('(404) Not Found'))
    $deleteFail = Get-ThrownError -Script { Remove-AdoCoreWorkItemTag -TagId $tagId -WitApiBase $witBase }
    Assert-True ($null -ne $deleteFail) 'server failure on delete propagates'

    # Get-AdoCoreWorkItems -Fields.
    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ value = @([pscustomobject]@{ id = 1767 }) })
    $lean = Get-AdoCoreWorkItems -WorkItemIds @(1767) -WitApiBase $witBase `
        -Fields @('System.Id', 'System.Title', 'System.AreaPath', 'System.State', 'System.Tags')
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/workitems?ids=1767&api-version=7.0&fields=System.Id,System.Title,System.AreaPath,System.State,System.Tags") `
        "fields URI was $($script:StubCalls[0].Uri)"
    Assert-True ($lean.count -eq 1 -and @($lean.workItems).Count -eq 1) 'fields batch keeps { count; workItems }'

    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ value = @([pscustomobject]@{ id = 1767 }) })
    [void](Get-AdoCoreWorkItems -WorkItemIds @(1767) -WitApiBase $witBase)
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/workitems?ids=1767&api-version=7.0") `
        "default URI has no fields: $($script:StubCalls[0].Uri)"

    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ value = @() })
    [void](Get-AdoCoreWorkItems -WorkItemIds @(1767) -WitApiBase $witBase -Fields @('', ' '))
    Assert-True ($script:StubCalls[0].Uri -notlike '*fields=*') 'blank -Fields entries add no fields= query'

    Reset-AdoCoreTagStub -Responses @([pscustomobject]@{ value = @() })
    [void](Get-AdoCoreWorkItems -WorkItemIds @(1, 2) -WitApiBase $witBase -Fields 'System.Title' -ErrorPolicy Omit)
    Assert-True ($script:StubCalls[0].Uri -eq "$witBase/workitems?ids=1,2&api-version=7.0&fields=System.Title&errorPolicy=Omit") `
        "fields + ErrorPolicy URI was $($script:StubCalls[0].Uri)"
}
catch {
    [void]$failures.Add("unhandled: $($_.Exception.Message)")
}

if ($failures.Count -gt 0) {
    $sep = [Environment]::NewLine + ' - '
    Write-Error ('Test-AdoCoreWorkItemTags FAILED:' + [Environment]::NewLine + ' - ' + ($failures -join $sep))
    exit 1
}

Write-Output 'OK: ado-core work-item tag catalog and -Fields'
exit 0
