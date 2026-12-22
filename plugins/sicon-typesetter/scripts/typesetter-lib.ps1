#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function ConvertTo-TypesetterNativePath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return [IO.Path]::GetFullPath($Path)
}

function Get-TypesetterGitRoot {
    param([Parameter(Mandatory = $true)][string]$Path)
    $dir = if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Split-Path -Parent $Path
    } else {
        $Path
    }
    Push-Location -LiteralPath $dir
    try {
        $root = & git rev-parse --show-toplevel 2>$null
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($root)) { return $null }
        return (ConvertTo-TypesetterNativePath -Path $root.Trim())
    } finally {
        Pop-Location
    }
}

function ConvertFrom-TypesetterGitStatusPath {
    param([Parameter(Mandatory = $true)][string]$Raw)
    # Porcelain is invoked with -z and core.quotepath=false, so paths are literal
    # (including filenames that begin/end with quotes). Do not C-unquote.
    return $Raw
}

function Get-TypesetterDirtyFiles {
    param([string]$StartPath = (Get-Location).Path)

    $root = Get-TypesetterGitRoot -Path $StartPath
    if (-not $root) { return @() }

    $tmpOut = $null
    $tmpErr = $null
    Push-Location -LiteralPath $root
    try {
        $tmpOut = [IO.Path]::GetTempFileName()
        $tmpErr = [IO.Path]::GetTempFileName()
        $p = Start-Process -FilePath 'git' -ArgumentList @('-c', 'core.quotepath=false', 'status', '--porcelain', '-uall', '-z') -WorkingDirectory $root -Wait -PassThru -NoNewWindow -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
        if ([int]$p.ExitCode -ne 0) {
            throw ("git status failed with exit code {0}." -f $p.ExitCode)
        }
        $files = New-Object 'System.Collections.Generic.List[string]'
        $fs = [IO.File]::OpenRead($tmpOut)
        try {
            $chunk = New-Object System.Collections.Generic.List[byte]
            $pendingRename = $false
            $buf = New-Object byte[] 4096
            while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                for ($b = 0; $b -lt $n; $b++) {
                    if ($buf[$b] -eq 0) {
                        $text = [Text.Encoding]::UTF8.GetString($chunk.ToArray())
                        $chunk.Clear()
                        if ($pendingRename) {
                            $pathText = ConvertFrom-TypesetterGitStatusPath -Raw $text
                            $pendingRename = $false
                        } else {
                            if ([string]::IsNullOrWhiteSpace($text) -or $text.Length -lt 3) { continue }
                            $xy = $text.Substring(0, 2)
                            if ($text.Length -ge 3 -and $text[2] -eq ' ') {
                                $pathText = $text.Substring(3)
                            } else {
                                $pathText = $text.Substring(2)
                            }
                            if ($xy -match '[RC]') {
                                $pendingRename = $true
                                continue
                            }
                            $pathText = ConvertFrom-TypesetterGitStatusPath -Raw $pathText
                        }
                        if ([string]::IsNullOrWhiteSpace($pathText)) { continue }
                        $full = ConvertTo-TypesetterNativePath -Path (Join-Path $root $pathText)
                        if (Test-Path -LiteralPath $full -PathType Leaf) {
                            [void]$files.Add($full)
                        }
                    } else {
                        [void]$chunk.Add($buf[$b])
                    }
                }
            }
        } finally {
            $fs.Dispose()
        }
        return @($files | Select-Object -Unique)
    } finally {
        Pop-Location
        if ($tmpOut -and (Test-Path -LiteralPath $tmpOut)) { Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue }
        if ($tmpErr -and (Test-Path -LiteralPath $tmpErr)) { Remove-Item -LiteralPath $tmpErr -Force -ErrorAction SilentlyContinue }
    }
}

function Test-TypesetterPackageHas {
    param($Package, [Parameter(Mandatory = $true)][string]$Name)
    if ($null -eq $Package) { return $false }
    foreach ($bucketName in @('devDependencies', 'dependencies')) {
        $bucket = $null
        if ($Package.PSObject.Properties.Name -contains $bucketName) {
            $bucket = $Package.$bucketName
        }
        if ($null -eq $bucket) { continue }
        if ($bucket.PSObject.Properties.Name -contains $Name) { return $true }
    }
    return $false
}

