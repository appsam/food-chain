[CmdletBinding()]
param([ValidateSet("Red", "Green", "AdapterRed", "AdapterGreen")][string]$Mode = "Green")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$gadgetPath = "src/ServerScriptService/Services/GadgetService.luau"
if ($Mode -ceq "AdapterRed") {
    $services = @("RoundService", "SpawnService", "CraftingService", "GadgetService", "CombatService")
    $missing = @($services | Where-Object {
        $source = (& git -C $root show "HEAD:src/ServerScriptService/Services/$_.luau" | Out-String)
        -not $source.Contains("invokeRemoteIngressForStudioTests", [StringComparison]::Ordinal)
    })
    $input = (& git -C $root show "HEAD:src/ServerScriptService/Services/InputService.luau" | Out-String)
    $onlyInputReachable = $input.Contains("newHarness = newHarness", [StringComparison]::Ordinal) -and $missing.Count -eq $services.Count
    [ordered]@{
        schemaVersion = 1
        status = if ($onlyInputReachable) { "RED_CONFIRMED" } else { "RED_NOT_REPRODUCED" }
        scenario = "the Studio suite can directly execute InputService.newHarness but cannot invoke the five other production service callback implementations"
        reachableProductionCallbackServices = @("InputService")
        missingProductionCallbackAdapters = $missing
    } | ConvertTo-Json -Depth 8
    if (-not $onlyInputReachable) { exit 1 }
    exit 0
}
if ($Mode -ceq "AdapterGreen") {
    $expected = [ordered]@{
        InputService = [ordered]@{
            handlers = 1
            remotes = @("FoodChainInputIntent")
            sharedMarkers = @("handleRemoteIngress(player, { ... })", "return handleRemoteIngress(player, tuple)")
        }
        RoundService = [ordered]@{
            handlers = 1
            remotes = @("FoodChainRoundIntent")
            sharedMarkers = @("handleIntentIngress(player, { ... }, nil)", "return runtime.intentIngress(player, payload, observedNow)")
        }
        SpawnService = [ordered]@{
            handlers = 2
            remotes = @("FoodChainCompassRequest", "FoodChainTodo9InventoryIntent")
            sharedMarkers = @("handleCompassIngress(player, { ... })", "handleStudioIntentIngress(player, {", "return runtime.compassIngress(player, payload)", "return runtime.studioIntentIngress(player, payload)")
        }
        CraftingService = [ordered]@{
            handlers = 3
            remotes = @("FoodChainCraftChoice", "FoodChainCraftRequest", "FoodChainCraftCancel")
            sharedMarkers = @("handleChoiceIngress(player, raw)", "handleRequestIngress(player, raw)", "handleCancelIngress(player, {})", "return ingress(player, payload)")
        }
        GadgetService = [ordered]@{
            handlers = 2
            remotes = @("FoodChainGadgetClientReady", "FoodChainGadgetRequest")
            sharedMarkers = @("handleReadyIngress(player, { ... })", "handleRequestIngress(player, raw)", "return ingress(player, payload)")
        }
        CombatService = [ordered]@{
            handlers = 3
            remotes = @("FoodChainCombatClientReady", "FoodChainCombatScenarioControl", "FoodChainCombatMetrics")
            sharedMarkers = @("readyRemote.OnServerEvent:Connect(handleReadyIngress)", "controlRemote.OnServerEvent:Connect(handleControlIngress)", "metricsRemote.OnServerEvent:Connect(handleMetricsIngress)", "ingress(player, payload)")
        }
    }
    $adapterFailures = [Collections.Generic.List[string]]::new()
    $matrix = [Collections.Generic.List[object]]::new()
    foreach ($entry in $expected.GetEnumerator()) {
        $service = [string]$entry.Key
        $expectation = $entry.Value
        $path = Join-Path $root "src/ServerScriptService/Services/$service.luau"
        $source = Get-Content -LiteralPath $path -Raw
        $handlers = ([regex]::Matches($source, "\.OnServerEvent:Connect\(")).Count
        $hasAdapter = $source.Contains("invokeRemoteIngressForStudioTests", [StringComparison]::Ordinal)
        $studioGuarded = $source.Contains("RunService:IsStudio()", [StringComparison]::Ordinal) -and
            $source.Contains('string.sub(rawArgs, 1, 7)', [StringComparison]::Ordinal) -and
            $source.Contains('"todo21:"', [StringComparison]::Ordinal)
        $markersPresent = @($expectation.sharedMarkers | Where-Object {
            -not $source.Contains($_, [StringComparison]::Ordinal)
        }).Count -eq 0
        $remotesPresent = @($expectation.remotes | Where-Object {
            -not $source.Contains($_, [StringComparison]::Ordinal)
        }).Count -eq 0
        $servicePass = $handlers -eq $expectation.handlers -and $hasAdapter -and $studioGuarded -and
            $markersPresent -and $remotesPresent
        if (-not $servicePass) {
            $adapterFailures.Add("UNREACHABLE_CALLBACK:$service handlers=$handlers adapter=$hasAdapter guard=$studioGuarded markers=$markersPresent remotes=$remotesPresent")
        }
        $matrix.Add([ordered]@{
            service = $service
            handlerCount = $handlers
            remoteNames = @($expectation.remotes)
            adapterGuarded = $studioGuarded
            productionAndAdapterShareImplementation = $markersPresent
            reachable = $servicePass
        })
    }
    $totalHandlers = 0
    foreach ($row in $matrix) { $totalHandlers += [int]$row.handlerCount }
    if ($totalHandlers -ne 12) { $adapterFailures.Add("HANDLER_COUNT:$totalHandlers") }
    [ordered]@{
        schemaVersion = 1
        status = if ($adapterFailures.Count -eq 0) { "PASS" } else { "FAIL" }
        scenario = "all 12 production OnServerEvent callback implementations are reachable through Studio-only Todo21 adapters without duplicating admission or downstream authority"
        handlerCount = $totalHandlers
        matrix = @($matrix)
        failures = @($adapterFailures)
    } | ConvertTo-Json -Depth 10
    if ($adapterFailures.Count -gt 0) { exit 1 }
    exit 0
}
if ($Mode -ceq "Red") {
    $baseline = (& git -C $root show "HEAD:$gadgetPath" | Out-String)
    $bypass = -not $baseline.Contains("SecurityBoundary", [StringComparison]::Ordinal) -and
        $baseline.Contains('player:SetAttribute("Todo11GadgetReady", true)', [StringComparison]::Ordinal) -and
        $baseline.Contains("runtime.lifecycle.requestRemoteEvents += 1", [StringComparison]::Ordinal)
    $result = [ordered]@{
        schemaVersion = 1
        status = if ($bypass) { "RED_CONFIRMED" } else { "RED_NOT_REPRODUCED" }
        scenario = "baseline GadgetRequest invokes the production handler and mutates acknowledgement/request counters before any shared admission"
        unauthorizedMutation = $bypass
        baseline = (& git -C $root rev-parse HEAD).Trim()
    }
    $result | ConvertTo-Json -Depth 8
    if (-not $bypass) { exit 1 }
    exit 0
}

