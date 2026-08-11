[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$model = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Combat/ActiveAbilityModel.luau") -Raw
$combatModel = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Combat/CombatModel.luau") -Raw
$service = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/ActiveAbilityService.luau") -Raw
$combatService = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/Services/CombatService.luau") -Raw
$suite = Get-Content -LiteralPath (Join-Path $root "tests/active/ActiveSuite.luau") -Raw
$client = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/Todo14ActiveStudioClient.client.luau") -Raw
$project = Get-Content -LiteralPath (Join-Path $root "default.project.json") -Raw
$recipes = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/Recipes.luau") -Raw
$failures = [System.Collections.Generic.List[string]]::new()
foreach ($id in @("Predator","Serpent","Bulwark","Brute","Raptor","Tracker","Turtle","Scavenger","Stalker","Swift")) {
    if ($model -notmatch ('"' + $id + '"')) { $failures.Add("MODEL_ABILITY_MISSING:$id") }
    if ($recipes -notmatch ('recipe\("' + $id + '"')) { $failures.Add("RECIPE_MISSING:$id") }
}
foreach ($marker in @("SHIELD_NOT_GREATER","NO_ELIGIBLE_TARGET","ACTIVE_PHASE_REQUIRED","Pressure","CleanseHerb","SmokeVeil","ticksLeft","cooldowns")) {
    if ($model -notmatch [regex]::Escape($marker)) { $failures.Add("MODEL_RULE_MISSING:$marker") }
}
foreach ($marker in @("InventoryService.getActiveLoadout","handleIntent")) {
    if ($service -notmatch [regex]::Escape($marker)) { $failures.Add("SERVICE_WIRING_MISSING:$marker") }
}
foreach ($marker in @("applyExternalDamage","applyExternalHeal","applyExternalMovement","setActiveStatus")) {
    if ($combatModel -notmatch [regex]::Escape($marker)) { $failures.Add("COMBAT_AUTHORITY_SEAM_MISSING:$marker") }
}
foreach ($marker in @("bindCombatAuthority","stepAuthoritative","syncFromCombat","authoritativeEvents")) {
    if ($service -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_AUTHORITY_BRIDGE_MISSING:$marker") }
}
foreach ($marker in @("newTestHarness","production-bridge-all-ten-authoritative-mutations","CombatModelModule.ActiveStatus","ACTIVE_STATUS_INVALID","COMBAT_ACTIVE_STATUS_INVALID","shield-scalar","poison-string","mark-scalar","cooldown-string","must not crash")) {
    if (($service + $suite + $combatModel) -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_BEHAVIORAL_BRIDGE_MISSING:$marker") }
}
if ($service -match "function ActiveAbilityService\.startForTests" -or $suite -match "ActiveAbilityService\.stop\(\)") { $failures.Add("ACTIVE_TEST_SINGLETON_MUTATION_PRESENT") }
foreach ($marker in @("isolated-harness-teardown-preserves-real-client-production-ingress","client RemoteEvent -> InputService -> CombatService -> ActiveAbilityService -> CombatModel -> Humanoid/root","getTodo14IngressDiagnosticsForStudioTests")) {
    if (($suite + $combatService) -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_PRODUCTION_INGRESS_MISSING:$marker") }
}
foreach ($marker in @("exactTodo14StudioArgs","exactTodo14Args","BootstrapBuildBinding","sourcesClean","commitSha","treeSha")) {
    if (($service + $combatService) -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_EXACT_STUDIO_GATE_MISSING:$marker") }
}
foreach ($marker in @("FoodChainInputIntent",':FireServer("Active1"',"Todo14ActiveIngressClientAck")) {
    if ($client -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_CLIENT_INGRESS_MISSING:$marker") }
}
if ($project -notmatch 'Todo14ActiveStudioClient') { $failures.Add("ACTIVE_CLIENT_PROJECT_MAPPING_MISSING") }
if ($client -match 'targetUserId|damageUnits|cooldownTick') { $failures.Add("ACTIVE_CLIENT_AUTHORITY_PRESENT") }
if ($service -match "RoundService\.observeFixedStep") { $failures.Add("SECOND_FIXED_STEP_COORDINATOR_PRESENT") }
foreach ($marker in @("bulwark-b3-pressure","poison-strict-dominance","scavenger-damage-cancel","all-ten-effects")) {
    if ($suite -notmatch [regex]::Escape($marker)) { $failures.Add("TEST_CASE_MISSING:$marker") }
}
foreach ($marker in @("production-bridge-active-spawn-protection-and-pressure-order","protected Active health","protected Active ledger","protected Active shield","protected Active channel","protected Active mark","protected Active action","post-protection hit ledger once","pressure respects spawn protection","Combat.BasicResetTicks","runPair","maximumPairDamage","documented 40HP threshold")) {
    if ($suite -notmatch [regex]::Escape($marker)) { $failures.Add("ACTIVE_SPAWN_OR_DUEL_COVERAGE_MISSING:$marker") }
}
if ($suite -match 'basicDps\s*=' -or $suite -match 'dominantPairDamage\s*=' -or $suite -match 'maximumBurst\s*=') {
    $failures.Add("ACTIVE_DUEL_ARITHMETIC_COVERAGE_PRESENT")
}
if ($combatModel -notmatch 'canApplyExternalDamage' -or $service -notmatch 'admitDamage') {
    $failures.Add("ACTIVE_EXTERNAL_DAMAGE_SPAWN_PROTECTION_MISSING")
}
$result = [ordered]@{ status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }; abilities = 10; failures = @($failures) }
$result | ConvertTo-Json -Depth 10
if ($failures.Count -gt 0) { exit 1 }