function Get-TypesetterPackageJson {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    $packageJson = Join-Path $RepoRoot 'package.json'
    if (-not (Test-Path -LiteralPath $packageJson)) { return $null }
    try {
        return (Get-Content -LiteralPath $packageJson -Raw | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Test-TypesetterPathExists {
    param([Parameter(Mandatory = $true)][string]$RepoRoot, [Parameter(Mandatory = $true)][string[]]$Names)
    foreach ($n in $Names) {
        if (Test-Path -LiteralPath (Join-Path $RepoRoot $n)) { return $true }
    }
    return $false
}

function ConvertTo-TypesetterObjectArray {
    param($List)
    # PS 5.1: @($list) on List[object] of FileInfo throws "Argument types do not match".
    if ($null -eq $List) { return ,@() }
    $count = [int]$List.Count
    if ($count -le 0) { return ,@() }
    $arr = New-Object object[] $count
    for ($i = 0; $i -lt $count; $i++) {
        $arr[$i] = $List[$i]
    }
    return ,$arr
}

function Get-TypesetterMsBuildDiscovery {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    $skip = @('packages', 'node_modules', 'bin', 'obj', '.git')
    $csprojs = New-Object 'System.Collections.Generic.List[object]'
    $propsFiles = New-Object 'System.Collections.Generic.List[object]'
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($RepoRoot)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($proj in @(Get-ChildItem -LiteralPath $dir -Filter '*.csproj' -File -ErrorAction SilentlyContinue)) {
            [void]$csprojs.Add($proj)
        }
        foreach ($propsName in @('Directory.Build.props', 'Directory.Packages.props', 'Directory.Build.targets')) {
            $propsPath = Join-Path $dir $propsName
            if (Test-Path -LiteralPath $propsPath -PathType Leaf) {
                [void]$propsFiles.Add((Get-Item -LiteralPath $propsPath))
            }
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue)) {
            if ($skip -contains $child.Name) { continue }
            $stack.Push($child.FullName)
        }
    }
    return [pscustomobject]@{
        CsProjects = (ConvertTo-TypesetterObjectArray -List $csprojs)
        PropsFiles = (ConvertTo-TypesetterObjectArray -List $propsFiles)
    }
}

function Get-TypesetterCsProjects {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    return @((Get-TypesetterMsBuildDiscovery -RepoRoot $RepoRoot).CsProjects)
}

function New-TypesetterProjectDirectoryIndex {
    param([object[]]$CsProjects = @())
    $index = @{}
    foreach ($proj in @($CsProjects)) {
        $dir = Split-Path -Parent $proj.FullName
        if (-not $index.ContainsKey($dir)) {
            $index[$dir] = $proj.FullName
        }
    }
    return $index
}

function Get-TypesetterRepoTooling {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [switch]$SkipFormat,
        [switch]$SkipLint
    )

    $pkg = $null
    $needPkg = $true
    $formatEngines = New-Object 'System.Collections.Generic.List[string]'
    $lintEngines = New-Object 'System.Collections.Generic.List[string]'
    $discovery = $null
    $projectIndex = @{}

    if (-not $SkipFormat) {
        if ($needPkg) { $pkg = Get-TypesetterPackageJson -RepoRoot $RepoRoot; $needPkg = $false }
        if ((Test-TypesetterPathExists -RepoRoot $RepoRoot -Names @('.prettierrc', '.prettierrc.json', '.prettierrc.yml', '.prettierrc.yaml', 'prettier.config.js', 'prettier.config.cjs', 'prettier.config.mjs')) -or (Test-TypesetterPackageHas -Package $pkg -Name 'prettier')) {
            [void]$formatEngines.Add('prettier')
        }
        $sln = @(Get-ChildItem -LiteralPath $RepoRoot -Filter '*.sln' -File -ErrorAction SilentlyContinue)
        $hasCs = $false
        if ($sln.Count -gt 0) {
            $hasCs = $true
            if ($null -eq $discovery) {
                $discovery = Get-TypesetterMsBuildDiscovery -RepoRoot $RepoRoot
                $projectIndex = New-TypesetterProjectDirectoryIndex -CsProjects $discovery.CsProjects
            }
        }
        if (-not $hasCs) {
            if ($null -eq $discovery) {
                $discovery = Get-TypesetterMsBuildDiscovery -RepoRoot $RepoRoot
                $projectIndex = New-TypesetterProjectDirectoryIndex -CsProjects $discovery.CsProjects
            }
            if (@($discovery.CsProjects).Count -gt 0) { $hasCs = $true }
        }
        if ($hasCs) { [void]$formatEngines.Add('dotnet') }
    }

    if (-not $SkipLint) {
        if ($needPkg) { $pkg = Get-TypesetterPackageJson -RepoRoot $RepoRoot; $needPkg = $false }
        if ((Test-TypesetterPathExists -RepoRoot $RepoRoot -Names @('.eslintrc', '.eslintrc.cjs', '.eslintrc.js', '.eslintrc.json', '.eslintrc.yml', 'eslint.config.js', 'eslint.config.cjs', 'eslint.config.mjs', 'eslint.config.ts')) -or (Test-TypesetterPackageHas -Package $pkg -Name 'eslint')) {
            [void]$lintEngines.Add('eslint')
        }
        if ($null -eq $discovery) {
            $discovery = Get-TypesetterMsBuildDiscovery -RepoRoot $RepoRoot
            $projectIndex = New-TypesetterProjectDirectoryIndex -CsProjects $discovery.CsProjects
        }
        $analyzerProbe = New-Object 'System.Collections.Generic.List[object]'
        foreach ($p in @($discovery.CsProjects)) { [void]$analyzerProbe.Add($p) }
        foreach ($p in @($discovery.PropsFiles)) { [void]$analyzerProbe.Add($p) }
        foreach ($p in $analyzerProbe) {
            $text = Get-Content -LiteralPath $p.FullName -Raw -ErrorAction SilentlyContinue
            if ([string]::IsNullOrEmpty($text)) { continue }
            $text = [regex]::Replace($text, '(?s)<!--.*?-->', '')
            $enabled = $false
            if ($text -match '(?i)<EnableNETAnalyzers>\s*true\s*</EnableNETAnalyzers>') { $enabled = $true }
            elseif ($text -match '(?i)<EnforceCodeStyleInBuild>\s*true\s*</EnforceCodeStyleInBuild>') { $enabled = $true }
            elseif ($text -match '(?i)<AnalysisLevel>\s*(?!none\s*<)[^<]+</AnalysisLevel>') { $enabled = $true }
            elseif ($text -match '(?i)<EffectiveAnalysisLevel>\s*(?!none\s*<)[^<]+</EffectiveAnalysisLevel>') { $enabled = $true }
            elseif ($text -match '(?i)<PackageReference[^>]*Include\s*=\s*[''"]Microsoft\.CodeAnalysis\.NetAnalyzers[''"]') { $enabled = $true }
            if ($enabled) {
                [void]$lintEngines.Add('dotnet-analyzers')
                break
            }
        }
        $ecDiags = @(Get-TypesetterEditorConfigDiagnostics -RepoRoot $RepoRoot)
        if ($ecDiags.Count -gt 0 -and @($discovery.CsProjects).Count -gt 0) {
            [void]$lintEngines.Add('dotnet-diagnostics')
        }
    } else {
        $ecDiags = @()
    }

    $formatEngine = 'none'
    if ($formatEngines.Count -gt 0) { $formatEngine = [string]$formatEngines[0] }
    $lintEngine = 'none'
    if ($lintEngines.Count -gt 0) { $lintEngine = [string]$lintEngines[0] }

    return [pscustomobject]@{
        formatEngine            = $formatEngine
        formatEngines           = @($formatEngines)
        lintEngine              = $lintEngine
        lintEngines             = @($lintEngines)
        projectIndex            = $projectIndex
        editorConfigDiagnostics = @($ecDiags)
    }
}

