[CmdletBinding()]
param([string]$Root)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not $Root) {
    $Root = Split-Path -Parent $PSScriptRoot
}
$appRoot = Join-Path $Root "src\StarterGui\App"

function Mask-Match {
    param([System.Text.RegularExpressions.Match]$Match)
    return [regex]::Replace($Match.Value, "[^`r`n]", " ")
}

function Mask-LuauProse {
    param([string]$Source)
    $masked = [regex]::Replace(
        $Source,
        '(?s)--\[(?<equals>=*)\[.*?\]\k<equals>\]',
        { param($match) Mask-Match -Match $match }
    )
    $masked = [regex]::Replace(
        $masked,
        '(?s)\[(?<equals>=*)\[.*?\]\k<equals>\]',
        { param($match) Mask-Match -Match $match }
    )
    $masked = [regex]::Replace(
        $masked,
        '--[^\r\n]*',
        { param($match) Mask-Match -Match $match }
    )
    foreach ($pattern in @('"(?:\\.|[^"\\])*"', "'(?:\\.|[^'\\])*'", '`(?:\\.|[^`\\])*`')) {
        $masked = [regex]::Replace(
            $masked,
            $pattern,
            { param($match) Mask-Match -Match $match }
        )
    }
    return $masked
}

function Normalize-AtomicTypeExpression {
    param([string]$TypeExpression)
    $normalized = $TypeExpression.Trim()
    while ($normalized.Length -ge 2 -and $normalized[0] -eq '(') {
        $depth = 0
        $outerClose = -1
        for ($index = 0; $index -lt $normalized.Length; $index += 1) {
            if ($normalized[$index] -eq '(') { $depth += 1 }
            elseif ($normalized[$index] -eq ')') {
                $depth -= 1
                if ($depth -eq 0) {
                    $outerClose = $index
                    break
                }
            }
        }
        if ($outerClose -ne $normalized.Length - 1) { break }
        $normalized = $normalized.Substring(1, $normalized.Length - 2).Trim()
    }
    return $normalized
}

function Get-AssertedTypeExpression {
    param([string]$Source, [int]$StartIndex)
    $cursor = $StartIndex
    while ($cursor -lt $Source.Length -and [char]::IsWhiteSpace($Source[$cursor])) { $cursor += 1 }
    $targetStart = $cursor
    $targetEnd = $cursor

    if ($cursor -lt $Source.Length -and $Source[$cursor] -eq '(') {
        $depth = 0
        while ($targetEnd -lt $Source.Length) {
            if ($Source[$targetEnd] -eq '(') { $depth += 1 }
            elseif ($Source[$targetEnd] -eq ')') {
                $depth -= 1
                if ($depth -eq 0) {
                    $targetEnd += 1
                    break
                }
            }
            $targetEnd += 1
        }
    } elseif ($cursor -lt $Source.Length -and $Source[$cursor] -eq '{') {
        $targetEnd += 1
    } else {
        $atom = [regex]::Match($Source.Substring($cursor), '^[A-Za-z_][A-Za-z0-9_.]*')
        if ($atom.Success) { $targetEnd += $atom.Length }
        elseif ($targetEnd -lt $Source.Length) { $targetEnd += 1 }
    }

    $targetText = if ($targetEnd -gt $targetStart) { $Source.Substring($targetStart, $targetEnd - $targetStart) } else { "" }
    $suffixIndex = $targetEnd
    while ($suffixIndex -lt $Source.Length -and [char]::IsWhiteSpace($Source[$suffixIndex])) { $suffixIndex += 1 }
    $compoundSuffix = $suffixIndex -lt $Source.Length -and $Source[$suffixIndex] -in @('?', '|', '&')
    $compoundSuffix = $compoundSuffix -or ($suffixIndex -eq $targetEnd -and $suffixIndex -lt $Source.Length -and $Source[$suffixIndex] -eq '<')
    $compoundSuffix = $compoundSuffix -or ($suffixIndex + 1 -lt $Source.Length -and $Source.Substring($suffixIndex, 2) -ceq '->')
    return [ordered]@{
        text = $targetText
        normalized = Normalize-AtomicTypeExpression -TypeExpression $targetText
        compoundSuffix = $compoundSuffix
    }
}

