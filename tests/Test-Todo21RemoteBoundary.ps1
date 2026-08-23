[CmdletBinding()]
param([ValidateSet("Red", "Green")][string]$Mode = "Green")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$gadgetPath = "src/ServerScriptService/Services/GadgetService.luau"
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
$requestHandler = $gadget.IndexOf("runtime.remote.OnServerEvent:Connect", [StringComparison]::Ordinal)
$requestAdmission = $gadget.IndexOf("runtime.requestBoundary:admit", $requestHandler, [StringComparison]::Ordinal)
$requestMutation = $gadget.IndexOf('player:SetAttribute("Todo11GadgetReady", true)', $requestHandler, [StringComparison]::Ordinal)
if ($requestHandler -lt 0 -or $requestAdmission -lt $requestHandler -or $requestMutation -lt $requestAdmission) {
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