function Get-TypesetterFormatEngine {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    return [string](Get-TypesetterRepoTooling -RepoRoot $RepoRoot -SkipLint).formatEngine
}

function Get-TypesetterLintEngine {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    return [string](Get-TypesetterRepoTooling -RepoRoot $RepoRoot -SkipFormat).lintEngine
}

function Get-TypesetterProjectDirectoryIndex {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)
    return (New-TypesetterProjectDirectoryIndex -CsProjects (Get-TypesetterCsProjects -RepoRoot $RepoRoot))
}

function Get-TypesetterSolutionOrProject {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [string[]]$PreferFiles = @(),
        $ProjectIndex = $null
    )

    $rootFull = ConvertTo-TypesetterNativePath -Path $RepoRoot
    if ($null -eq $ProjectIndex -and (@($PreferFiles | Where-Object { $_ -match '\.cs$' }).Count -gt 0)) {
        $ProjectIndex = Get-TypesetterProjectDirectoryIndex -RepoRoot $RepoRoot
    }
    foreach ($f in $PreferFiles) {
        if ($f -notmatch '\.cs$') { continue }
        $dir = Split-Path -Parent $f
        while ($dir -and $dir.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
            if ($ProjectIndex -and $ProjectIndex.ContainsKey($dir)) {
                return [string]$ProjectIndex[$dir]
            }
            $proj = @(Get-ChildItem -LiteralPath $dir -Filter '*.csproj' -File -ErrorAction SilentlyContinue)
            if ($proj.Count -gt 0) { return $proj[0].FullName }
            $parent = Split-Path -Parent $dir
            if ($parent -eq $dir) { break }
            $dir = $parent
        }
    }

    if (@($PreferFiles | Where-Object { $_ -match '\.cs$' }).Count -gt 0) {
        return $null
    }

    $sln = @(Get-ChildItem -LiteralPath $RepoRoot -Filter '*.sln' -File -ErrorAction SilentlyContinue |
        Sort-Object Name)
    if ($sln.Count -gt 0) { return $sln[0].FullName }

    $csproj = @(Get-TypesetterCsProjects -RepoRoot $RepoRoot | Sort-Object FullName)
    if ($csproj.Count -gt 0) { return $csproj[0].FullName }
    return $null
}

