#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-PrClearancePolicyFuseReason {
    param(
        [Parameter(Mandatory = $true)]
        $Register,
        [Parameter(Mandatory = $true)]
        $Finding,
        [string[]]$ChangedPaths
    )
    $path = [string]$Finding.Path
    # Pathless findings (no location posted) have no scope to test against the
    # frozen PR file list - they continue to the specialist, which locates them.
    if ([string]::IsNullOrWhiteSpace($path)) {
        return ''
    }
    if ([bool]$Register.clearancePathsFrozen) {
        if (-not (Test-PrClearanceFindingInClearanceSnapshot -Register $Register -Path $path)) {
            if (Test-PrClearanceFindingInJoinedPaths -Register $Register -Path $path) {
                $span = Get-PrClearanceFindingLineSpan -Finding $Finding
                if ($null -ne $span) {
                    $ranges = @(Get-PrClearanceRegisterHunkRanges -Register $Register -Path $path)
                    if (-not (Test-PrClearanceLineOverlapsHunks -Start $span.start -End $span.end -Hunks $ranges)) {
                        return 'Not a line this fix changed.'
                    }
                }
            }
            else {
                return 'Not a PR clearance file or joined helper.'
            }
        }
    }
    elseif ($PSBoundParameters.ContainsKey('ChangedPaths') -and $null -ne $ChangedPaths) {
        if (-not (Test-PrClearanceFindingInPrScope -Path $path -ChangedPaths $ChangedPaths)) {
            return 'Not a file this PR changed.'
        }
    }
    if (Test-PrClearanceFingerprintExhausted -Register $Register -Finding $Finding) {
        $key = Get-PrClearanceFindingFingerprint -Finding $Finding
        $entry = Get-PrClearanceRegisterFingerprintEntry -Register $Register -Key $key
        if ($null -ne $entry) {
            if ($entry.PSObject.Properties.Name -contains 'dismissedBecauseRepeat') {
                $entry.dismissedBecauseRepeat = $true
            }
            else {
                $entry | Add-Member -NotePropertyName dismissedBecauseRepeat -NotePropertyValue $true -Force
            }
        }
        return 'Same suggestion was already completed fixed twice.'
    }
    if (Test-PrClearancePathExhausted -Register $Register -Path $path) {
        return 'This file was code-fixed in three consecutive batches.'
    }
    if (Test-PrClearancePathAmendExhausted -Register $Register -Path $path) {
        return 'This file was amended too many times in this clearance.'
    }
    return ''
}

function Get-PrClearanceFindingCommentText {
    param(
        [Parameter(Mandatory = $true)]
        $Finding
    )
    # Omit Category and Title: a Performance (or similar) label must not supply
    # the only $perf match for a non-performance Comment body (cross-tenant /
    # security). Those labels feed $riskText only in
    # Test-PrClearancePerformanceOnlyFinding.
    $parts = New-Object 'System.Collections.Generic.List[string]'
    foreach ($name in @('Comment', 'Rule', 'RuleId')) {
        if ($Finding.PSObject.Properties.Name -contains $name) {
            $value = [string]$Finding.$name
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                [void]$parts.Add($value)
            }
        }
    }
    return (($parts -join "`n") -replace '\s+', ' ').Trim()
}

