#Requires -Version 5.1
<#
.SYNOPSIS
  Scripted HTTP checks for Get-AdoCoreWorkItemMention. No live ADO calls.
.EXAMPLE
  & "$PSScriptRoot\Test-AdoCoreWorkItemMention.ps1"
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'ado-core.ps1')

class AdoCoreTestHttpResponse {
    [int]$StatusCode
    AdoCoreTestHttpResponse([int]$StatusCode) { $this.StatusCode = $StatusCode }
}

class AdoCoreTestHttpException : System.Exception {
    [object]$Response
    AdoCoreTestHttpException([string]$Message, [int]$StatusCode) : base($Message) {
        $this.Response = [AdoCoreTestHttpResponse]::new($StatusCode)
    }
}

$script:StubUris = New-Object 'System.Collections.Generic.List[string]'
$script:StubResponse = $null

function Invoke-WebRequest {
    param([string]$Uri, [string]$Method, [switch]$UseDefaultCredentials, [switch]$UseBasicParsing)
    [void]$script:StubUris.Add("$Method $Uri")
    if ($script:StubResponse -is [System.Exception]) { throw $script:StubResponse }
    return $script:StubResponse
}

function New-StubContent {
    param([string]$Content)
    return [pscustomobject]@{ StatusCode = 200; Content = $Content; Headers = @{} }
}

function New-StubComments {
    param([object[]]$Authors)
    $rows = @($Authors | ForEach-Object {
        '{"createdBy":{"displayName":"' + $_[0] + '","id":"' + $_[1] + '"}}'
    })
    return New-StubContent -Content ('{"comments":[' + ($rows -join ',') + ']}')
}

$failures = New-Object 'System.Collections.Generic.List[string]'

function Assert-Equal {
    param([string]$Actual, [string]$Expected, [string]$Message)
    if ($Actual -cne $Expected) { [void]$failures.Add("$Message (got: $Actual)") }
}

function Assert-Throws {
    param([scriptblock]$Script, [string]$ErrorId, [string]$Message)
    try {
        $result = & $Script
        [void]$failures.Add("$Message (did not throw; got: $result)")
    }
    catch {
        if ($ErrorId -and $_.FullyQualifiedErrorId -notlike "$ErrorId*") {
            [void]$failures.Add("$Message (ErrorId: $($_.FullyQualifiedErrorId))")
        }
    }
}

$target = @{
    WorkItemId = 12
    Collection = 'SiconProductsGit'
    Project    = 'Sicon'
    Repository = 'Repo'
    ServerUrl  = 'https://tfs.sicon.co.uk:8443'
}
$idA = '11111111-1111-1111-1111-111111111111'
$idB = '22222222-2222-2222-2222-222222222222'
$linkA = "<a href=`"#`" data-vss-mention=`"version:2.0,$idA`">@Ann Lee</a>"

try {
    $script:StubResponse = New-StubComments -Authors @(@('Ann Lee', $idA), @('Bob Ray', $idB), @('Ann Lee', $idA))
    Assert-Equal (Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' @target) $linkA 'repeat author resolves once'
    Assert-Equal $script:StubUris.Count 1 'one request only'
    Assert-Equal $script:StubUris[0] 'Get https://tfs.sicon.co.uk:8443/tfs/SiconProductsGit/Sicon/_apis/wit/workitems/12/comments?$top=20&order=desc&api-version=7.0-preview.3' 'bounded comments URI'
    Assert-Equal (Get-AdoCoreWorkItemMention -DisplayName '@Ann Lee' @target) $linkA 'leading @ is accepted'
    Assert-Equal (Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy Omit @target) $linkA 'Omit still resolves a match'

    Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann' @target } 'AdoCoreResourceNotFound' 'partial name throws not found'
    $omitted = Get-AdoCoreWorkItemMention -DisplayName 'Ann' -ErrorPolicy Omit @target
    if ($null -ne $omitted) { [void]$failures.Add("no match under Omit returns null (got: $omitted)") }

    $script:StubResponse = New-StubComments -Authors @(, @('A & B', $idA))
    Assert-Equal (Get-AdoCoreWorkItemMention -DisplayName 'A & B' @target) `
        "<a href=`"#`" data-vss-mention=`"version:2.0,$idA`">@A &amp; B</a>" 'name is HTML-encoded'

    $script:StubResponse = New-StubContent -Content '{"comments":[]}'
    Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' @target } 'AdoCoreResourceNotFound' 'no comments throws not found'

    $script:StubResponse = [AdoCoreTestHttpException]::new('Not Found', 404)
    Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' @target } 'AdoCoreResourceNotFound' '404 throws not found'
    $omitted = Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy Omit @target
    if ($null -ne $omitted) { [void]$failures.Add("404 under Omit returns null (got: $omitted)") }

    foreach ($policy in @('Fail', 'Omit')) {
        $script:StubResponse = New-StubComments -Authors @(@('Ann Lee', $idA), @('Ann Lee', $idB))
        Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy $policy @target } 'AdoCoreIdentityAmbiguous' "ambiguous name throws under $policy"

        $script:StubResponse = New-StubComments -Authors @(, @('Ann Lee', 'not-a-guid'))
        Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy $policy @target } 'AdoCoreReadFailed' "invalid id throws under $policy"

        $script:StubResponse = New-StubContent -Content '<html>'
        Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy $policy @target } 'AdoCoreReadFailed' "unreadable payload throws under $policy"

        $script:StubResponse = [AdoCoreTestHttpException]::new('Unauthorized', 401)
        Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy $policy @target } 'AdoCoreReadFailed' "401 throws under $policy"
    }

    $before = $script:StubUris.Count
    Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName '@' @target } '' 'blank name throws'
    $target.ServerUrl = 'https://example.invalid'
    Assert-Throws { Get-AdoCoreWorkItemMention -DisplayName 'Ann Lee' -ErrorPolicy Omit @target } '' 'untrusted host throws under Omit'
    Assert-Equal $script:StubUris.Count $before 'blank name and untrusted host make no request'
}
catch {
    [void]$failures.Add("unhandled: $($_.Exception.Message)")
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Host "FAIL: $_" }
    exit 1
}

Write-Output 'Test-AdoCoreWorkItemMention: pass'
exit 0