function Group-TypesetterCsFilesByProject {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string[]]$CsFiles,
        $ProjectIndex = $null
    )
    if ($null -eq $ProjectIndex -or @($ProjectIndex.Keys).Count -eq 0) {
        $ProjectIndex = Get-TypesetterProjectDirectoryIndex -RepoRoot $RepoRoot
    }
    $map = @{}
    foreach ($cs in $CsFiles) {
        $target = Get-TypesetterSolutionOrProject -RepoRoot $RepoRoot -PreferFiles @($cs) -ProjectIndex $ProjectIndex
        if (-not $target) { continue }
        if (-not $map.ContainsKey($target)) {
            $map[$target] = New-Object 'System.Collections.Generic.List[string]'
        }
        [void]$map[$target].Add($cs)
    }
    return $map
}

function Add-TypesetterReportOutput {
    param(
        [AllowNull()][string]$Existing,
        [AllowNull()][string]$Chunk,
        [int]$MaxChars = 8000
    )
    if ([string]::IsNullOrEmpty($Chunk)) { return [string]$Existing }
    $sb = New-Object System.Text.StringBuilder
    if (-not [string]::IsNullOrEmpty($Existing)) {
        [void]$sb.Append($Existing)
        if (-not $Existing.EndsWith([Environment]::NewLine)) {
            [void]$sb.AppendLine()
        }
    }
    $remain = $MaxChars - $sb.Length
    if ($remain -le 0) {
        return ($sb.ToString() + '... (output truncated)')
    }
    if ($Chunk.Length -gt $remain) {
        [void]$sb.Append($Chunk.Substring(0, $remain))
        [void]$sb.Append('... (output truncated)')
    } else {
        [void]$sb.Append($Chunk)
    }
    return $sb.ToString()
}

function Get-TypesetterPathComparer {
    if ($env:OS -eq 'Windows_NT') {
        return [StringComparer]::OrdinalIgnoreCase
    }
    return [StringComparer]::Ordinal
}

