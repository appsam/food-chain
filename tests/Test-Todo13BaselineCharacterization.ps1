[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$round = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/RoundService.luau") -Raw
$combat = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Combat/CombatModel.luau") -Raw
$inventory = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Inventory/InventoryModel.luau") -Raw

$checks = @(
    [ordered]@{
        name = "round-fixed-step-observer"
        passed = $round.Contains("local function observeFixedStep") -and $round.Contains("latestFixedTick")
        observable = "round exposes the authoritative fixed-step seam"
    },
    [ordered]@{
        name = "combat-death-handoff"
        passed = $combat.Contains("onScoreHandoff") -and $combat.Contains('addEvent("death"')
        observable = "combat emits one score handoff after batched death resolution"
    },
    [ordered]@{
        name = "combat-absolute-cooldown-snapshot"
        passed = $combat.Contains("dashCooldownTick = player.dashCooldownTick")
        observable = "combat snapshots the absolute dash cooldown deadline"
    },
    [ordered]@{
        name = "inventory-two-active-loadout"
        passed = $inventory.Contains("active = { nil, nil }") -and $inventory.Contains("active = table.clone(player.active)")
        observable = "inventory snapshots the two-slot Active loadout independently of raw items"
    }
)
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    scenario = "todo13-round-combat-inventory-preservation-characterization"
    checks = $checks
    failures = @($failed | ForEach-Object { $_.name })
}
$result | ConvertTo-Json -Depth 10
if ($failed.Count -gt 0) { exit 1 }
