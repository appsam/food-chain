[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$StudioId,
    [string]$TestArgument = "task23bootstrap-round-6",
    [int]$Players = 6,
    [int]$DeadlineSeconds = 10,
    [Parameter(Mandatory)][string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$runnerPath = Join-Path $root "scripts/run-studio-multiplayer.ps1"
$wrapperPath = Join-Path $root "scripts/Invoke-RobloxMcp.ps1"
$pwsh = Join-Path $PSHOME "pwsh"

function Import-RunnerFunction([string]$Name) {
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($runnerPath, [ref]$tokens, [ref]$errors)
    $functionAst = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $Name }, $true))
    if ($functionAst.Count -ne 1) { throw "TODO23_RUNTIME_FUNCTION_MISSING:$Name" }
    Set-Item -Path "Function:script:$Name" -Value $functionAst[0].Body.GetScriptBlock()
}

function Invoke-McpJson {
    param([string]$Operation, [string]$StudioId, [string]$Code, [int]$TimeoutSeconds = 30, [string]$DataModelType = "Edit")
    $arguments = @("-NoProfile", "-File", $wrapperPath, "-Operation", $Operation, "-StudioId", $StudioId,
        "-DataModelType", $DataModelType, "-TimeoutSeconds", [string]$TimeoutSeconds, "-AllowDirectExecutable")
    if ($Code) { $arguments += @("-Code", $Code) }
    $output = (& $pwsh @arguments 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { throw "TODO23_RUNTIME_MCP_FAILED:$output" }
    return $output | ConvertFrom-Json -Depth 60
}

foreach ($name in @("Convert-EmbeddedJson", "Get-NewTestProcesses", "Get-OwnedStudioTestProcesses", "Wait-TestCleanup", "Remove-StudioAsyncState", "Stop-StudioAsyncTest", "Invoke-StudioAsyncTest")) {
    Import-RunnerFunction $name
}

$script:studioQaRuntime = [ordered]@{processNames=@("RobloxStudio", "RobloxPlayer")}
$script:studioQaPlacePath = Join-Path $root "build/food-chain.rbxlx"
$script:baselineProcessIds = @(Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.ProcessName -in $script:studioQaRuntime.processNames } |
    ForEach-Object Id)
$message = ""
try {
    Invoke-StudioAsyncTest -StudioId $StudioId -LaunchedPlayers $Players -TestArgument $TestArgument `
        -CommandTimeout $DeadlineSeconds -PollIntervalMilliseconds 250 | Out-Null
} catch {
    $message = $_.Exception.Message
}

$newProcesses = @(Get-NewTestProcesses -BaselinePids $script:baselineProcessIds)
$secondsMatch = [regex]::Match($message, '"cancellationSeconds":([0-9.]+)')
$forcedMatch = [regex]::Match($message, '"forcedProcessIds":\[([^\]]+)\]')
$tokenMatch = [regex]::Match($message, 'STUDIO_QA_ASYNC_DEADLINE: token=([0-9a-f]+)')
$tokenExists = $null
if ($tokenMatch.Success) {
    $token = $tokenMatch.Groups[1].Value
    $stateCode = "local h=game:GetService(`"HttpService`"); return h:JSONEncode({exists=game:GetService(`"ServerStorage`"):FindFirstChild(`"FoodChainAsync_$token`")~=nil})"
    $state = Invoke-McpJson -Operation RunCode -StudioId $StudioId -Code $stateCode -TimeoutSeconds 30
    $tokenExists = [bool](Convert-EmbeddedJson -Value $state.payload.parsed).exists
}
$cancellationSeconds = if ($secondsMatch.Success) { [double]$secondsMatch.Groups[1].Value } else { -1 }
$passed = $message.Contains("STUDIO_QA_ASYNC_DEADLINE", [StringComparison]::Ordinal) -and
    $forcedMatch.Success -and $cancellationSeconds -ge 0 -and $cancellationSeconds -le 15 -and
    $newProcesses.Count -eq 0 -and $tokenExists -eq $false
$result = [ordered]@{
    schemaVersion=1; status=if($passed){"PASS"}else{"FAIL"}; scenario="installed Studio long-round bounded cancellation"
    testArgument=$TestArgument; deadlineSeconds=$DeadlineSeconds; cancellationSeconds=$cancellationSeconds
    forcedProcessIds=if($forcedMatch.Success){@($forcedMatch.Groups[1].Value -split ',' | ForEach-Object {[int]$_.Trim()})}else{@()}
    remainingOwnedProcesses=@($newProcesses); tokenExistsAfter=$tokenExists; capturedError=$message
    capturedAt=[DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_RUNTIME_REPORT_OUTSIDE_ROOT") 30
$result | ConvertTo-Json -Depth 30
if (-not $passed) { exit 1 }