function Test-TypesetterSafeRepoFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$RepoRoot
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $item = Get-Item -LiteralPath $Path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
    $full = ConvertTo-TypesetterNativePath -Path $Path
    $rootFull = ConvertTo-TypesetterNativePath -Path $RepoRoot
    $rootTrim = $rootFull.TrimEnd('\', '/')
    if (-not $rootFull.EndsWith([string][IO.Path]::DirectorySeparatorChar)) {
        $rootFull += [IO.Path]::DirectorySeparatorChar
    }
    if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { return $false }

    $cursor = Split-Path -Parent $full
    while ($cursor -and $cursor.Length -ge $rootTrim.Length) {
        if (-not (Test-Path -LiteralPath $cursor)) { return $false }
        $dirItem = Get-Item -LiteralPath $cursor -Force
        if (($dirItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        if ($cursor.Equals($rootTrim, [StringComparison]::OrdinalIgnoreCase)) { break }
        $parent = Split-Path -Parent $cursor
        if ($parent -eq $cursor) { break }
        $cursor = $parent
    }
    return $true
}

function ConvertTo-TypesetterRelativeInclude {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string[]]$Files
    )
    $rootFull = (ConvertTo-TypesetterNativePath -Path $RepoRoot).TrimEnd('\', '/')
    $rels = foreach ($f in $Files) {
        $full = ConvertTo-TypesetterNativePath -Path $f
        if ($full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
            $rel = $full.Substring($rootFull.Length).TrimStart('\', '/')
            $rel -replace '\\', '/'
        }
    }
    return @($rels | Where-Object { $_ } | Select-Object -Unique)
}

function Group-TypesetterByRoot {
    param([string[]]$Files)

    $map = @{}
    $cache = @{}
    foreach ($f in $Files) {
        $dir = if (Test-Path -LiteralPath $f -PathType Leaf) { Split-Path -Parent $f } else { $f }
        $root = $null
        if ($cache.ContainsKey($dir)) {
            $root = $cache[$dir]
        } else {
            $cursor = $dir
            while ($cursor) {
                if ($cache.ContainsKey($cursor)) {
                    $root = $cache[$cursor]
                    break
                }
                $parent = Split-Path -Parent $cursor
                if (-not $parent -or $parent -eq $cursor) { break }
                $cursor = $parent
            }
            if (-not $root) {
                $root = Get-TypesetterGitRoot -Path $dir
            }
            if ($root) {
                $fill = $dir
                $rootFull = ConvertTo-TypesetterNativePath -Path $root
                while ($fill -and $fill.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
                    $cache[$fill] = $root
                    if ($fill.Equals($rootFull, [StringComparison]::OrdinalIgnoreCase)) { break }
                    $parent = Split-Path -Parent $fill
                    if (-not $parent -or $parent -eq $fill) { break }
                    $fill = $parent
                }
            } else {
                $cache[$dir] = $null
            }
        }
        if (-not $root) { continue }
        if (-not $map.ContainsKey($root)) {
            $map[$root] = New-Object 'System.Collections.Generic.List[string]'
        }
        [void]$map[$root].Add($f)
    }
    return $map
}

function Invoke-TypesetterNative {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$ArgumentList,
        [int]$MaxChars = 8000
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $resolved = Get-Command -Name $FilePath -ErrorAction SilentlyContinue
        if (-not $resolved) {
            return [pscustomobject]@{
                ExitCode = 127
                Output   = ("Executable not found: {0}" -f $FilePath)
            }
        }
        $sb = New-Object System.Text.StringBuilder
        $truncated = $false
        & $FilePath @ArgumentList 2>&1 | ForEach-Object {
            $line = "$_"
            $remain = $MaxChars - $sb.Length
            if ($remain -le 0) {
                $truncated = $true
            } elseif ($line.Length -ge $remain) {
                [void]$sb.Append($line.Substring(0, $remain))
                $truncated = $true
            } else {
                [void]$sb.AppendLine($line)
            }
        }
        $output = $sb.ToString()
        if ($truncated) {
            $output = $output + '... (output truncated)'
        }
        return [pscustomobject]@{
            ExitCode = [int]$LASTEXITCODE
            Output   = $output
        }
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Resolve-TypesetterLocalJsTool {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string]$Name
    )
    $bin = Join-Path $RepoRoot 'node_modules\.bin'
    foreach ($candidate in @(
            (Join-Path $bin "$Name.cmd"),
            (Join-Path $bin "$Name.ps1"),
            (Join-Path $bin $Name)
        )) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Get-TypesetterEditorConfigDiagnostics {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)

    $ecPath = Join-Path $RepoRoot '.editorconfig'
    if (-not (Test-Path -LiteralPath $ecPath -PathType Leaf)) { return @() }

    $lines = Get-Content -LiteralPath $ecPath -ErrorAction SilentlyContinue
    if ($null -eq $lines) { return @() }

    $inCsSection = $false
    $severities = @{}
    foreach ($rawLine in @($lines)) {
        $line = [string]$rawLine
        $trimmed = $line.Trim()
        if ([string]::IsNullOrEmpty($trimmed)) { continue }
        if ($trimmed.StartsWith('#') -or $trimmed.StartsWith(';')) { continue }

        if ($trimmed -match '^\[(.+)\]$') {
            $header = $Matches[1].Trim()
            $inCsSection = (
                $header -eq '*' -or
                $header -match '(?i)^(\*\*?/)?\*\.cs$' -or
                $header -match '(?i)^(\*\*?/)?\*\.\{[^}]*(?<=[{,\s])cs(?=[},\s])[^}]*\}$'
            )
            continue
        }

        if (-not $inCsSection) { continue }

        if ($trimmed -match '(?i)^dotnet_diagnostic\.([A-Za-z]+\d+)\.severity\s*=\s*(warning|error|none|silent|suggestion|default)\b') {
            $id = $Matches[1].ToUpperInvariant()
            $sev = $Matches[2].ToLowerInvariant()
            $severities[$id] = $sev
        }
    }

    $active = New-Object 'System.Collections.Generic.List[string]'
    foreach ($k in @($severities.Keys | Sort-Object)) {
        if ($severities[$k] -eq 'warning' -or $severities[$k] -eq 'error') {
            [void]$active.Add($k)
        }
    }
    return [string[]]$active.ToArray()
}

function Get-TypesetterCsprojInfo {
    param([Parameter(Mandatory = $true)][string]$ProjectPath)

    $text = ''
    if (Test-Path -LiteralPath $ProjectPath -PathType Leaf) {
        $text = Get-Content -LiteralPath $ProjectPath -Raw -ErrorAction SilentlyContinue
    }
    if ([string]::IsNullOrEmpty($text)) {
        return [pscustomobject]@{
            IsSdkStyle           = $false
            FirstTargetFramework = $null
        }
    }
    $clean = [regex]::Replace($text, '(?s)<!--.*?-->', '')
    $isSdk = [bool]($clean -match '(?is)<Project\b[^>]*\bSdk\s*=')
    $firstTfm = $null
    if ($clean -match '(?is)<TargetFrameworks>\s*([^<]+?)\s*</TargetFrameworks>') {
        $tfms = @($Matches[1] -split ';' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrEmpty($_) })
        if ($tfms.Count -gt 0) {
            $candidate = [string]$tfms[0]
            if ($candidate -match '^[A-Za-z][A-Za-z0-9._-]*$') {
                $firstTfm = $candidate
            }
        }
    }
    return [pscustomobject]@{
        IsSdkStyle           = $isSdk
        FirstTargetFramework = $firstTfm
    }
}