$failures = [Collections.Generic.List[string]]::new()
$services = @(
    "InputService", "RoundService", "SpawnService", "CraftingService", "GadgetService", "CombatService"
)
$inventory = [Collections.Generic.List[object]]::new()
foreach ($service in $services) {
    $path = Join-Path $root "src/ServerScriptService/Services/$service.luau"
    $source = Get-Content -LiteralPath $path -Raw
    $handlers = ([regex]::Matches($source, "\.OnServerEvent:Connect\(")).Count
    $admissions = ([regex]::Matches($source, ":admit\(")).Count
    $requiresBoundary = $source.Contains("Shared.Net.SecurityBoundary", [StringComparison]::Ordinal)
    $cleanup = $source.Contains(":resetPlayer(", [StringComparison]::Ordinal) -and
        $source.Contains(":resetAll()", [StringComparison]::Ordinal)
    $noKick = -not $source.Contains(":Kick(", [StringComparison]::Ordinal)
    $wired = $requiresBoundary -and $handlers -gt 0 -and $admissions -eq $handlers -and $cleanup -and $noKick
    $inventory.Add([ordered]@{ service = $service; handlers = $handlers; admissions = $admissions; cleanup = $cleanup; noBlanketKick = $noKick; wired = $wired })
    if (-not $wired) { $failures.Add("UNWIRED:$service handlers=$handlers admissions=$admissions") }
}

$productionIngressFiles = @(Get-ChildItem -LiteralPath (Join-Path $root "src/ServerScriptService") -Recurse -File -Filter "*.luau" |
    Where-Object { (Get-Content -LiteralPath $_.FullName -Raw).Contains("OnServerEvent:Connect", [StringComparison]::Ordinal) } |
    ForEach-Object { $_.BaseName } | Sort-Object -Unique)
if (($productionIngressFiles -join ",") -cne (($services | Sort-Object) -join ",")) {
    $failures.Add("INVENTORY_DRIFT:$($productionIngressFiles -join ',')")
}
$gadget = Get-Content -LiteralPath (Join-Path $root $gadgetPath) -Raw
$requestHandler = $gadget.IndexOf("local function handleRequestIngress", [StringComparison]::Ordinal)
$requestAdmission = $gadget.IndexOf("runtime.requestBoundary:admit", $requestHandler, [StringComparison]::Ordinal)
$requestMutation = $gadget.IndexOf('player:SetAttribute("Todo11GadgetReady", true)', $requestHandler, [StringComparison]::Ordinal)
$requestCallback = $gadget.IndexOf("handleRequestIngress(player, raw)", $requestMutation, [StringComparison]::Ordinal)
if ($requestHandler -lt 0 -or $requestAdmission -lt $requestHandler -or $requestMutation -lt $requestAdmission -or $requestCallback -lt $requestMutation) {
    $failures.Add("GADGET_ADMISSION_ORDER")
}

$luau = (Get-Command luau -ErrorAction Stop).Source
$suite = Join-Path $root "tests/security/SecurityBoundary.spec.luau"
$boundary = Invoke-FoodChainProcess -FileName $luau -Arguments @($suite) -WorkingDirectory $root -TimeoutSeconds 30
if ($boundary.exitCode -ne 0 -or $boundary.timedOut -or -not $boundary.stdout.Contains("TODO21_SECURITY_BOUNDARY_PASS", [StringComparison]::Ordinal)) {
    $failures.Add("BOUNDARY_SUITE")
}
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    scenario = "all in-scope client-to-server handlers are admitted exactly once before service authority"
    productionIngressFiles = $productionIngressFiles
    inventory = @($inventory)
    boundary = [ordered]@{ exitCode = $boundary.exitCode; timedOut = $boundary.timedOut; stdout = $boundary.stdout; stderr = $boundary.stderr }
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 12
if ($failures.Count -gt 0) { exit 1 }
