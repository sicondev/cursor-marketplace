#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$failures = New-Object 'System.Collections.Generic.List[string]'
function Assert-True { param([bool]$Condition, [string]$Message) if (-not $Condition) { [void]$failures.Add($Message) } }

$scripts = @(Get-ChildItem -LiteralPath $scriptDir -Filter '*.ps1' | Where-Object { $_.Name -ne 'Test-TypesetterScripts.ps1' })
Assert-True ($scripts.Count -gt 0) 'typesetter scripts exist'

foreach ($script in $scripts) {
    $bytes = [IO.File]::ReadAllBytes($script.FullName)
    $ansiText = [Text.Encoding]::Default.GetString($bytes)
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($ansiText, [ref]$tokens, [ref]$errors)
    Assert-True (@($errors).Count -eq 0) ("$($script.Name) parses under Windows PowerShell default encoding")

    $utf8 = New-Object System.Text.UTF8Encoding $false
    $utf8Text = $utf8.GetString($bytes)
    Assert-True ($utf8Text -notmatch '[^\x09\x0A\x0D\x20-\x7E]') ("$($script.Name) stays ASCII so PS 5.1 -File can parse it")
}

. (Join-Path $scriptDir 'typesetter-lib.ps1')

# PS 5.1 often throws on @($List[object]) of FileInfo; other hosts may not.
# Always prove the converter/discovery path — do not require the host-specific throw.
$probeList = New-Object 'System.Collections.Generic.List[object]'
$probeFile = Get-Item -LiteralPath $PSCommandPath
[void]$probeList.Add($probeFile)
try {
    $null = @($probeList)
} catch {
    # expected on Windows PowerShell 5.1; ignore
}

$converted = ConvertTo-TypesetterObjectArray -List $probeList
Assert-True ($converted -is [object[]]) 'ConvertTo-TypesetterObjectArray returns object[]'
Assert-True ($converted.Count -eq 1) 'ConvertTo-TypesetterObjectArray preserves count'
Assert-True ($converted[0].FullName -eq $probeFile.FullName) 'ConvertTo-TypesetterObjectArray preserves FileInfo'