function Resolve-TypesetterMsBuildPath {
    $cmd = Get-Command -Name 'msbuild' -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return [string]$cmd.Source }

    $candidates = @()
    if (${env:ProgramFiles(x86)}) {
        $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe')
    }
    if ($env:ProgramFiles) {
        $candidates += (Join-Path $env:ProgramFiles 'Microsoft Visual Studio\Installer\vswhere.exe')
    }

    foreach ($vswhere in $candidates) {
        if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) { continue }
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $found = @(& $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' 2>$null)
            foreach ($p in $found) {
                $trimmed = ([string]$p).Trim()
                if ($trimmed -and (Test-Path -LiteralPath $trimmed -PathType Leaf)) {
                    return $trimmed
                }
            }
        } finally {
            $ErrorActionPreference = $prev
        }
    }
    return $null
}

function ConvertFrom-TypesetterDiagnosticLine {
    param([AllowNull()][string]$Line)

    if ([string]::IsNullOrWhiteSpace($Line)) { return $null }
    if ($Line -match '^\s*(?<file>.+?)\((?<line>\d+),(?<col>\d+)(?:,\d+,\d+)?\):\s*(?<severity>warning|error)\s+(?<code>[A-Za-z]+\d+):\s*(?<message>.+?)(?:\s*\[[^\]]+\])?\s*$') {
        return [pscustomobject]@{
            File     = $Matches['file'].Trim()
            Line     = [int]$Matches['line']
            Column   = [int]$Matches['col']
            Severity = $Matches['severity'].ToLowerInvariant()
            Code     = $Matches['code'].ToUpperInvariant()
            Message  = $Matches['message'].Trim()
        }
    }
    return $null
}

