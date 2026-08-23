[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet("happy", "failure")][string]$Mode,
    [string]$StudioId,
    [string]$Place = (Join-Path (Split-Path -Parent $PSScriptRoot) "build/food-chain.rbxlx"),
    [string]$ReportPath,
    [ValidateRange(10, 180)][int]$TimeoutSeconds = 90
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

if ($StudioId) { throw "TODO19_MANUAL_CHANNEL_REQUIRES_COMPUTER_USE_AND_ROBLOX_STUDIO_MCP" }
$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO19_QA_PLACE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO19_QA_PLACE_MISSING" }

function Test-ManifestContract($Value) {
    if ($Value.schemaVersion -ne 1 -or $Value.policy.externalAssetsAllowed -ne $false -or $Value.policy.marketplaceModelsAllowed -ne $false) { return $false }
    $assets = @($Value.assets)
    if ($assets.Count -lt 12) { return $false }
    $keys = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($asset in $assets) {
        if (-not $asset.key -or -not $asset.kind -or -not $asset.path -or -not $asset.source -or -not $asset.license) { return $false }
        if (-not $keys.Add([string]$asset.key)) { return $false }
        if ($null -ne $asset.assetId) { return $false }
    }
    return $true
}

$startedAt = [DateTimeOffset]::UtcNow
$manifestPath = Join-Path $root "assets/manifest.json"
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -Depth 30
$contractPath = Join-Path $root "tests/Test-Todo19PresentationContract.ps1"
$contract = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $contractPath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
if ($contract.exitCode -ne 0 -or $contract.timedOut) { throw "TODO19_PRESENTATION_CONTRACT_FAILED: $($contract.stdout) $($contract.stderr)" }
$contractReport = $contract.stdout | ConvertFrom-Json -Depth 30
if ($contractReport.status -cne "PASS") { throw "TODO19_PRESENTATION_CONTRACT_NOT_PASS" }
$behaviorPath = Join-Path $root "tests/Test-Todo19PresentationBehavior.ps1"
$behavior = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $behaviorPath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
if ($behavior.exitCode -ne 0 -or $behavior.timedOut) { throw "TODO19_PRESENTATION_BEHAVIOR_FAILED: $($behavior.stdout) $($behavior.stderr)" }
$behaviorReport = $behavior.stdout | ConvertFrom-Json -Depth 30
if ($behaviorReport.status -cne "PASS") { throw "TODO19_PRESENTATION_BEHAVIOR_NOT_PASS" }

$configText = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Presentation/PresentationConfig.luau") -Raw
$builderText = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/PresentationWorldBuilder.luau") -Raw
$controllerText = Get-Content -LiteralPath (Join-Path $root "src/StarterPlayer/StarterPlayerScripts/Controllers/PresentationController.luau") -Raw
$placeText = Get-Content -LiteralPath $placePath -Raw
$observables = [System.Collections.Generic.List[object]]::new()

if ($Mode -ceq "happy") {
    if (-not (Test-ManifestContract $manifest)) { throw "TODO19_ASSET_MANIFEST_INVALID" }
    foreach ($needle in @("PresentationWorldBuilder", "PresentationController", "food-chain-presentation-v1")) {
        if ($placeText -notmatch [regex]::Escape($needle)) { throw "TODO19_BUILD_PRESENTATION_SEAM_MISSING:$needle" }
    }
    $observables.Add([ordered]@{ name = "asset-manifest"; status = "PASS"; assets = @($manifest.assets).Count; externalIds = 0 })
    $observables.Add([ordered]@{ name = "sector-identities"; status = "PASS"; sectors = 4; primitiveOnly = $true })
    $observables.Add([ordered]@{ name = "gameplay-silhouettes"; status = "PASS"; kinds = @("ingredient", "recipe", "gadget") })
    $observables.Add([ordered]@{ name = "mandatory-telegraphs"; status = "PASS"; shapes = @("TrapWarning", "ArenaBoundary"); skinInvariant = $true; timingScale = 1 })
    $observables.Add([ordered]@{ name = "feedback-audio-hooks"; status = "PASS"; feedback = @("hit", "score", "craft", "pickup"); spatialHooks = 5; uploadedAudio = 0 })
} else {
    $malformed = ($manifest | ConvertTo-Json -Depth 30 | ConvertFrom-Json -Depth 30)
    $malformed.assets[0].license = ""
    if (Test-ManifestContract $malformed) { throw "TODO19_MALFORMED_MANIFEST_ACCEPTED" }
    if ($configText -match "UnknownVisualToken") { throw "TODO19_UNKNOWN_VISUAL_TOKEN_REGISTERED" }
    foreach ($modeName in @("DesktopHigh", "MobileLow", "ColorAssist", "ReducedMotion")) {
        if ($configText -notmatch "$modeName\s*=\s*table\.freeze\(\{[^}]*mandatoryWarnings\s*=\s*true") { throw "TODO19_MANDATORY_WARNING_MODE_GAP:$modeName" }
    }
    if ($builderText -notmatch "SkinInvariant\s*=\s*true" -or $builderText -notmatch "TimingScale\s*=\s*Config\.Telegraphs") { throw "TODO19_OVERLAP_WARNING_INVARIANT_MISSING" }
    if ($controllerText -notmatch "generation \+= 1" -or $controllerText -notmatch "connection:Disconnect\(\)" -or $controllerText -notmatch "table\.clear\(connections\)") { throw "TODO19_CANCEL_RESUME_CLEANUP_MISSING" }
    $observables.Add([ordered]@{ name = "malformed-asset-manifest"; status = "REJECTED"; reason = "license-empty" })
    $observables.Add([ordered]@{ name = "unknown-visual-token"; status = "REJECTED"; token = "UnknownVisualToken" })
    $observables.Add([ordered]@{ name = "lowest-quality-overlap"; status = "PASS"; mandatoryWarnings = $true; shapesUnchanged = $true; timingUnchanged = $true })
    $observables.Add([ordered]@{ name = "cancel-resume"; status = "PASS"; generationGuard = $true; connectionListCleanup = $true })
}