$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ('typesetter-discovery-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpRoot | Out-Null
try {
    Set-Content -LiteralPath (Join-Path $tmpRoot 'Probe.csproj') -Value '<Project />' -Encoding ASCII
    $discovery = Get-TypesetterMsBuildDiscovery -RepoRoot $tmpRoot
    Assert-True ($discovery.CsProjects.Count -eq 1) 'Get-TypesetterMsBuildDiscovery finds csproj without unroll throw'
    Assert-True ($discovery.CsProjects[0].Name -eq 'Probe.csproj') 'Get-TypesetterMsBuildDiscovery returns FileInfo name'

    # EditorConfig diagnostic discovery
    $ecText = @"
root = true

[*.md]
dotnet_diagnostic.CS9999.severity = warning

[*.cs]
# comment line
dotnet_diagnostic.CS1591.severity = warning
dotnet_diagnostic.CS1570.severity = error
dotnet_diagnostic.CS1571.severity = warning
dotnet_diagnostic.CS1571.severity = none
dotnet_diagnostic.CS1572.severity = suggestion

[*.{cs,fs}]
dotnet_diagnostic.CS1573.severity = warning

[*.{fs,cs}]
dotnet_diagnostic.CS1574.severity = error

[*.{csproj,fsproj}]
dotnet_diagnostic.CS9998.severity = warning
"@
    Set-Content -LiteralPath (Join-Path $tmpRoot '.editorconfig') -Value $ecText -Encoding ASCII
    $ecDiags = @(Get-TypesetterEditorConfigDiagnostics -RepoRoot $tmpRoot)
    Assert-True ($ecDiags.Count -eq 4) 'Get-TypesetterEditorConfigDiagnostics keeps only warning/error under C# sections'
    Assert-True (($ecDiags -contains 'CS1570') -and ($ecDiags -contains 'CS1591')) 'Get-TypesetterEditorConfigDiagnostics returns CS1570 and CS1591'
    Assert-True (($ecDiags -contains 'CS1573') -and ($ecDiags -contains 'CS1574')) 'Get-TypesetterEditorConfigDiagnostics matches brace-list C# sections'
    Assert-True (-not ($ecDiags -contains 'CS1571')) 'Later none severity overrides earlier warning'
    Assert-True (-not ($ecDiags -contains 'CS9999')) 'Non-C# section diagnostic is ignored'
    Assert-True (-not ($ecDiags -contains 'CS9998')) 'Brace-list non-C# section diagnostic is ignored'

    $tooling = Get-TypesetterRepoTooling -RepoRoot $tmpRoot -SkipFormat
    Assert-True (@($tooling.lintEngines) -contains 'dotnet-diagnostics') 'Get-TypesetterRepoTooling detects dotnet-diagnostics from .editorconfig'

    # SDK vs legacy .csproj classification + multi-TFM
    $sdkPath = Join-Path $tmpRoot 'SdkMulti.csproj'
    Set-Content -LiteralPath $sdkPath -Value '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFrameworks>net472;netstandard2.0</TargetFrameworks></PropertyGroup></Project>' -Encoding ASCII
    $sdkInfo = Get-TypesetterCsprojInfo -ProjectPath $sdkPath
    Assert-True ($sdkInfo.IsSdkStyle -eq $true) 'Get-TypesetterCsprojInfo detects SDK-style project'
    Assert-True ($sdkInfo.FirstTargetFramework -eq 'net472') 'Get-TypesetterCsprojInfo extracts first TFM'

    $legacyPath = Join-Path $tmpRoot 'Legacy.csproj'
    Set-Content -LiteralPath $legacyPath -Value '<Project ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003"><PropertyGroup><TargetFrameworkVersion>v4.7.2</TargetFrameworkVersion></PropertyGroup></Project>' -Encoding ASCII
    $legacyInfo = Get-TypesetterCsprojInfo -ProjectPath $legacyPath
    Assert-True ($legacyInfo.IsSdkStyle -eq $false) 'Get-TypesetterCsprojInfo detects legacy non-SDK project'
    Assert-True ($null -eq $legacyInfo.FirstTargetFramework) 'Legacy project has null FirstTargetFramework'

    # Diagnostic line parsing
    $parsedWarn = ConvertFrom-TypesetterDiagnosticLine -Line '  Pages\Foo.aspx.cs(42,17): warning CS1591: Missing XML comment for publicly visible type or member [C:\Repos\approvals\Sicon.Web.WAP.App\Sicon.Web.WAP.App.csproj]'
    Assert-True ($null -ne $parsedWarn) 'ConvertFrom-TypesetterDiagnosticLine parses warning line'
    Assert-True ($parsedWarn.File -eq 'Pages\Foo.aspx.cs') 'Parsed file path matches'
    Assert-True ($parsedWarn.Line -eq 42 -and $parsedWarn.Column -eq 17) 'Parsed line and column match'
    Assert-True ($parsedWarn.Severity -eq 'warning' -and $parsedWarn.Code -eq 'CS1591') 'Parsed severity and code match'
    Assert-True ($parsedWarn.Message -notmatch '\[C:\\') 'Trailing project bracket is stripped from message'

    $parsedErr = ConvertFrom-TypesetterDiagnosticLine -Line 'Models\Bar.cs(10,5,10,12): error CS1002: ; expected [Bar.csproj]'
    Assert-True ($null -ne $parsedErr -and $parsedErr.Severity -eq 'error' -and $parsedErr.Code -eq 'CS1002') 'ConvertFrom-TypesetterDiagnosticLine parses 4-part span error line'
} finally {
    Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
    Write-Error ('Test-TypesetterScripts FAILED:' + [Environment]::NewLine + ' - ' + ($failures -join ([Environment]::NewLine + ' - ')))
    exit 1
}
Write-Output 'OK: typesetter-scripts'
exit 0