function Invoke-TypesetterDotnetDiagnostics {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string[]]$CsFiles,
        [Parameter(Mandatory = $true)][string[]]$DiagnosticIds,
        $ProjectIndex = $null,
        [int]$MaxIssues = 50
    )

    $comparer = Get-TypesetterPathComparer
    $dirtySet = New-Object 'System.Collections.Generic.HashSet[string]' ($comparer)
    $rootFull = (ConvertTo-TypesetterNativePath -Path $RepoRoot).TrimEnd('\', '/')
    foreach ($f in @($CsFiles)) {
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        $full = ConvertTo-TypesetterNativePath -Path $f
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            [void]$dirtySet.Add($full)
        }
    }

    if ($dirtySet.Count -eq 0 -or @($DiagnosticIds).Count -eq 0) {
        return [pscustomobject]@{
            Ok         = $true
            IssueCount = 0
            ErrorCount = 0
            Output     = ''
        }
    }

    $idSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $xmlDocIds = @('CS1570', 'CS1571', 'CS1572', 'CS1573', 'CS1591')
    $needsDocFile = $false
    $onlyCompilerRules = $true
    foreach ($id in @($DiagnosticIds)) {
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        $upper = $id.Trim().ToUpperInvariant()
        [void]$idSet.Add($upper)
        if ($xmlDocIds -contains $upper) { $needsDocFile = $true }
        if ($upper -notmatch '^CS\d+$') { $onlyCompilerRules = $false }
    }

    $byProj = Group-TypesetterCsFilesByProject -RepoRoot $RepoRoot -CsFiles @($dirtySet) -ProjectIndex $ProjectIndex
    if ($byProj.Count -eq 0) {
        return [pscustomobject]@{
            Ok         = $false
            IssueCount = 0
            ErrorCount = 1
            Output     = 'No .csproj found for dirty C# files.'
        }
    }

    $seenIssues = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $seenErrors = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $issueLines = New-Object 'System.Collections.Generic.List[string]'
    $errorLines = New-Object 'System.Collections.Generic.List[string]'
    $totalIssues = 0
    $totalErrors = 0
    $maxErrors = 15

    foreach ($target in @($byProj.Keys | Sort-Object)) {
        $info = Get-TypesetterCsprojInfo -ProjectPath $target
        $projDir = Split-Path -Parent $target
        $tempDocDir = $null
        $tempDocExpr = $null
        if ($needsDocFile) {
            $tempDocDir = Join-Path ([IO.Path]::GetTempPath()) ('typesetter-doc-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tempDocDir -Force | Out-Null
            $tempDocExpr = Join-Path $tempDocDir 'typesetter-doc.xml'
        }

        $exe = $null
        $prepArgs = New-Object 'System.Collections.Generic.List[string]'
        $buildArgs = New-Object 'System.Collections.Generic.List[string]'
        if ($info.IsSdkStyle) {
            $dotnetCmd = Get-Command -Name 'dotnet' -ErrorAction SilentlyContinue
            if (-not $dotnetCmd) {
                $totalErrors++
                if ($errorLines.Count -lt $maxErrors) {
                    [void]$errorLines.Add(('dotnet executable not found for project: {0}' -f (Split-Path -Leaf $target)))
                }
                continue
            }
            $exe = $dotnetCmd.Source
            [void]$prepArgs.Add('build')
            [void]$prepArgs.Add($target)
            [void]$prepArgs.Add('--no-restore')
            [void]$prepArgs.Add('-nologo')
            [void]$prepArgs.Add('-v:quiet')
            [void]$prepArgs.Add('-t:ResolveProjectReferences')
            [void]$prepArgs.Add('-p:TreatWarningsAsErrors=false')
            if ($info.FirstTargetFramework) {
                [void]$prepArgs.Add('-f')
                [void]$prepArgs.Add($info.FirstTargetFramework)
            }

            [void]$buildArgs.Add('build')
            [void]$buildArgs.Add($target)
            [void]$buildArgs.Add('--no-restore')
            [void]$buildArgs.Add('--no-dependencies')
            [void]$buildArgs.Add('--no-incremental')
            [void]$buildArgs.Add('-nologo')
            [void]$buildArgs.Add('-v:minimal')
            [void]$buildArgs.Add('-p:TreatWarningsAsErrors=false')
            if ($info.FirstTargetFramework) {
                [void]$buildArgs.Add('-f')
                [void]$buildArgs.Add($info.FirstTargetFramework)
            }
            if ($needsDocFile) {
                [void]$buildArgs.Add('-p:GenerateDocumentationFile=true')
                [void]$buildArgs.Add(('-p:DocumentationFile={0}' -f $tempDocExpr))
            }
            if ($onlyCompilerRules) {
                [void]$buildArgs.Add('-p:RunAnalyzers=false')
            }
        } else {
            $exe = Resolve-TypesetterMsBuildPath
            if (-not $exe) {
                $totalErrors++
                if ($errorLines.Count -lt $maxErrors) {
                    [void]$errorLines.Add(('MSBuild.exe not found for legacy project: {0}' -f (Split-Path -Leaf $target)))
                }
                continue
            }
            [void]$prepArgs.Add($target)
            [void]$prepArgs.Add('/t:ResolveProjectReferences')
            [void]$prepArgs.Add('/nologo')
            [void]$prepArgs.Add('/v:quiet')
            [void]$prepArgs.Add('/p:TreatWarningsAsErrors=false')

            [void]$buildArgs.Add($target)
            [void]$buildArgs.Add('/t:Rebuild')
            [void]$buildArgs.Add('/nologo')
            [void]$buildArgs.Add('/v:minimal')
            [void]$buildArgs.Add('/p:BuildProjectReferences=false')
            [void]$buildArgs.Add('/p:TreatWarningsAsErrors=false')
            if ($needsDocFile) {
                [void]$buildArgs.Add(('/p:DocumentationFile={0}' -f $tempDocExpr))
            }
            if ($onlyCompilerRules) {
                [void]$buildArgs.Add('/p:RunAnalyzers=false')
            }
        }

        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $projErrorsBefore = $totalErrors
        $exitCode = 0
        try {
            $prepArray = $prepArgs.ToArray()
            $null = & $exe @prepArray 2>&1
            $argArray = $buildArgs.ToArray()
            & $exe @argArray 2>&1 | ForEach-Object {
                $diag = ConvertFrom-TypesetterDiagnosticLine -Line ("$_")
                if ($null -eq $diag) { return }

                $resolvedFile = $diag.File
                try {
                    if ([IO.Path]::IsPathRooted($diag.File)) {
                        $resolvedFile = ConvertTo-TypesetterNativePath -Path $diag.File
                    } else {
                        $resolvedFile = ConvertTo-TypesetterNativePath -Path (Join-Path $projDir $diag.File)
                    }
                } catch {
                    $resolvedFile = $diag.File
                }

                $relPath = $resolvedFile
                if ($resolvedFile.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
                    $relPath = ($resolvedFile.Substring($rootFull.Length).TrimStart('\', '/')) -replace '\\', '/'
                }

                if ($diag.Severity -eq 'error') {
                    $errKey = '{0}|{1}|{2}|{3}' -f $relPath, $diag.Line, $diag.Column, $diag.Code
                    if ($seenErrors.Add($errKey)) {
                        $totalErrors++
                        if ($errorLines.Count -lt $maxErrors) {
                            [void]$errorLines.Add(('{0}({1},{2}): error {3}: {4}' -f $relPath, $diag.Line, $diag.Column, $diag.Code, $diag.Message))
                        }
                    }
                } elseif ($dirtySet.Contains($resolvedFile) -and $idSet.Contains($diag.Code)) {
                    $issueKey = '{0}|{1}|{2}|{3}' -f $relPath, $diag.Line, $diag.Column, $diag.Code
                    if ($seenIssues.Add($issueKey)) {
                        $totalIssues++
                        if ($issueLines.Count -lt $MaxIssues) {
                            [void]$issueLines.Add(('{0}({1},{2}): {3}: {4}' -f $relPath, $diag.Line, $diag.Column, $diag.Code, $diag.Message))
                        }
                    }
                }
            }
            $exitCode = [int]$LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevEap
            if ($tempDocDir -and (Test-Path -LiteralPath $tempDocDir)) {
                Remove-Item -LiteralPath $tempDocDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        if ($exitCode -ne 0 -and $totalErrors -eq $projErrorsBefore) {
            $totalErrors++
            if ($errorLines.Count -lt $maxErrors) {
                [void]$errorLines.Add(('Build failed for {0} (exit {1}).' -f (Split-Path -Leaf $target), $exitCode))
            }
        }
    }

    $outLines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($e in $errorLines) { [void]$outLines.Add($e) }
    if ($totalErrors -gt $maxErrors) {
        [void]$outLines.Add(('... (+{0} more build errors)' -f ($totalErrors - $maxErrors)))
    }
    foreach ($i in $issueLines) { [void]$outLines.Add($i) }
    if ($totalIssues -gt $MaxIssues) {
        [void]$outLines.Add(('... (+{0} more diagnostic issues)' -f ($totalIssues - $MaxIssues)))
    }

    return [pscustomobject]@{
        Ok         = ($totalErrors -eq 0 -and $totalIssues -eq 0)
        IssueCount = $totalIssues
        ErrorCount = $totalErrors
        Output     = ($outLines.ToArray() -join [Environment]::NewLine)
    }
}
