[CmdletBinding()]
param(
    [ValidateRange(1, 12)][int]$Players = 12,
    [ValidateRange(0, 300)][int]$WarmupSeconds = 60,
    [ValidateRange(1, 60)][int]$Minutes = 30,
    [string]$Latency = "50,150",
    [string]$Inject = "",
    [string]$StudioId = "",
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
    [Parameter(Mandatory)][string]$ReportPath,
    [ValidateRange(30, 300)][int]$TimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
. (Join-Path $PSScriptRoot "Todo21.AdversarialReport.ps1")
. (Join-Path $PSScriptRoot "Todo21.ReportTransport.ps1")

function Convert-Todo21EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    return Convert-Todo21JsonDocument -Value $Value
}

function Invoke-Todo21Mcp {
    param(
        [Parameter(Mandatory)][ValidateSet("ListStudios", "RunCode")][string]$Operation,
        [string]$SelectedStudioId,
        [string]$Code,
        [int]$CommandTimeout = 30
    )
    $arguments = @(
        "-NoLogo", "-NoProfile", "-NonInteractive", "-File",
        (Join-Path $PSScriptRoot "Invoke-RobloxMcp.ps1"), "-Operation", $Operation,
        "-TimeoutSeconds", [string]$CommandTimeout, "-AllowDirectExecutable"
    )
    if ($SelectedStudioId) { $arguments += @("-StudioId", $SelectedStudioId) }
    if ($Code) { $arguments += @("-Code", $Code) }
    $process = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments $arguments -WorkingDirectory $root -TimeoutSeconds ($CommandTimeout + 5)
    if ($process.timedOut) { throw "ADVERSARIAL_STUDIO_MCP_TIMEOUT:$Operation" }
    if ($process.exitCode -ne 0) { throw "ADVERSARIAL_STUDIO_MCP_FAILED:${Operation}:$($process.stderr.Trim())" }
    $envelope = $process.stdout | ConvertFrom-Json -Depth 100
    if ($envelope.payload.isError) { throw "ADVERSARIAL_STUDIO_MCP_TOOL_ERROR:${Operation}:$($envelope.payload.text)" }
    return Convert-Todo21EmbeddedJson -Value $envelope.payload.parsed
}