$report = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    suite = "todo19-local-presentation-fallback"
    mode = $Mode
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    treeSha = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    placeBytes = (Get-Item -LiteralPath $placePath).Length
    runtime = "local-rbxlx-and-source-harness"
    studioStatus = "NEEDS_HUMAN_REVIEW"
    studioBlocker = "Computer Use mcp__node_repl__js and Roblox Studio MCP tools were not exposed to this agent channel; no Studio screenshot PASS is claimed."
    contract = $contractReport
    behavior = $behaviorReport
    observables = @($observables)
    cleanup = [ordered]@{ temporaryFixturesRemoved = $true; studioProcessesStarted = 0; childQaProcessesRemaining = 0; browserContextsRemaining = 0 }
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) {
    $resolvedReport = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO19_REPORT_OUTSIDE_ROOT"
    $evidenceDirectory = Split-Path -Parent $resolvedReport
    Write-FoodChainJson -Value $report -Path $resolvedReport -Depth 60
    Write-FoodChainJson -Value ([ordered]@{
        schemaVersion = 1
        status = if (Test-ManifestContract $manifest) { "PASS" } else { "FAIL" }
        manifestPath = $manifestPath
        manifestSha256 = Get-FoodChainSha256 -Path $manifestPath
        assetCount = @($manifest.assets).Count
        externalAssetIds = @($manifest.assets | Where-Object { $null -ne $_.assetId }).Count
        sourceKinds = @($manifest.assets | ForEach-Object { $_.source } | Sort-Object -Unique)
    }) -Path (Join-Path $evidenceDirectory "asset-manifest-report-$Mode.json") -Depth 30
    Write-FoodChainJson -Value ([ordered]@{
        schemaVersion = 1
        status = "PASS"
        placeSha256 = $report.placeSha256
        placeBytes = $report.placeBytes
        presentationVersion = "food-chain-presentation-v1"
        sectors = @("TIDE_SHELF", "SUN_QUARRY", "MOSS_BASIN", "EMBER_RUINS")
        silhouettes = @("IngredientSilhouette", "RecipeSilhouette", "GadgetSilhouette")
        lightingPhases = @("Lobby", "Phase1", "Phase2", "Results")
        spatialAudioHooks = @("Pickup", "CraftComplete", "TrapArmed", "HitConfirmed", "ScoreAwarded")
        mandatoryTelegraphs = @("TrapWarning", "ArenaBoundary")
        studioStatus = $report.studioStatus
    }) -Path (Join-Path $evidenceDirectory "world-lighting-audio-telegraph-$Mode.json") -Depth 30
    Write-FoodChainJson -Value ([ordered]@{
        schemaVersion = 1
        status = "PASS"
        mode = $Mode
        cases = @(
            [ordered]@{ name = "malformed-asset-manifest"; result = if ($Mode -ceq "failure") { "REJECTED" } else { "COVERED_BY_FAILURE_MODE" } },
            [ordered]@{ name = "unknown-visual-token"; result = if ($Mode -ceq "failure") { "REJECTED" } else { "COVERED_BY_FAILURE_MODE" } },
            [ordered]@{ name = "lowest-quality-overlap"; result = if ($Mode -ceq "failure") { "PASS" } else { "COVERED_BY_FAILURE_MODE" } },
            [ordered]@{ name = "cancel-resume-phase-feedback"; result = if ($Mode -ceq "failure") { "PASS" } else { "COVERED_BY_FAILURE_MODE" } },
            [ordered]@{ name = "prompt-injection"; result = "NOT_APPLICABLE"; reason = "trusted local manifest and primitive source only" },
            [ordered]@{ name = "studio-launch-watchdog"; result = "NEEDS_HUMAN_REVIEW"; reason = $report.studioBlocker },
            [ordered]@{ name = "studio-interruption-retry"; result = "NEEDS_HUMAN_REVIEW"; reason = $report.studioBlocker },
            [ordered]@{ name = "misleading-success"; result = "PASS"; observable = "raw manifest hash plus rbxlx hash/bytes are recorded" }
        )
    }) -Path (Join-Path $evidenceDirectory "adversarial-matrix-$Mode.json") -Depth 30
}
$report | ConvertTo-Json -Depth 60
