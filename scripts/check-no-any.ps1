[CmdletBinding()]
param(
    [string]$Root,
    [ValidateSet("app", "todo6")][string]$Scope = "app"
)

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

function Get-NormalizedParenthesizedTokenSpan {
    param($Tokens, $Pairs, [int]$Start, [int]$End)
    while ($Start -lt $End `
        -and $Tokens[$Start].value -ceq '(' `
        -and $Pairs.ContainsKey($Start) `
        -and $Pairs[$Start] -eq $End - 1) {
        $Start += 1
        $End -= 1
    }
    return [ordered]@{ start = $Start; end = $End }
}

function Get-AngleBracketClose {
    param($Tokens, [int]$Start, [int]$End)
    if ($Start -ge $End -or $Tokens[$Start].value -cne '<') { return -1 }
    $depth = 0
    for ($index = $Start; $index -lt $End; $index += 1) {
        if ($Tokens[$index].value -ceq '<') { $depth += 1 }
        elseif ($Tokens[$index].value -ceq '>') {
            $depth -= 1
            if ($depth -eq 0) { return $index }
        }
    }
    return -1
}

function Get-TopLevelTypeOperatorPositions {
    param($Tokens, [int]$Start, [int]$End, [string]$Operator)
    $positions = [System.Collections.Generic.List[int]]::new()
    $roundDepth = 0
    $squareDepth = 0
    $curlyDepth = 0
    $angleDepth = 0
    for ($index = $Start; $index -lt $End; $index += 1) {
        $value = $Tokens[$index].value
        if ($value -ceq '(') { $roundDepth += 1 }
        elseif ($value -ceq ')') { $roundDepth -= 1 }
        elseif ($value -ceq '[') { $squareDepth += 1 }
        elseif ($value -ceq ']') { $squareDepth -= 1 }
        elseif ($value -ceq '{') { $curlyDepth += 1 }
        elseif ($value -ceq '}') { $curlyDepth -= 1 }
        elseif ($value -ceq '<') { $angleDepth += 1 }
        elseif ($value -ceq '>') { $angleDepth -= 1 }
        elseif ($value -ceq $Operator `
            -and $roundDepth -eq 0 `
            -and $squareDepth -eq 0 `
            -and $curlyDepth -eq 0 `
            -and $angleDepth -eq 0) {
            $positions.Add($index)
        }
    }
    return @($positions)
}

function Get-TypeSegments {
    param($Tokens, [int]$Start, [int]$End, [string]$Operator)
    $segments = [System.Collections.Generic.List[object]]::new()
    $segmentStart = $Start
    foreach ($position in @(Get-TopLevelTypeOperatorPositions -Tokens $Tokens -Start $Start -End $End -Operator $Operator)) {
        $segments.Add([ordered]@{ start = $segmentStart; end = $position })
        $segmentStart = $position + 1
    }
    $segments.Add([ordered]@{ start = $segmentStart; end = $End })
    return @($segments)
}

function Get-GenericArgumentSpans {
    param($Tokens, [int]$Open, [int]$Close)
    $arguments = [System.Collections.Generic.List[object]]::new()
    $argumentStart = $Open + 1
    $roundDepth = 0
    $squareDepth = 0
    $curlyDepth = 0
    $angleDepth = 0
    for ($index = $argumentStart; $index -lt $Close; $index += 1) {
        $value = $Tokens[$index].value
        if ($value -ceq '(') { $roundDepth += 1 }
        elseif ($value -ceq ')') { $roundDepth -= 1 }
        elseif ($value -ceq '[') { $squareDepth += 1 }
        elseif ($value -ceq ']') { $squareDepth -= 1 }
        elseif ($value -ceq '{') { $curlyDepth += 1 }
        elseif ($value -ceq '}') { $curlyDepth -= 1 }
        elseif ($value -ceq '<') { $angleDepth += 1 }
        elseif ($value -ceq '>') { $angleDepth -= 1 }
        elseif ($value -ceq ',' `
            -and $roundDepth -eq 0 `
            -and $squareDepth -eq 0 `
            -and $curlyDepth -eq 0 `
            -and $angleDepth -eq 0) {
            $arguments.Add([ordered]@{ start = $argumentStart; end = $index })
            $argumentStart = $index + 1
        }
    }
    if ($argumentStart -lt $Close) {
        $arguments.Add([ordered]@{ start = $argumentStart; end = $Close })
    }
    return @($arguments)
}

function Test-LineLeadingToken {
    param([string]$Source, [int]$Index)
    $lineStart = $Source.LastIndexOf("`n", [Math]::Max(0, $Index - 1)) + 1
    if ($Index -le $lineStart) { return $true }
    return $Source.Substring($lineStart, $Index - $lineStart).Trim().Length -eq 0
}

function Get-TypeAliases {
    param([string]$Source, $Tokens)
    $aliases = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    for ($index = 0; $index + 2 -lt $Tokens.Count; $index += 1) {
        if ($Tokens[$index].value -cne 'type') { continue }
        $nameIndex = $index + 1
        $name = $Tokens[$nameIndex].value
        if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { continue }
        $cursor = $nameIndex + 1
        $parameters = [System.Collections.Generic.List[string]]::new()
        $defaults = @{}
        if ($cursor -lt $Tokens.Count -and $Tokens[$cursor].value -ceq '<') {
            $close = Get-AngleBracketClose -Tokens $Tokens -Start $cursor -End $Tokens.Count
            if ($close -lt 0) { continue }
            foreach ($argument in @(Get-GenericArgumentSpans -Tokens $Tokens -Open $cursor -Close $close)) {
                if ($argument.start -lt $argument.end) {
                    $parameterName = $Tokens[$argument.start].value
                    if ($parameterName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { continue }
                    $parameters.Add($parameterName)
                    for ($defaultIndex = $argument.start + 1; $defaultIndex -lt $argument.end; $defaultIndex += 1) {
                        if ($Tokens[$defaultIndex].value -ceq '=') {
                            $defaults[$parameterName] = [ordered]@{ start = $defaultIndex + 1; end = $argument.end }
                            break
                        }
                    }
                }
            }
            $cursor = $close + 1
        }
        if ($cursor -ge $Tokens.Count -or $Tokens[$cursor].value -cne '=') { continue }
        $bodyStart = $cursor + 1
        $bodyEnd = $Tokens.Count
        for ($candidate = $bodyStart + 1; $candidate -lt $Tokens.Count; $candidate += 1) {
            if ($Tokens[$candidate].value -in @('export', 'type', 'local', 'function', 'return') `
                -and (Test-LineLeadingToken -Source $Source -Index $Tokens[$candidate].index)) {
                $bodyEnd = $candidate
                break
            }
        }
        $aliases[$name] = [ordered]@{
            name = $name
            nameIndex = $nameIndex
            parameters = @($parameters)
            defaults = $defaults
            bodyStart = $bodyStart
            bodyEnd = $bodyEnd
        }
    }
    return $aliases
}

function Get-AliasBindings {
    param($Alias, $Arguments, $Tokens, $Pairs, $Aliases, $OuterBindings)
    $argumentList = @($Arguments)
    if ($argumentList.Count -gt $Alias.parameters.Count) { return $null }
    $aliasBindings = @{}
    for ($index = 0; $index -lt $Alias.parameters.Count; $index += 1) {
        $parameter = $Alias.parameters[$index]
        if ($index -lt $argumentList.Count) {
            $argument = $argumentList[$index]
            $aliasBindings[$parameter] = [ordered]@{
                tokens = $Tokens
                pairs = $Pairs
                start = $argument.start
                end = $argument.end
                aliases = $Aliases
                bindings = $OuterBindings
            }
        } elseif ($Alias.defaults.ContainsKey($parameter)) {
            $default = $Alias.defaults[$parameter]
            $aliasBindings[$parameter] = [ordered]@{
                tokens = $Tokens
                pairs = $Pairs
                start = $default.start
                end = $default.end
                aliases = $Aliases
                bindings = $aliasBindings
            }
        } else {
            return $null
        }
    }
    return [ordered]@{ bindings = $aliasBindings }
}

function Merge-SemanticTypeKinds {
    param([string[]]$Kinds, [ValidateSet('|', '&')][string]$Operator)
    $kindList = @($Kinds)
    if ($Operator -ceq '|') {
        if ($kindList -ccontains 'top') { return 'top' }
        $effective = @($kindList | Where-Object { $_ -cne 'bottom' })
        if ($effective.Count -eq 0) { return 'bottom' }
        if (@($effective | Where-Object { $_ -cne 'string' }).Count -eq 0) { return 'string' }
        return 'other'
    }

    if ($kindList -ccontains 'bottom') { return 'bottom' }
    $effective = @($kindList | Where-Object { $_ -cne 'top' })
    if ($effective.Count -eq 0) { return 'top' }
    if (@($effective | Where-Object { $_ -cne 'string' }).Count -eq 0) { return 'string' }
    return 'other'
}

function Get-SemanticAliasVisitKey {
    param($Tokens, [int]$Start, [int]$End, [string]$Name)
    $tokenIdentity = [System.Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($Tokens)
    return '{0}@{1}:{2}:{3}' -f $Name, $tokenIdentity, $Start, $End
}

function Get-SemanticTypeKind {
    param($Tokens, $Pairs, [int]$Start, [int]$End, $Aliases, $Bindings, $VisitedAliases)
    $span = Get-NormalizedParenthesizedTokenSpan -Tokens $Tokens -Pairs $Pairs -Start $Start -End $End
    $Start = $span.start
    $End = $span.end
    if ($Start -ge $End) { return 'other' }

    if ($Tokens[$End - 1].value -ceq '?') {
        $inner = Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $Start -End ($End - 1) -Aliases $Aliases -Bindings $Bindings -VisitedAliases $VisitedAliases
        return Merge-SemanticTypeKinds -Kinds @($inner, 'other') -Operator '|'
    }
    if (@(Get-TopLevelTypeOperatorPositions -Tokens $Tokens -Start $Start -End $End -Operator '->').Count -gt 0) {
        return 'other'
    }

    foreach ($operator in @('|', '&')) {
        $segments = @(Get-TypeSegments -Tokens $Tokens -Start $Start -End $End -Operator $operator)
        if ($segments.Count -gt 1) {
            $kinds = [System.Collections.Generic.List[string]]::new()
            foreach ($segment in $segments) {
                $kinds.Add((Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $segment.start -End $segment.end -Aliases $Aliases -Bindings $Bindings -VisitedAliases $VisitedAliases))
            }
            return Merge-SemanticTypeKinds -Kinds @($kinds) -Operator $operator
        }
    }

    if ($End - $Start -eq 1) {
        $name = $Tokens[$Start].value
        if ($name -ceq 'unknown') { return 'top' }
        if ($name -ceq 'never') { return 'bottom' }
        if ($name -ceq 'string') { return 'string' }
        if ($null -ne $Bindings -and $Bindings.Contains($name)) {
            $bound = $Bindings[$name]
            return Get-SemanticTypeKind -Tokens $bound.tokens -Pairs $bound.pairs -Start $bound.start -End $bound.end -Aliases $bound.aliases -Bindings $bound.bindings -VisitedAliases $VisitedAliases
        }
        $visitKey = Get-SemanticAliasVisitKey -Tokens $Tokens -Start $Start -End $End -Name $name
        if ($Aliases.ContainsKey($name) -and -not $VisitedAliases.Contains($visitKey)) {
            $alias = $Aliases[$name]
            $bindingResult = Get-AliasBindings -Alias $alias -Arguments @() -Tokens $Tokens -Pairs $Pairs -Aliases $Aliases -OuterBindings $Bindings
            if ($null -ne $bindingResult) {
                $nextVisited = [System.Collections.Generic.HashSet[string]]::new($VisitedAliases)
                $nextVisited.Add($visitKey) | Out-Null
                return Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $alias.bodyStart -End $alias.bodyEnd -Aliases $Aliases -Bindings $bindingResult.bindings -VisitedAliases $nextVisited
            }
        }
        return 'other'
    }

    if ($Tokens[$Start].value -match '^[A-Za-z_][A-Za-z0-9_]*$' -and $Start + 1 -lt $End -and $Tokens[$Start + 1].value -ceq '<') {
        $close = Get-AngleBracketClose -Tokens $Tokens -Start ($Start + 1) -End $End
        $name = $Tokens[$Start].value
        $visitKey = Get-SemanticAliasVisitKey -Tokens $Tokens -Start $Start -End $End -Name $name
        if ($close -eq $End - 1 -and $Aliases.ContainsKey($name) -and -not $VisitedAliases.Contains($visitKey)) {
            $alias = $Aliases[$name]
            $arguments = @(Get-GenericArgumentSpans -Tokens $Tokens -Open ($Start + 1) -Close $close)
            $bindingResult = Get-AliasBindings -Alias $alias -Arguments $arguments -Tokens $Tokens -Pairs $Pairs -Aliases $Aliases -OuterBindings $Bindings
            if ($null -ne $bindingResult) {
                $nextVisited = [System.Collections.Generic.HashSet[string]]::new($VisitedAliases)
                $nextVisited.Add($visitKey) | Out-Null
                return Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $alias.bodyStart -End $alias.bodyEnd -Aliases $Aliases -Bindings $bindingResult.bindings -VisitedAliases $nextVisited
            }
        }
    }
    return 'other'
}

function Test-SemanticallyString {
    param($Tokens, $Pairs, [int]$Start, [int]$End, $Aliases, $Bindings, $VisitedAliases)
    return (Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $Start -End $End -Aliases $Aliases -Bindings $Bindings -VisitedAliases $VisitedAliases) -ceq 'string'
}

function Test-SemanticallyBroadUnknown {
    param($Tokens, $Pairs, [int]$Start, [int]$End, $Aliases, $Bindings, $VisitedAliases)
    return (Get-SemanticTypeKind -Tokens $Tokens -Pairs $Pairs -Start $Start -End $End -Aliases $Aliases -Bindings $Bindings -VisitedAliases $VisitedAliases) -ceq 'top'
}

function Get-StringIndexerValueSpan {
    param($Tokens, $Pairs, $TableRanges, [int]$Index, [int]$Limit)
    if ($Tokens[$Index].value -cne '[' -or -not $Pairs.ContainsKey($Index)) { return $null }
    $closingBracket = $Pairs[$Index]
    $tableRange = @(
        $TableRanges |
            Where-Object { $_.start -lt $Index -and $_.end -gt $closingBracket -and $_.end -le $Limit } |
            Sort-Object { $_.end - $_.start } |
            Select-Object -First 1
    )
    if ($tableRange.Count -ne 1 `
        -or $closingBracket + 1 -ge $Tokens.Count `
        -or $Tokens[$closingBracket + 1].value -cne ':') {
        return $null
    }
    $keySpan = Get-NormalizedParenthesizedTokenSpan -Tokens $Tokens -Pairs $Pairs -Start ($Index + 1) -End $closingBracket

    $valueStart = $closingBracket + 2
    $valueEnd = $tableRange[0].end
    $roundDepth = 0
    $squareDepth = 0
    $curlyDepth = 0
    $angleDepth = 0
    for ($cursor = $valueStart; $cursor -lt $tableRange[0].end; $cursor += 1) {
        $value = $Tokens[$cursor].value
        if ($value -ceq '(') { $roundDepth += 1 }
        elseif ($value -ceq ')') { $roundDepth -= 1 }
        elseif ($value -ceq '[') { $squareDepth += 1 }
        elseif ($value -ceq ']') { $squareDepth -= 1 }
        elseif ($value -ceq '{') { $curlyDepth += 1 }
        elseif ($value -ceq '}') { $curlyDepth -= 1 }
        elseif ($value -ceq '<') { $angleDepth += 1 }
        elseif ($value -ceq '>') { $angleDepth -= 1 }
        elseif ($value -in @(',', ';') `
            -and $roundDepth -eq 0 `
            -and $squareDepth -eq 0 `
            -and $curlyDepth -eq 0 `
            -and $angleDepth -eq 0) {
            $valueEnd = $cursor
            break
        }
    }
    return [ordered]@{ keyStart = $keySpan.start; keyEnd = $keySpan.end; start = $valueStart; end = $valueEnd; closingBracket = $closingBracket }
}

function Test-AliasContainsBroadStringMap {
    param($Alias, $Arguments, $Tokens, $Pairs, $TableRanges, $Aliases, $Bindings, $VisitedAliases)
    if ($VisitedAliases.Contains($Alias.name)) { return $false }
    $bindingResult = Get-AliasBindings -Alias $Alias -Arguments $Arguments -Tokens $Tokens -Pairs $Pairs -Aliases $Aliases -OuterBindings $Bindings
    if ($null -eq $bindingResult) { return $false }
    $aliasBindings = $bindingResult.bindings
    $nextVisited = [System.Collections.Generic.HashSet[string]]::new($VisitedAliases)
    $nextVisited.Add($Alias.name) | Out-Null
    for ($index = $Alias.bodyStart; $index -lt $Alias.bodyEnd; $index += 1) {
        $valueSpan = Get-StringIndexerValueSpan -Tokens $Tokens -Pairs $Pairs -TableRanges $TableRanges -Index $index -Limit $Alias.bodyEnd
        if ($null -ne $valueSpan `
            -and (Test-SemanticallyString -Tokens $Tokens -Pairs $Pairs -Start $valueSpan.keyStart -End $valueSpan.keyEnd -Aliases $Aliases -Bindings $aliasBindings -VisitedAliases $nextVisited) `
            -and (Test-SemanticallyBroadUnknown -Tokens $Tokens -Pairs $Pairs -Start $valueSpan.start -End $valueSpan.end -Aliases $Aliases -Bindings $aliasBindings -VisitedAliases $nextVisited)) {
            return $true
        }
        $name = $Tokens[$index].value
        if ($Aliases.ContainsKey($name) -and $index + 1 -lt $Alias.bodyEnd -and $Tokens[$index + 1].value -ceq '<') {
            $close = Get-AngleBracketClose -Tokens $Tokens -Start ($index + 1) -End $Alias.bodyEnd
            if ($close -gt 0) {
                $nestedArguments = @(Get-GenericArgumentSpans -Tokens $Tokens -Open ($index + 1) -Close $close)
                if (Test-AliasContainsBroadStringMap -Alias $Aliases[$name] -Arguments $nestedArguments -Tokens $Tokens -Pairs $Pairs -TableRanges $TableRanges -Aliases $Aliases -Bindings $aliasBindings -VisitedAliases $nextVisited) {
                    return $true
                }
                $index = $close
            }
        } elseif ($Aliases.ContainsKey($name) `
            -and $Aliases[$name].parameters.Count -gt 0 `
            -and (Test-AliasContainsBroadStringMap -Alias $Aliases[$name] -Arguments @() -Tokens $Tokens -Pairs $Pairs -TableRanges $TableRanges -Aliases $Aliases -Bindings $aliasBindings -VisitedAliases $nextVisited)) {
            return $true
        }
    }
    return $false
}

function Find-BroadUnknownMapOffsets {
    param([string]$Source)
    $tokens = @(
        [regex]::Matches($Source, '[A-Za-z_][A-Za-z0-9_]*|::|->|\.\.\.|[<>{}\[\]():,;|&=?]') | ForEach-Object {
            [ordered]@{ value = $_.Value; index = $_.Index }
        }
    )
    $pairs = [System.Collections.Generic.Dictionary[int, int]]::new()
    $roundStack = [System.Collections.Generic.Stack[int]]::new()
    $squareStack = [System.Collections.Generic.Stack[int]]::new()
    $curlyStack = [System.Collections.Generic.Stack[int]]::new()
    $stacks = @{ '(' = $roundStack; '[' = $squareStack; '{' = $curlyStack }
    $openingFor = @{ ')' = '('; ']' = '['; '}' = '{' }
    for ($index = 0; $index -lt $tokens.Count; $index += 1) {
        $value = $tokens[$index].value
        if ($stacks.ContainsKey($value)) {
            $stacks[$value].Push($index)
        } elseif ($openingFor.ContainsKey($value)) {
            $stack = $stacks[$openingFor[$value]]
            if ($stack.Count -gt 0) {
                $openingIndex = $stack.Pop()
                $pairs[$openingIndex] = $index
                $pairs[$index] = $openingIndex
            }
        }
    }

    $tableRanges = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $tokens.Count; $index += 1) {
        if ($tokens[$index].value -ceq '{' -and $pairs.ContainsKey($index)) {
            $tableRanges.Add([ordered]@{ start = $index; end = $pairs[$index] })
        }
    }

    $aliases = Get-TypeAliases -Source $Source -Tokens $tokens

    $offsets = [System.Collections.Generic.HashSet[int]]::new()
    $emptyBindings = @{}
    for ($index = 0; $index -lt $tokens.Count; $index += 1) {
        $valueSpan = Get-StringIndexerValueSpan -Tokens $tokens -Pairs $pairs -TableRanges $tableRanges -Index $index -Limit $tokens.Count
        if ($null -ne $valueSpan `
            -and (Test-SemanticallyString -Tokens $tokens -Pairs $pairs -Start $valueSpan.keyStart -End $valueSpan.keyEnd -Aliases $aliases -Bindings $emptyBindings -VisitedAliases ([System.Collections.Generic.HashSet[string]]::new())) `
            -and (Test-SemanticallyBroadUnknown -Tokens $tokens -Pairs $pairs -Start $valueSpan.start -End $valueSpan.end -Aliases $aliases -Bindings $emptyBindings -VisitedAliases ([System.Collections.Generic.HashSet[string]]::new()))) {
            $offsets.Add($tokens[$index].index) | Out-Null
            $index = $valueSpan.closingBracket
            continue
        }

        $name = $tokens[$index].value
        if ($aliases.ContainsKey($name) `
            -and $index -ne $aliases[$name].nameIndex `
            -and $index + 1 -lt $tokens.Count `
            -and $tokens[$index + 1].value -ceq '<') {
            $close = Get-AngleBracketClose -Tokens $tokens -Start ($index + 1) -End $tokens.Count
            if ($close -gt 0) {
                $arguments = @(Get-GenericArgumentSpans -Tokens $tokens -Open ($index + 1) -Close $close)
                if (Test-AliasContainsBroadStringMap -Alias $aliases[$name] -Arguments $arguments -Tokens $tokens -Pairs $pairs -TableRanges $tableRanges -Aliases $aliases -Bindings $emptyBindings -VisitedAliases ([System.Collections.Generic.HashSet[string]]::new())) {
                    $offsets.Add($tokens[$index].index) | Out-Null
                }
                $index = $close
            }
        } elseif ($aliases.ContainsKey($name) -and $aliases[$name].parameters.Count -gt 0 -and $index -ne $aliases[$name].nameIndex) {
            if (Test-AliasContainsBroadStringMap -Alias $aliases[$name] -Arguments @() -Tokens $tokens -Pairs $pairs -TableRanges $tableRanges -Aliases $aliases -Bindings $emptyBindings -VisitedAliases ([System.Collections.Generic.HashSet[string]]::new())) {
                $offsets.Add($tokens[$index].index) | Out-Null
            }
        }
    }
    return @($offsets | Sort-Object)
}

function Find-BroadTypePatterns {
    param([string]$Source, [string]$Path, [bool]$RejectTopUnknown = $true)
    $masked = Mask-LuauProse -Source $Source
    $findings = [System.Collections.Generic.List[object]]::new()
    $rules = [System.Collections.Generic.List[object]]::new()
    $rules.Add([ordered]@{ class = "literal-any"; pattern = '(?<![A-Za-z0-9_])any(?![A-Za-z0-9_])' })
    if ($RejectTopUnknown) {
        $rules.Add([ordered]@{ class = "top-unknown"; pattern = '(?<![A-Za-z0-9_])unknown(?![A-Za-z0-9_])' })
    }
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
    foreach ($offset in @(Find-BroadUnknownMapOffsets -Source $masked)) {
        $prefix = $masked.Substring(0, $offset)
        $line = [regex]::Matches($prefix, "`n").Count + 1
        $lastNewline = $prefix.LastIndexOf("`n")
        $column = if ($lastNewline -lt 0) { $offset + 1 } else { $offset - $lastNewline }
        $findings.Add([ordered]@{
            path = $Path
            line = $line
            column = $column
            class = "unknown-value-map"
        })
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
$parenthesizedFuzzCases = @(
    foreach ($depth in 0..24) {
        $keyDepth = $depth % 5
        $valueDepth = $depth + 1
        $keyType = ('(' * $keyDepth) + 'string' + (')' * $keyDepth)
        $valueType = ('(' * $valueDepth) + 'unknown' + (')' * $valueDepth)
        $modifier = if ($depth % 3 -eq 1) { 'read ' } elseif ($depth % 3 -eq 2) { 'write ' } else { '' }
        $body = switch ($depth % 5) {
            0 { "[$keyType]: $valueType" }
            1 { "id: number, $modifier[$keyType]: $valueType" }
            2 { "$modifier[$keyType]: $valueType; id: number" }
            3 { "nested: { label: string, $modifier[$keyType]: $valueType }" }
            4 { "id: number; nested: ({ $modifier[$keyType]: $valueType } & Tagged)" }
        }
        [ordered]@{ name = "fuzz-reject-depth-$depth"; source = "type Fuzz$depth = ({ $body } | nil)"; expected = 1 }
    }
    foreach ($depth in 0..24) {
        $keyType = ('(' * $depth) + 'string' + (')' * $depth)
        $valueType = ('(' * ($depth + 1)) + 'number' + (')' * ($depth + 1))
        [ordered]@{ name = "fuzz-allow-concrete-depth-$depth"; source = "type Concrete$depth = { id: number, [$keyType]: $valueType }"; expected = 0 }
    }
    foreach ($depth in 0..24) {
        $keyExpression = ('(' * $depth) + 'string' + (')' * $depth)
        [ordered]@{ name = "fuzz-allow-runtime-depth-$depth"; source = "local runtime$depth = { [$keyExpression] = unknown }"; expected = 0 }
    }
)
$deepUnknownUnionDepth = 32
$deepUnknownUnion = ('(' * $deepUnknownUnionDepth) + 'nil | unknown' + (')' * $deepUnknownUnionDepth)
$unknownMapCases = @(
    [ordered]@{ name = "canonical"; source = "type Payload = { [string]: unknown }"; expected = 1 },
    [ordered]@{ name = "trailing-comma"; source = "type Payload = { [string]: unknown, }"; expected = 1 },
    [ordered]@{ name = "trailing-semicolon"; source = "type Payload = { [string]: unknown; }"; expected = 1 },
    [ordered]@{ name = "multiline-comma"; source = "type Payload = {`n    [string]: unknown,`n}"; expected = 1 },
    [ordered]@{ name = "multiline-semicolon"; source = "type Payload = {`n    [ string ] : unknown ;`n}"; expected = 1 },
    [ordered]@{ name = "alias-name-and-spacing"; source = "type ArbitraryAliasName={[string]:unknown,}"; expected = 1 },
    [ordered]@{ name = "balanced-outer-parentheses"; source = "type Wrapped = ({ [string]: unknown; })"; expected = 1 },
    [ordered]@{ name = "mixed-exact-field-first"; source = "type Payload = { id: number, [string]: unknown }"; expected = 1 },
    [ordered]@{ name = "mixed-indexer-first"; source = "type Payload = { [string]: unknown, id: number }"; expected = 1 },
    [ordered]@{ name = "mixed-multiline-semicolon"; source = "type Payload = {`n    id: number;`n    [string]: unknown;`n    active: boolean`n}"; expected = 1 },
    [ordered]@{ name = "read-modifier"; source = "type Payload = { id: number, read [string]: unknown }"; expected = 1 },
    [ordered]@{ name = "write-modifier"; source = "type Payload = { write [string]: unknown; id: number }"; expected = 1 },
    [ordered]@{ name = "nested-table"; source = "type Payload = { id: number, metadata: { label: string, [string]: unknown } }"; expected = 1 },
    [ordered]@{ name = "union-wrapped"; source = "type Payload = ({ id: number, [string]: unknown } | nil)"; expected = 1 },
    [ordered]@{ name = "intersection-wrapped"; source = "type Payload = ({ [string]: unknown, id: number } & Tagged)"; expected = 1 },
    [ordered]@{ name = "nested-parentheses"; source = "type Payload = ((({ id: number; [string]: unknown })))"; expected = 1 },
    [ordered]@{ name = "multiple-indexers"; source = "type Payload = { [string]: unknown, nested: { [string]: unknown } }"; expected = 2 },
    [ordered]@{ name = "parenthesized-value"; source = "type Payload = { [string]: (unknown) }"; expected = 1 },
    [ordered]@{ name = "double-parenthesized-value-mixed"; source = "type Payload = { id: number, [string]: ((unknown)) }"; expected = 1 },
    [ordered]@{ name = "parenthesized-key-and-value"; source = "type Payload = { [((string))]: (((unknown))), id: number }"; expected = 1 },
    [ordered]@{ name = "deep-parenthesized-nested"; source = "type Payload = ({ payload: { read [(((string)))]: ((((unknown)))); id: number } } & Tagged) | nil"; expected = 1 },
    [ordered]@{ name = "unknown-union-left"; source = "type Payload = { [string]: unknown | nil, id: number }"; expected = 1 },
    [ordered]@{ name = "unknown-union-right"; source = "type Payload = { id: number, [string]: nil | unknown }"; expected = 1 },
    [ordered]@{ name = "optional-unknown"; source = "type Payload = { [string]: unknown?, id: number }"; expected = 1 },
    [ordered]@{ name = "parenthesized-unknown-union"; source = "type Payload = { id: number, [string]: (((unknown | nil))) }"; expected = 1 },
    [ordered]@{ name = "deep-unknown-union"; source = "type Payload = { read [((string))]: $deepUnknownUnion, id: number }"; expected = 1 },
    [ordered]@{ name = "multiline-unknown-union"; source = "type Payload = {`n    id: number,`n    write [string]: (`n        nil`n        | unknown`n    ),`n}"; expected = 1 },
    [ordered]@{ name = "nested-optional-unknown"; source = "type Payload = { id: number, nested: ({ label: string, [string]: unknown? } & Tagged) }"; expected = 1 },
    [ordered]@{ name = "intersection-constrained-unknown"; source = "type Payload = { [string]: ((unknown | nil) & Tagged), id: number }"; expected = 0 },
    [ordered]@{ name = "multiple-compound-indexers"; source = "type Payload = { [string]: nil | unknown, nested: { write [string]: unknown? } }"; expected = 2 },
    [ordered]@{ name = "exact-string-map"; source = "type Exact = { [string]: string, }"; expected = 0 },
    [ordered]@{ name = "exact-number-map"; source = "type Exact = { [string]: number; }"; expected = 0 },
    [ordered]@{ name = "mixed-exact-map"; source = "type Exact = { id: number, [string]: string }"; expected = 0 },
    [ordered]@{ name = "nested-exact-map"; source = "type Exact = { nested: { [string]: number }, id: number }"; expected = 0 },
    [ordered]@{ name = "parenthesized-concrete-map"; source = "type Exact = { [((string))]: (((number))), id: number }"; expected = 0 },
    [ordered]@{ name = "compound-unknown-value"; source = "type Broad = { [string]: (unknown | number), id: number }"; expected = 1 },
    [ordered]@{ name = "precise-union-value"; source = "type Exact = { [string]: string | number, id: number }"; expected = 0 },
    [ordered]@{ name = "precise-optional-value"; source = "type Exact = { id: number, [string]: number? }"; expected = 0 },
    [ordered]@{ name = "precise-nested-compound"; source = "type Exact = { [string]: ((string | number) & Serializable), id: number }"; expected = 0 },
    [ordered]@{ name = "unknown-identifier-control"; source = "type Exact = { [string]: UnknownPayload, id: number }"; expected = 0 },
    [ordered]@{ name = "runtime-table-expression"; source = "local value = { [string] = unknown, id = 1 }"; expected = 0 },
    [ordered]@{ name = "comment-control"; source = "-- type Payload = { [string]: unknown, }"; expected = 0 },
    [ordered]@{ name = "localized-string-control"; source = 'local localized = "type 번역 = { [string]: unknown; }"'; expected = 0 },
    [ordered]@{ name = "generic-alias-unknown"; source = "type Assoc<T> = { [string]: T }`ntype Broad = Assoc<unknown>"; expected = 1 },
    [ordered]@{ name = "generic-alias-optional-unknown"; source = "type Lookup<T> = { [string]: T }`ntype Broad = Lookup<unknown?>"; expected = 1 },
    [ordered]@{ name = "generic-alias-unknown-union-left"; source = "type Index<T> = { [string]: T }`ntype Broad = Index<unknown | nil>"; expected = 1 },
    [ordered]@{ name = "generic-alias-unknown-union-right"; source = "type Registry<T> = { [string]: T }`ntype Broad = Registry<nil | unknown>"; expected = 1 },
    [ordered]@{ name = "generic-alias-deep-parentheses"; source = "type Directory<T> = { [string]: T }`ntype Broad = Directory<$deepUnknownUnion>"; expected = 1 },
    [ordered]@{ name = "generic-alias-read-modifier"; source = "type ReadLookup<T> = { read [string]: T }`ntype Broad = ReadLookup<unknown>"; expected = 1 },
    [ordered]@{ name = "generic-alias-write-modifier"; source = "type WriteLookup<T> = { write [string]: T }`ntype Broad = WriteLookup<unknown?>"; expected = 1 },
    [ordered]@{ name = "generic-alias-nested"; source = "type BaseMap<T> = { [string]: T }`ntype WrappedMap<T> = BaseMap<T>`ntype Broad = WrappedMap<nil | unknown>"; expected = 1 },
    [ordered]@{ name = "generic-alias-scalar-expansion"; source = "type Identity<T> = T`ntype ValueMap<T> = { [string]: T }`ntype Broad = ValueMap<Identity<unknown>>"; expected = 1 },
    [ordered]@{ name = "structured-record-value"; source = "type Exact = { [string]: { value: unknown } }"; expected = 0 },
    [ordered]@{ name = "structured-generic-container"; source = "type Box<T> = { value: T }`ntype Exact = { [string]: Box<unknown> }"; expected = 0 },
    [ordered]@{ name = "structured-generic-union-container"; source = "type Envelope<T> = { payload: T }`ntype Exact = { [string]: Envelope<nil | unknown> }"; expected = 0 },
    [ordered]@{ name = "structured-tuple-value"; source = "type Exact = { [string]: { unknown } }"; expected = 0 },
    [ordered]@{ name = "structured-function-input"; source = "type Exact = { [string]: (unknown) -> string }"; expected = 0 },
    [ordered]@{ name = "structured-function-output"; source = "type Exact = { [string]: (string) -> unknown }"; expected = 0 },
    [ordered]@{ name = "narrowing-intersection-record"; source = "type Exact = { [string]: unknown & { id: number } }"; expected = 0 },
    [ordered]@{ name = "narrowing-intersection-alias"; source = "type Tagged = { tag: string }`ntype Exact = { [string]: (nil | unknown) & Tagged }"; expected = 0 },
    [ordered]@{ name = "generic-alias-narrowed-argument"; source = "type SafeMap<T> = { [string]: T }`ntype Exact = SafeMap<unknown & { id: number }>"; expected = 0 },
    [ordered]@{ name = "broad-intersection-only"; source = "type Exact = { [string]: unknown & unknown }"; expected = 1 },
    [ordered]@{ name = "lattice-key-string-intersect-top"; source = "type Pair<K, V> = { [K]: V }`ntype Broad = Pair<string & unknown, unknown>"; expected = 1 },
    [ordered]@{ name = "lattice-key-top-intersect-string"; source = "type Pair<K, V> = { [K]: V }`ntype Broad = Pair<unknown & string, unknown>"; expected = 1 },
    [ordered]@{ name = "lattice-key-string-union-bottom"; source = "type Pair<K, V> = { [K]: V }`ntype Broad = Pair<string | never, unknown>"; expected = 1 },
    [ordered]@{ name = "lattice-key-bottom-union-string"; source = "type Pair<K, V> = { [K]: V }`ntype Broad = Pair<never | string, unknown?>"; expected = 1 },
    [ordered]@{ name = "lattice-key-nested-identities"; source = "type Pair<K, V> = { [K]: V }`ntype Broad = Pair<((string & unknown) | never), (unknown & unknown) | never>"; expected = 1 },
    [ordered]@{ name = "lattice-key-alias-chain"; source = "type Top = unknown`ntype Bottom = never`ntype Id<T> = T`ntype AddTop<T> = Id<T> & Top`ntype Pair<K, V> = { read [K]: V }`ntype Broad = Pair<AddTop<Id<string>> | Bottom, Id<unknown | nil>>"; expected = 1 },
    [ordered]@{ name = "lattice-value-string-union-top"; source = "type Broad = { [string]: string | unknown }"; expected = 1 },
    [ordered]@{ name = "lattice-value-top-union-string"; source = "type Broad = { [string]: unknown | string }"; expected = 1 },
    [ordered]@{ name = "lattice-value-top-union-bottom"; source = "type Broad = { [string]: unknown | never }"; expected = 1 },
    [ordered]@{ name = "lattice-value-bottom-union-top"; source = "type Broad = { [string]: never | unknown }"; expected = 1 },
    [ordered]@{ name = "lattice-value-optional-top"; source = "type Broad = { [string]: unknown? }"; expected = 1 },
    [ordered]@{ name = "lattice-value-nested-top"; source = "type Broad = { [string]: ((unknown | string) & unknown) | never }"; expected = 1 },
    [ordered]@{ name = "lattice-key-top-union-string-control"; source = "type Pair<K, V> = { [K]: V }`ntype Exact = Pair<unknown | string, unknown>"; expected = 0 },
    [ordered]@{ name = "lattice-key-string-union-top-control"; source = "type Pair<K, V> = { [K]: V }`ntype Exact = Pair<string | unknown, unknown>"; expected = 0 },
    [ordered]@{ name = "lattice-key-string-intersect-bottom-control"; source = "type Pair<K, V> = { [K]: V }`ntype Exact = Pair<string & never, unknown>"; expected = 0 },
    [ordered]@{ name = "lattice-key-bottom-intersect-string-control"; source = "type Pair<K, V> = { [K]: V }`ntype Exact = Pair<never & string, unknown>"; expected = 0 },
    [ordered]@{ name = "lattice-key-number-intersect-top-control"; source = "type Pair<K, V> = { [K]: V }`ntype Exact = Pair<number & unknown, unknown>"; expected = 0 },
    [ordered]@{ name = "lattice-value-top-intersect-record-control"; source = "type Exact = { [string]: unknown & { tag: string } }"; expected = 0 },
    [ordered]@{ name = "lattice-value-top-intersect-bottom-control"; source = "type Exact = { [string]: unknown & never }"; expected = 0 },
    [ordered]@{ name = "lattice-value-bottom-union-string-control"; source = "type Exact = { [string]: never | string }"; expected = 0 },
    [ordered]@{ name = "lattice-value-generic-structured-control"; source = "type Keep<T> = T & unknown`ntype Exact = { [string]: Keep<{ payload: unknown }> }"; expected = 0 },
    [ordered]@{ name = "lattice-value-nested-constrained-control"; source = "type Tagged = { tag: string }`ntype Exact = { [string]: ((unknown | string) & Tagged) }"; expected = 0 },
    [ordered]@{ name = "generic-key-direct"; source = "type PairMap<Key, Value> = { [Key]: Value }`ntype Broad = PairMap<string, unknown>"; expected = 1 },
    [ordered]@{ name = "generic-key-renamed-reordered"; source = "type PairMap<Value, Index> = { read [Index]: Value }`ntype Broad = PairMap<unknown?, string>"; expected = 1 },
    [ordered]@{ name = "generic-key-multiple-parameters"; source = "type PairMap<Unused, Key, Value> = { marker: Unused, write [Key]: Value }`ntype Broad = PairMap<number, string, nil | unknown>"; expected = 1 },
    [ordered]@{ name = "generic-key-alias-chain"; source = "type Base<A, B> = { [A]: B }`ntype Middle<X, Y> = Base<X, Y>`ntype Outer<K, V> = Middle<K, V>`ntype Broad = Outer<string, unknown | nil>"; expected = 1 },
    [ordered]@{ name = "generic-key-parenthesized"; source = "type PairMap<Key, Value> = { [Key]: Value }`ntype Broad = PairMap<((((string)))), (((unknown?)))>"; expected = 1 },
    [ordered]@{ name = "generic-key-alias-key"; source = "type Identity<T> = T`ntype PairMap<Key, Value> = { [Key]: Value }`ntype Broad = PairMap<Identity<string>, Identity<unknown>>"; expected = 1 },
    [ordered]@{ name = "generic-key-defaults"; source = "type PairMap<Key = string, Value = unknown> = { [Key]: Value }`ntype Broad = PairMap"; expected = 1 },
    [ordered]@{ name = "generic-key-number-control"; source = "type PairMap<Key, Value> = { [Key]: Value }`ntype Exact = PairMap<number, unknown>"; expected = 0 },
    [ordered]@{ name = "generic-key-constrained-control"; source = "type PairMap<Key, Value> = { [Key]: Value }`ntype Exact = PairMap<string & { tag: string }, unknown>"; expected = 0 },
    [ordered]@{ name = "generic-key-structured-control"; source = "type PairMap<Key, Value> = { [Key]: Value }`ntype Exact = PairMap<string, { payload: unknown }>"; expected = 0 },
    [ordered]@{ name = "generic-key-cycle-control"; source = "type Loop<Key, Value> = Loop<Key, Value>`ntype Exact = Loop<string, unknown>"; expected = 0 }
) + @($parenthesizedFuzzCases)
$unknownMapMatrix = @(
    $unknownMapCases | ForEach-Object {
        $case = $_
        $caseFindings = @(Find-BroadTypePatterns -Source $case.source -Path "unknown-map-self-test-$($case.name).luau")
        $actual = @($caseFindings | Where-Object { $_.class -ceq "unknown-value-map" }).Count
        [ordered]@{ name = $case.name; expected = $case.expected; actual = $actual; passed = $actual -eq $case.expected }
    }
)
$unknownMapMatrixPassed = @($unknownMapMatrix | Where-Object { -not $_.passed }).Count -eq 0
$strictPatternCases = @(
    [ordered]@{ name = "literal-any"; source = "local value: any = nil"; class = "literal-any"; expected = 1 },
    [ordered]@{ name = "broad-unknown-map"; source = "local value: { [string]: unknown } = {}"; class = "unknown-value-map"; expected = 1 },
    [ordered]@{ name = "whole-object-assertion"; source = "local value = candidate :: Preview"; class = "whole-object-assertion"; expected = 1 },
    [ordered]@{ name = "instance-narrowing"; source = "local value = candidate :: Instance"; class = "whole-object-assertion"; expected = 0 },
    [ordered]@{ name = "screen-gui-narrowing"; source = "local value = candidate :: ScreenGui"; class = "whole-object-assertion"; expected = 0 },
    [ordered]@{ name = "comment-prose"; source = "-- any unknown candidate :: Preview"; class = "literal-any"; expected = 0 },
    [ordered]@{ name = "localized-prose"; source = 'local value = "긴 번역 any unknown :: Preview"'; class = "literal-any"; expected = 0 }
)
$strictPatternMatrix = @(
    $strictPatternCases | ForEach-Object {
        $case = $_
        $caseFindings = @(Find-BroadTypePatterns -Source $case.source -Path "strict-self-test-$($case.name).luau")
        $actual = @($caseFindings | Where-Object { $_.class -ceq $case.class }).Count
        [ordered]@{ name = $case.name; class = $case.class; expected = $case.expected; actual = $actual; passed = $actual -eq $case.expected }
    }
)
$strictPatternMatrixPassed = @($strictPatternMatrix | Where-Object { -not $_.passed }).Count -eq 0
$selfTestPassed = $selfTestCounts["literal-any"] -eq 1 `
    -and $selfTestCounts["top-unknown"] -eq 2 `
    -and $selfTestCounts["unknown-value-map"] -eq 1 `
    -and $selfTestCounts["whole-object-assertion"] -eq 2 `
    -and $wholeAssertionMatrixPassed `
    -and $unknownMapMatrixPassed `
    -and $strictPatternMatrixPassed

$todo6Paths = @(
    "src\ReplicatedStorage\Shared\Input",
    "src\ReplicatedStorage\Shared\Net\InputIntentContract.luau",
    "src\ServerScriptService\ServerMain.server.luau",
    "src\ServerScriptService\Services\InputService.luau",
    "src\StarterPlayer\StarterPlayerScripts\ClientMain.client.luau",
    "src\StarterPlayer\StarterPlayerScripts\Controllers",
    "tests\input"
)
$files = @(
    if ($Scope -ceq "app") {
        Get-ChildItem -LiteralPath $appRoot -Recurse -File -Filter "*.luau"
    } else {
        foreach ($relativePath in $todo6Paths) {
            $path = Join-Path $Root $relativePath
            if (Test-Path -LiteralPath $path -PathType Container) {
                Get-ChildItem -LiteralPath $path -Recurse -File -Filter "*.luau"
            } elseif (Test-Path -LiteralPath $path -PathType Leaf) {
                Get-Item -LiteralPath $path
            }
        }
    }
)
$files = @($files | Sort-Object FullName -Unique)
$findings = [System.Collections.Generic.List[object]]::new()
foreach ($file in $files) {
    $relative = [System.IO.Path]::GetRelativePath($Root, $file.FullName).Replace('\', '/')
    foreach ($finding in @(Find-BroadTypePatterns -Source (Get-Content -Raw -LiteralPath $file.FullName) -Path $relative -RejectTopUnknown ($Scope -ceq "app"))) {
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
    scope = $Scope
    root = if ($Scope -ceq "app") { $appRoot } else { $Root }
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
        unknownMapMatrix = $unknownMapMatrix
        strictPatternMatrix = $strictPatternMatrix
        variableNameIndependent = $wholeAssertionMatrixPassed
        completeTypeValidated = $wholeAssertionMatrixPassed
        allowedNarrowingTargets = @("number", "string", "Instance", "ScreenGui")
        localizedProseIgnored = $wholeAssertionMatrixPassed
    }
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
$result | ConvertTo-Json -Depth 10
if ($result.status -cne "PASS") { exit 1 }