function Find-BroadTypePatterns {
    param([string]$Source, [string]$Path)
    $masked = Mask-LuauProse -Source $Source
    $findings = [System.Collections.Generic.List[object]]::new()
    $rules = @(
        [ordered]@{ class = "literal-any"; pattern = '(?<![A-Za-z0-9_])any(?![A-Za-z0-9_])' },
        [ordered]@{ class = "top-unknown"; pattern = '(?<![A-Za-z0-9_])unknown(?![A-Za-z0-9_])' },
        [ordered]@{
            class = "unknown-value-map"
            pattern = '\{\s*\[\s*(?:string|unknown)\s*\]\s*:\s*unknown\s*\}'
        }
    )
    foreach ($rule in $rules) {
        foreach ($match in [regex]::Matches($masked, $rule.pattern)) {
            $prefix = $masked.Substring(0, $match.Index)
            $line = [regex]::Matches($prefix, "`n").Count + 1
            $lastNewline = $prefix.LastIndexOf("`n")
            $column = if ($lastNewline -lt 0) { $match.Index + 1 } else { $match.Index - $lastNewline }
            $findings.Add([ordered]@{
                path = $Path
                line = $line
                column = $column
                class = $rule.class
            })
        }
    }
    $allowedNarrowingTargets = @("number", "string", "Instance", "ScreenGui")
    foreach ($match in [regex]::Matches($masked, '::')) {
        $target = Get-AssertedTypeExpression -Source $masked -StartIndex ($match.Index + $match.Length)
        if (($allowedNarrowingTargets -ccontains $target.normalized) -and -not $target.compoundSuffix) { continue }

        $prefix = $masked.Substring(0, $match.Index)
        $line = [regex]::Matches($prefix, "`n").Count + 1
        $lastNewline = $prefix.LastIndexOf("`n")
        $column = if ($lastNewline -lt 0) { $match.Index + 1 } else { $match.Index - $lastNewline }
        $findings.Add([ordered]@{
            path = $Path
            line = $line
            column = $column
            class = "whole-object-assertion"
            target = $target.normalized
        })
    }
    return @($findings)
}

$selfTestSource = @'
local localized = "any visible copy"
local localizedUnknown = "unknown map and candidate :: Preview are visible copy"
-- any unknown candidate :: Preview comment
local typed: any = nil
local broad: unknown = nil
local map = candidate :: { [string]: unknown }
return candidate :: Preview
local anything = "identifier boundary"
'@
$selfTestFindings = @(Find-BroadTypePatterns -Source $selfTestSource -Path "self-test.luau")
$selfTestCounts = [ordered]@{}
foreach ($class in @("literal-any", "top-unknown", "unknown-value-map", "whole-object-assertion")) {
    $selfTestCounts[$class] = @($selfTestFindings | Where-Object { $_.class -ceq $class }).Count
}
$wholeAssertionCases = @(
    [ordered]@{ name = "candidate-name"; source = "local typed = candidate :: Preview"; expected = 1 },
    [ordered]@{ name = "preview-name"; source = "local typed = preview :: Preview"; expected = 1 },
    [ordered]@{ name = "arbitrary-name"; source = "local typed = completelyArbitrary :: Preview"; expected = 1 },
    [ordered]@{ name = "spacing"; source = "local typed = value`n    ::`n    Preview"; expected = 1 },
    [ordered]@{ name = "parenthesized-expression"; source = "local typed = ((value)) :: Preview"; expected = 1 },
    [ordered]@{ name = "call-expression"; source = "local typed = makePreview() :: Preview"; expected = 1 },
    [ordered]@{ name = "structural-target"; source = "local typed = value :: { phase: string }"; expected = 1 },
    [ordered]@{ name = "union-allowed-first"; source = "local typed = zetaPayload :: (number | Preview)"; expected = 1 },
    [ordered]@{ name = "union-prohibited-first"; source = "local typed = zetaPayload :: (Preview | number)"; expected = 1 },
    [ordered]@{ name = "union-no-parentheses"; source = "local typed = zetaPayload :: number | Preview"; expected = 1 },
    [ordered]@{ name = "union-after-parenthesized-atom"; source = "local typed = zetaPayload :: (number) | Preview"; expected = 1 },
    [ordered]@{ name = "union-nested-parentheses"; source = "local typed = zetaPayload :: (((number | (Preview))))"; expected = 1 },
    [ordered]@{ name = "intersection-allowed-first"; source = "local typed = zetaPayload :: (number & Preview)"; expected = 1 },
    [ordered]@{ name = "intersection-prohibited-first"; source = "local typed = zetaPayload :: (Preview & number)"; expected = 1 },
    [ordered]@{ name = "intersection-no-parentheses"; source = "local typed = zetaPayload :: number & Preview"; expected = 1 },
    [ordered]@{ name = "optional-allowed-atom"; source = "local typed = zetaPayload :: number?"; expected = 1 },
    [ordered]@{ name = "optional-parenthesized-atom"; source = "local typed = zetaPayload :: ((number))?"; expected = 1 },
    [ordered]@{ name = "optional-object"; source = "local typed = zetaPayload :: Preview?"; expected = 1 },
    [ordered]@{ name = "generic-target"; source = "local typed = zetaPayload :: Array<number>"; expected = 1 },
    [ordered]@{ name = "parenthesized-generic-target"; source = "local typed = zetaPayload :: ((Array<number>))"; expected = 1 },
    [ordered]@{ name = "generic-hidden-object"; source = "local typed = zetaPayload :: number<Preview>"; expected = 1 },
    [ordered]@{ name = "function-target"; source = "local typed = zetaPayload :: (number) -> Preview"; expected = 1 },
    [ordered]@{ name = "parenthesized-function-target"; source = "local typed = zetaPayload :: ((number) -> Preview)"; expected = 1 },
    [ordered]@{ name = "function-object-input"; source = "local typed = zetaPayload :: (Preview) -> number"; expected = 1 },
    [ordered]@{ name = "table-target"; source = "local typed = zetaPayload :: { [string]: number }"; expected = 1 },
    [ordered]@{ name = "parenthesized-table-target"; source = "local typed = zetaPayload :: ({ [string]: number })"; expected = 1 },
    [ordered]@{ name = "screen-gui-narrowing"; source = "local screen = child :: ScreenGui"; expected = 0 },
    [ordered]@{ name = "parenthesized-screen-gui"; source = "local screen = child :: (ScreenGui)"; expected = 0 },
    [ordered]@{ name = "instance-narrowing"; source = "local instance = screen :: Instance"; expected = 0 },
    [ordered]@{ name = "parenthesized-instance"; source = "local instance = screen :: ((Instance))"; expected = 0 },
    [ordered]@{ name = "number-narrowing"; source = "local size = definition[6] :: number"; expected = 0 },
    [ordered]@{ name = "parenthesized-number"; source = "local size = definition[6] :: (number)"; expected = 0 },
    [ordered]@{ name = "nested-parenthesized-number"; source = "local size = definition[6] :: (( number ))"; expected = 0 },
    [ordered]@{ name = "atomic-before-subtraction"; source = "local size = definition[6] :: number - 1"; expected = 0 },
    [ordered]@{ name = "atomic-before-comparison"; source = "local smaller = definition[6] :: number < limit"; expected = 0 },
    [ordered]@{ name = "string-narrowing"; source = "local label = definition[2]::string"; expected = 0 },
    [ordered]@{ name = "parenthesized-string"; source = "local label = definition[2] :: ( string )"; expected = 0 },
    [ordered]@{ name = "comment"; source = "-- preview :: Preview is visible prose"; expected = 0 },
    [ordered]@{ name = "localized-string"; source = 'local localized = "긴 번역 preview :: Preview"'; expected = 0 }
)
$wholeAssertionMatrix = @(
    $wholeAssertionCases | ForEach-Object {
        $caseFindings = @(Find-BroadTypePatterns -Source $_.source -Path "self-test-$($_.name).luau")
        $actual = @($caseFindings | Where-Object { $_.class -ceq "whole-object-assertion" }).Count
        [ordered]@{
            name = $_.name
            expected = $_.expected
            actual = $actual
            passed = $actual -eq $_.expected
        }
    }
)
$wholeAssertionMatrixPassed = @($wholeAssertionMatrix | Where-Object { -not $_.passed }).Count -eq 0
$selfTestPassed = $selfTestCounts["literal-any"] -eq 1 `
    -and $selfTestCounts["top-unknown"] -eq 2 `
    -and $selfTestCounts["unknown-value-map"] -eq 1 `
    -and $selfTestCounts["whole-object-assertion"] -eq 2 `
    -and $wholeAssertionMatrixPassed