# Narrow law: performance / micro-optimization suggestions with no concrete
# security, exploitation, correctness, or bug risk. Does not classify flavour,
# naming, docs, or other preference — those stay on the agent table after continue.
# Corpus is observed (grow from real product misses — see README); fail closed to
# continue/specialist when risk wording is present or the perf phrasing is novel.
function Test-PrClearancePerformanceOnlyFinding {
    param(
        [Parameter(Mandatory = $true)]
        $Finding
    )
    $text = Get-PrClearanceFindingCommentText -Finding $Finding
    # Category and Title feed $risk only: a Performance label must not be the
    # sole $perf hit for a non-performance Comment body.
    $riskText = $text
    foreach ($labelName in @('Category', 'Title')) {
        if ($Finding.PSObject.Properties.Name -contains $labelName) {
            $label = [string]$Finding.$labelName
            if (-not [string]::IsNullOrWhiteSpace($label)) {
                $riskText = (($riskText, $label) -join ' ').Trim()
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($riskText)) {
        return $false
    }

    # Fail closed: any concrete risk theme keeps the finding on continue.
    # Prefixed forms (insecure/unauth*) and oauth need their own stems.
    $risk = '(?i)\b(insecur|secur(e|ity)|exploit|injection|xss|csrf|unauth\w*|oauth\w*|auth(n|z|enticat\w*|ori[sz]\w*)?\b|secret|credential|password|leak\w*|tokens?\b|token\s*leak|rce|path\s*traversal|ssrf|deserializ|race(\s*cond)?|deadlock|toctou|thread[- ]?saf\w*|concurren\w*|corrupt(ion|ed)?|data\s*loss|incorrect|wrong\s+(result|output|data)|correctness|logic\s*bug|functional\s*bug|null\s*ref|nullreference|unhandled\s*exception|crash|hang|infinite\s*loop|dos\b|denial\s*of\s*service|break(s|ing|age)?\b|broken|regress(ion)?|does\s*not\s*work|fails?\s*to|bug(s|gy|fix)?\b|defect|vulnerab)'
    if ($riskText -match $risk) {
        return $false
    }

    # Observed micro-optimisation corpus (23202-shaped N+1 / batch / hoist, plus
    # common siblings). Trailing (?!\w) so toarray()/tolist() match. Omit bare
    # type names (HashSet/StringBuilder) — naming/flavour stays continue.
    $perf = '(?i)\b(performance|perf\b|micro[- ]?optim\w*|optimis(e|ed|ations?|ing)|optimiz(e|ed|ations?|ing)|hot\s*path|allocat(e|ion|ions)|gc\s*pressure|n\s*\+\s*1|n\+1|round[- ]?trips?|database\s+calls?|db\s+calls?|extra\s+quer(y|ies)|fewer\s+quer(y|ies)|batch(ed|ing)?\s+(the\s+)?(quer(y|ies)|lookup|lookups|fetch|fetches|sql)|hoist(ed|ing)?\s+.{0,40}loop|loop\s+invariant|cache\s+the\s+result|avoid\s+repeated|repeated\s+(lookup|lookups|quer(y|ies)|enumeration)|enumerat(e|ing)\s+twice|toarray\(\)|tolist\(\)|materialis(e|ation)|materializ(e|ation)|linq\s+perf|precompiles?|string\s*concat(enation)?\s+in\s+(a\s+)?loop)(?!\w)'
    return [bool]($text -match $perf)
}

function Get-PrClearancePolicyDecision {
    param(
        [Parameter(Mandatory = $true)]
        $Finding,
        [Parameter(Mandatory = $true)]
        $Register,
        [string[]]$ChangedPaths
    )
    $reasonArgs = @{ Register = $Register; Finding = $Finding }
    if ($PSBoundParameters.ContainsKey('ChangedPaths')) {
        $reasonArgs.ChangedPaths = $ChangedPaths
    }
    $reason = Get-PrClearancePolicyFuseReason @reasonArgs
    if (-not [string]::IsNullOrWhiteSpace($reason)) {
        return [pscustomobject]@{
            action  = 'dismiss'
            reason  = $reason
            already = $false
        }
    }
    # Pathless findings must reach the specialist for locate/scope — never
    # auto-dismiss them as performance-only even when the wording matches.
    $findingPath = [string]$Finding.Path
    if (-not [string]::IsNullOrWhiteSpace($findingPath) -and
        (Test-PrClearancePerformanceOnlyFinding -Finding $Finding)) {
        return [pscustomobject]@{
            action  = 'dismiss'
            reason  = 'Performance-only suggestion with no correctness or security risk — clearance dismisses these by policy.'
            already = $false
        }
    }
    return [pscustomobject]@{
        action  = 'continue'
        reason  = ''
        already = $false
    }
}
