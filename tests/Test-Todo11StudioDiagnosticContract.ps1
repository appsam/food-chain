[CmdletBinding()]
param(
    [string]$Revision = "HEAD",
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$servicePath = "src/ServerScriptService/Services/GadgetService.luau"
$suitePath = "tests/gadgets/GadgetSuite.luau"
$service = if ($Revision -ceq "WORKTREE") {
    Get-Content -LiteralPath (Join-Path $root $servicePath) -Raw
} else {
    (& git -C $root show "${Revision}:$servicePath" 2>$null) -join [Environment]::NewLine
}
$suite = if ($Revision -ceq "WORKTREE") {
    Get-Content -LiteralPath (Join-Path $root $suitePath) -Raw
} else {
    (& git -C $root show "${Revision}:$suitePath" 2>$null) -join [Environment]::NewLine
}
if (-not $service) { throw "TODO11_DIAGNOSTIC_SERVICE_REVISION_MISSING:$Revision" }
if (-not $suite) { throw "TODO11_DIAGNOSTIC_SUITE_REVISION_MISSING:$Revision" }

$requiredService = @(
    'type UserDiagnostic',
    'ready: number',
    'start: number',
    'intent: number',
    'result: number',
    'trigger: number',
    'effect: number',
    'rootPosition: string',
    'targetPosition: string',
    'placedPosition: string',
    'type LifecycleDiagnostic',
    'readyRemoteEvents: number',
    'startRemoteFires: number',
    'requestRemoteEvents: number',
    'resultRemoteFires: number',
    'terminalResultFires: number',
    'GadgetService.getStudioDiagnosticsForStudioTests',
    'readyUserIds = table.clone(runtime.readyUsers)',
    'users = users',
    'lifecycle = table.clone(runtime.lifecycle)'
)
$requiredSuite = @(
    'local function studioDiagnosticError',
    'missingUserIds = missing',
    'studioBoundaryObservable = diagnostics',
    'studioDiagnosticError(expectedMode, "TODO11_SIX_CLIENT_READINESS_TIMEOUT")'
)

$failures = [System.Collections.Generic.List[string]]::new()
foreach ($token in $requiredService) {
    if (-not $service.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO11_DIAGNOSTIC_SERVICE_TOKEN_MISSING:$token")
    }
}
foreach ($token in $requiredSuite) {
    if (-not $suite.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO11_DIAGNOSTIC_SUITE_TOKEN_MISSING:$token")
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    revision = $Revision
    servicePath = $servicePath
    suitePath = $suitePath
    perUserCounters = @("ready", "start", "intent", "result", "trigger", "effect")
    lifecycleCounters = @("readyRemoteEvents", "startRemoteFires", "requestRemoteEvents", "resultRemoteFires", "terminalResultFires")
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO11_DIAGNOSTIC_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