function Invoke-Todo21ChunkedReport {
    param(
        [Parameter(Mandatory)][string]$SelectedStudioId,
        [Parameter(Mandatory)][string]$TestArguments,
        [int]$CommandTimeout = 120
    )
    $escapedArguments = $TestArguments.Replace("\", "\\").Replace('"', '\"')
    $prepareCode = @"
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")
local StudioTestService = game:GetService("StudioTestService")
local function digest(text)
    local value = 5381
    for index = 1, #text do
        value = (value * 33 + string.byte(text, index)) % 2147483647
    end
    return string.format("djb2-%08x", value)
end
local result = StudioTestService:ExecuteMultiplayerTestAsync(1, "$escapedArguments")
local encoded = HttpService:JSONEncode(result)
local chunkSize = 16384
local reportId = HttpService:GenerateGUID(false)
local folder = Instance.new("Folder")
folder.Name = "Todo21Report_" .. reportId
folder:SetAttribute("Todo21Transport", true)
folder.Parent = ServerStorage
local totalChunks = math.ceil(#encoded / chunkSize)
for index = 0, totalChunks - 1 do
    local payload = string.sub(encoded, index * chunkSize + 1, math.min(#encoded, (index + 1) * chunkSize))
    local chunk = Instance.new("StringValue")
    chunk.Name = string.format("%06d", index)
    chunk.Value = payload
    chunk.Parent = folder
end
return HttpService:JSONEncode({
    schemaVersion = 1,
    transport = "todo21.chunked-json",
    reportId = reportId,
    totalChunks = totalChunks,
    totalBytes = #encoded,
    digest = digest(encoded),
})
"@
    $manifest = Invoke-Todo21Mcp -Operation RunCode -SelectedStudioId $SelectedStudioId -Code $prepareCode -CommandTimeout $CommandTimeout
    Assert-Todo21ReportManifest -Manifest $manifest
    $reportId = [string]$manifest.reportId
    $escapedReportId = $reportId.Replace("\", "\\").Replace('"', '\"')
    $chunks = [System.Collections.Generic.List[object]]::new()
    try {
        for ($index = 0; $index -lt [int]$manifest.totalChunks; $index++) {
            $chunkCode = @"
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")
local function digest(text)
    local value = 5381
    for byteIndex = 1, #text do
        value = (value * 33 + string.byte(text, byteIndex)) % 2147483647
    end
    return string.format("djb2-%08x", value)
end
local folder = ServerStorage:FindFirstChild("Todo21Report_$escapedReportId")
if folder == nil or folder:GetAttribute("Todo21Transport") ~= true then error("ADVERSARIAL_REPORT_NOT_FOUND") end
local chunk = folder:FindFirstChild(string.format("%06d", $index))
if chunk == nil or not chunk:IsA("StringValue") then error("ADVERSARIAL_REPORT_CHUNK_NOT_FOUND:$index") end
return HttpService:JSONEncode({
    schemaVersion = 1,
    transport = "todo21.chunk",
    reportId = "$escapedReportId",
    index = $index,
    totalChunks = $($manifest.totalChunks),
    totalBytes = $($manifest.totalBytes),
    chunkBytes = #chunk.Value,
    chunkDigest = digest(chunk.Value),
    payload = chunk.Value,
})
"@
            $chunks.Add((Invoke-Todo21Mcp -Operation RunCode -SelectedStudioId $SelectedStudioId -Code $chunkCode -CommandTimeout 30))
        }
        return Join-Todo21ChunkedReport -Manifest $manifest -Chunks @($chunks)
    } finally {
        $cleanupCode = @"
local HttpService = game:GetService("HttpService")
local folder = game:GetService("ServerStorage"):FindFirstChild("Todo21Report_$escapedReportId")
local removed = false
if folder ~= nil and folder:GetAttribute("Todo21Transport") == true then
    folder:Destroy()
    removed = true
end
return HttpService:JSONEncode({ status = "TODO21_REPORT_CLEANUP_OK", reportId = "$escapedReportId", removed = removed })
"@
        $cleanup = Invoke-Todo21Mcp -Operation RunCode -SelectedStudioId $SelectedStudioId -Code $cleanupCode -CommandTimeout 30
        if ($cleanup.status -cne "TODO21_REPORT_CLEANUP_OK" -or $cleanup.removed -ne $true) {
            throw "ADVERSARIAL_REPORT_CLEANUP_FAILED:$reportId"
        }
    }
}

function Get-Percentile {
    param([double[]]$Samples, [double]$Fraction)
    if ($Samples.Count -eq 0) { throw "ADVERSARIAL_ZERO_DENOMINATOR" }
    $sorted = @($Samples | Sort-Object)
    return [double]$sorted[[Math]::Max(0, [Math]::Ceiling($sorted.Count * $Fraction) - 1)]
}

$root = Get-FoodChainRoot
$resolvedReport = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
$reportDirectory = Split-Path -Parent $resolvedReport
New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
trap {
    $preflightFailure = [ordered]@{
        schemaVersion = 2
        status = "FAIL"
        suite = "adversarial"
        metric = if ($Inject) { $Inject } else { "studio_binding" }
        failures = @($_.Exception.Message)
        capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
    }
    Write-FoodChainJson -Value $preflightFailure -Path $resolvedReport -Depth 20
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "ADVERSARIAL_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "ADVERSARIAL_PLACE_MISSING:$placePath" }
if ($Players -ne 12 -or $WarmupSeconds -ne 60 -or $Minutes -ne 30 -or $Latency -cne "50,150") {
    throw "ADVERSARIAL_CANONICAL_CONFIGURATION_REQUIRED:players=12 warmup=60 minutes=30 latency=50,150"
}
$knownInjections = @(
    "", "flood", "backend_outage", "receipt_replay", "server_frame_p95", "server_frame_p99",
    "fixed_step_backlog", "lua_memory_growth", "total_memory_growth", "instance_cleanup",
    "remote_inbound_p95", "remote_outbound_p95", "combined_burst", "ack_50_p95",
    "ack_150_p95", "convergence_150_p99", "nan", "zero_denominator", "missing_sample",
    "phase_deadlock", "interrupt_resume", "raw_parsed_mismatch", "stale_identity",
    "server_error_observation", "unauthorized_mutation_observation"
)
if ($Inject -notin $knownInjections) { throw "ADVERSARIAL_INJECTION_UNKNOWN:$Inject" }

$dirty = @(& git -C $root status --porcelain --untracked-files=all -- src tests scripts default.project.json |
    Where-Object { $_ -and $_ -notmatch '(^|/)\.DS_Store$' })
if ($dirty.Count -gt 0) { throw "ADVERSARIAL_SOURCE_DIRTY:$($dirty -join ',')" }
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$placeSha = Get-FoodChainSha256 -Path $placePath
$placeBytes = (Get-Item -LiteralPath $placePath -Force).Length
if ($placeBytes -le 0) { throw "ADVERSARIAL_PLACE_EMPTY" }

$rawReportPath = Join-Path $reportDirectory "studio-server-raw.json"
$sampleReportPath = Join-Path $reportDirectory "studio-server-samples.json"
$counterReportPath = Join-Path $reportDirectory "studio-server-counters.json"
$bindingReportPath = Join-Path $reportDirectory "studio-binding.json"
$startedAt = [DateTimeOffset]::UtcNow
$studioList = Invoke-Todo21Mcp -Operation ListStudios -CommandTimeout 20
$studios = @($studioList.studios)
if ($studios.Count -eq 0) { throw "ADVERSARIAL_STUDIO_NOT_OPEN" }
if ($StudioId) {
    $selected = @($studios | Where-Object { [string]$_.id -ceq $StudioId })
    if ($selected.Count -ne 1) { throw "ADVERSARIAL_STUDIO_ID_NOT_FOUND:$StudioId" }
} else {
    $named = @($studios | Where-Object {
        [string]$_.name -ceq [IO.Path]::GetFileName($placePath) -or
        [string]$_.name -ceq [IO.Path]::GetFileNameWithoutExtension($placePath)
    })
    if ($named.Count -ne 1) { throw "ADVERSARIAL_STUDIO_BINDING_AMBIGUOUS:matches=$($named.Count)" }
    $StudioId = [string]$named[0].id
}

$identityCode = @"
local HttpService = game:GetService("HttpService")
local module = game:GetService("ReplicatedStorage"):FindFirstChild("BootstrapBuildBinding")
if module == nil or not module:IsA("ModuleScript") then error("BUILD_IDENTITY_MISSING") end
local binding = require(module)
return HttpService:JSONEncode({ commit = binding.commitSha, tree = binding.treeSha, clean = binding.sourcesClean, project = binding.projectName, gameName = game.Name })
"@
$identity = Invoke-Todo21Mcp -Operation RunCode -SelectedStudioId $StudioId -Code $identityCode -CommandTimeout 30
if ($identity.commit -cne $commit -or $identity.tree -cne $tree -or $identity.clean -ne $true -or $identity.project -cne "FoodChain") {
    throw "ADVERSARIAL_STUDIO_IDENTITY_MISMATCH:expected=$commit/$tree actual=$($identity.commit)/$($identity.tree)"
}
$commitForTest = if ($Inject -ceq "stale_identity") { "0000000000000000000000000000000000000000" } else { $commit }
$attestation = "${commitForTest}.${tree}.${placeSha}.${placeBytes}"
$testArgs = "todo21:adversarial:happy:7302026:${Inject}:${commitForTest}:${tree}:${placeSha}:${placeBytes}:${attestation}"
try {
    $rawTestResult = Invoke-Todo21ChunkedReport -SelectedStudioId $StudioId -TestArguments $testArgs -CommandTimeout $TimeoutSeconds
    Write-FoodChainJson -Value $rawTestResult -Path $rawReportPath -Depth 100
    if ($rawTestResult.status -cne "FOOD_CHAIN_TESTS_OK" -or $rawTestResult.failed -ne 0 -or $rawTestResult.passed -ne 1) {
        throw "ADVERSARIAL_STUDIO_SUITE_FAILED:$($rawTestResult | ConvertTo-Json -Depth 20 -Compress)"
    }
    $case = @($rawTestResult.results | Where-Object { $_.test -ceq "production-coupled-twelve-principal-load" })
    if ($case.Count -ne 1 -or $null -eq $case[0].observable) { throw "ADVERSARIAL_STUDIO_RAW_REPORT_MISSING" }
    $studioReport = $case[0].observable
    Assert-Todo21StudioReport -Report $studioReport
    if ($studioReport.configuration.players -ne 12 -or $studioReport.configuration.warmupSeconds -ne 60 -or $studioReport.configuration.minutes -ne 30) {
        throw "ADVERSARIAL_STUDIO_CONFIGURATION_MISMATCH"
    }
    if (@($studioReport.configuration.latencyMs) -join ',' -cne "50,150") { throw "ADVERSARIAL_STUDIO_LATENCY_MISMATCH" }
    foreach ($name in @("handlerCalls", "backendReads", "backendUpdates", "receiptCalls", "receiptGranted")) {
        if ([double]$studioReport.witnesses.$name -le 0) { throw "ADVERSARIAL_PRODUCTION_WITNESS_MISSING:$name" }
    }
    if ([int]$studioReport.productionCallbacks.callbackCount -ne 12 -or $studioReport.productionCallbacks.allCallbacksObserved -ne $true) {
        throw "ADVERSARIAL_PRODUCTION_CALLBACK_SET_INCOMPLETE"
    }
    foreach ($remoteName in @(
        "FoodChainInputIntent", "FoodChainRoundIntent", "FoodChainCompassRequest",
        "FoodChainTodo9InventoryIntent", "FoodChainCraftChoice", "FoodChainCraftRequest",
        "FoodChainCraftCancel", "FoodChainGadgetClientReady", "FoodChainGadgetRequest",
        "FoodChainCombatClientReady", "FoodChainCombatScenarioControl", "FoodChainCombatMetrics"
    )) {
        if ([double]$studioReport.productionCallbacks.remoteCalls.$remoteName -le 0) {
            throw "ADVERSARIAL_PRODUCTION_CALLBACK_MISSING:$remoteName"
        }
    }

    $parsedMetrics = [System.Collections.Generic.List[object]]::new()
    $failures = [System.Collections.Generic.List[string]]::new()
    $rawSeries = [ordered]@{}
    $phaseDeadlock = @($studioReport.failures) -contains "phase_deadlock:PHASE_DEADLOCK"
    foreach ($metric in @($studioReport.metrics)) {
        $samples = @($metric.raw)
        $rawSeries[$metric.name] = $samples
        $computed = $null
        $diagnostic = $null
        $diagnosticProperty = $metric.PSObject.Properties["diagnostic"]
        $semanticDiagnostic = if ($metric -is [Collections.IDictionary]) {
            [string]$metric["diagnostic"]
        } elseif ($null -eq $diagnosticProperty) { "" } else { [string]$diagnosticProperty.Value }
        $valueProperty = $metric.PSObject.Properties["value"]
        $metricValue = if ($metric -is [Collections.IDictionary]) {
            $metric["value"]
        } elseif ($null -eq $valueProperty) { $null } else { $valueProperty.Value }
        if ($samples.Count -lt 1000 -or $samples.Count -ne 1800) {
            if ($phaseDeadlock) {
                $diagnostic = $null
            } elseif ($semanticDiagnostic -ceq "$($metric.name):ZERO_DENOMINATOR" -or $semanticDiagnostic -like "$($metric.name):MISSING_SAMPLE expected=1800 actual=*") {
                $diagnostic = $semanticDiagnostic
            } else {
                $diagnostic = "$($metric.name):SAMPLE_COUNT expected=1800 actual=$($samples.Count)"
            }
        } elseif ($metricValue -is [string] -or $null -eq $metricValue) {
            $diagnostic = "$($metric.name):NON_FINITE_OR_MISSING"
        } else {
            $numericSamples = [double[]]@($samples)
            if ($metric.statistic -ceq "max") { $computed = [double]($numericSamples | Measure-Object -Maximum).Maximum }
            elseif ($metric.statistic -ceq "p99") { $computed = Get-Percentile -Samples $numericSamples -Fraction 0.99 }
            else { $computed = Get-Percentile -Samples $numericSamples -Fraction 0.95 }
            if ($Inject -ceq "raw_parsed_mismatch" -and $metric.name -ceq "server_frame_p95") { $computed += 1 }
            if ([Math]::Abs($computed - [double]$metricValue) -gt 0.000001) { $diagnostic = "$($metric.name):RAW_PARSED_MISMATCH" }
            elseif ($computed -gt [double]$metric.threshold) { $diagnostic = "$($metric.name):THRESHOLD value=$computed threshold=$($metric.threshold)" }
        }
        if ($diagnostic) { $failures.Add($diagnostic) }
        $parsedMetrics.Add([ordered]@{
            name = $metric.name; statistic = $metric.statistic; unit = $metric.unit
            threshold = $metric.threshold; value = $metricValue; recomputed = $computed
            samples = $samples.Count; passed = -not $diagnostic; diagnostic = $diagnostic
        })
    }
    foreach ($failure in @($studioReport.failures)) { if ($failure -and $failure -notin $failures) { $failures.Add([string]$failure) } }
    if ($studioReport.cleanup.principalsReleased -ne 12 -or [Math]::Abs([double]$studioReport.cleanup.instanceDelta) -gt 2) {
        $failures.Add("instance_cleanup:CLEANUP_INCOMPLETE")
    }
    $expectedFailure = $Inject -in @(
        "server_frame_p95", "server_frame_p99", "fixed_step_backlog", "lua_memory_growth",
        "total_memory_growth", "instance_cleanup", "remote_inbound_p95", "remote_outbound_p95",
        "combined_burst", "ack_50_p95", "ack_150_p95", "convergence_150_p99", "nan",
        "zero_denominator", "missing_sample", "phase_deadlock", "raw_parsed_mismatch", "stale_identity"
    )
    $status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    $binding = [ordered]@{
        commit = $commit; tree = $tree; placePath = $placePath; placeSha256 = $placeSha
        placeBytes = $placeBytes; studioId = $StudioId; studioName = $identity.gameName
        embeddedCommit = $identity.commit; embeddedTree = $identity.tree; sourcesClean = $identity.clean
        testArgs = $testArgs
    }
    Write-FoodChainJson -Value $binding -Path $bindingReportPath -Depth 20
    Write-FoodChainJson -Value $rawSeries -Path $sampleReportPath -Depth 100
    Write-FoodChainJson -Value $studioReport.witnesses -Path $counterReportPath -Depth 20
    $report = [ordered]@{
        schemaVersion = 2; status = $status; suite = "adversarial"; binding = $binding
        configuration = $studioReport.configuration; workload = $studioReport.workload; witnesses = $studioReport.witnesses
        legitimateRates = $studioReport.legitimateRates; remoteFuzz = $studioReport.remoteFuzz
        transactions = $studioReport.transactions; metrics = @($parsedMetrics); failures = @($failures)
        cleanup = $studioReport.cleanup
        artifacts = [ordered]@{ rawStudioReport = $rawReportPath; rawSamples = $sampleReportPath; counters = $counterReportPath; binding = $bindingReportPath }
        startedAt = $startedAt.ToString("o"); capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
    }
    Write-FoodChainJson -Value $report -Path $resolvedReport -Depth 100
    $report | ConvertTo-Json -Depth 100
    if ($expectedFailure -or $status -cne "PASS") { exit 1 }
} catch {
    $failure = [ordered]@{
        schemaVersion = 2; status = "FAIL"; suite = "adversarial"; metric = if ($Inject) { $Inject } else { "studio_binding" }
        failures = @($_.Exception.Message); binding = [ordered]@{ commit = $commit; tree = $tree; placePath = $placePath; placeSha256 = $placeSha; placeBytes = $placeBytes; studioId = $StudioId }
        artifacts = [ordered]@{ rawStudioReport = $rawReportPath; rawSamples = $sampleReportPath; counters = $counterReportPath; binding = $bindingReportPath }
        capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
    }
    Write-FoodChainJson -Value $failure -Path $resolvedReport -Depth 100
    [Console]::Error.WriteLine($_.Exception.Message)
    $failure | ConvertTo-Json -Depth 100
    exit 1
}