$files = @(Get-ChildItem -LiteralPath $appRoot -Recurse -File -Filter "*.luau" | Sort-Object FullName)
$findings = [System.Collections.Generic.List[object]]::new()
foreach ($file in $files) {
    $relative = [System.IO.Path]::GetRelativePath($Root, $file.FullName).Replace('\', '/')
    foreach ($finding in @(Find-BroadTypePatterns -Source (Get-Content -Raw -LiteralPath $file.FullName) -Path $relative)) {
        $findings.Add($finding)
    }
}
$matchingLines = @($findings | ForEach-Object { "$($_.path):$($_.line)" } | Sort-Object -Unique)
$classCounts = [ordered]@{}
foreach ($class in @("literal-any", "top-unknown", "unknown-value-map", "whole-object-assertion")) {
    $classCounts[$class] = @($findings | Where-Object { $_.class -ceq $class }).Count
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($selfTestPassed -and $findings.Count -eq 0) { "PASS" } else { "FAIL" }
    root = $appRoot
    files = $files.Count
    matchCount = $matchingLines.Count
    matchingLineCount = $matchingLines.Count
    tokenCount = @($findings | Where-Object { $_.class -ceq "literal-any" }).Count
    findingCount = $findings.Count
    classCounts = $classCounts
    matches = @($findings)
    selfTest = [ordered]@{
        passed = $selfTestPassed
        expected = [ordered]@{
            literalAny = 1
            topUnknown = 2
            unknownValueMap = 1
            wholeObjectAssertion = 2
        }
        actual = $selfTestCounts
        wholeAssertionMatrix = $wholeAssertionMatrix
        variableNameIndependent = $wholeAssertionMatrixPassed
        completeTypeValidated = $wholeAssertionMatrixPassed
        allowedNarrowingTargets = @("number", "string", "Instance", "ScreenGui")
        localizedProseIgnored = $wholeAssertionMatrixPassed
    }
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
$result | ConvertTo-Json -Depth 10
if ($result.status -cne "PASS") { exit 1 }
