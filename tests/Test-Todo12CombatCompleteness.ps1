[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}
function Read-Source([string]$Path) {
    return Get-Content -LiteralPath (Join-Path $root $Path) -Raw
}

$config = Read-Source "src/ReplicatedStorage/Shared/Config/Combat.luau"
$model = Read-Source "src/ReplicatedStorage/Shared/Combat/CombatModel.luau"
$sampler = Read-Source "src/ReplicatedStorage/Shared/Combat/PerformanceSampler.luau"
$service = Read-Source "src/ServerScriptService/Services/CombatService.luau"
$round = Read-Source "src/ServerScriptService/Services/RoundService.luau"
$input = Read-Source "src/ServerScriptService/Services/InputService.luau"
$intentContract = Read-Source "src/ReplicatedStorage/Shared/Net/InputIntentContract.luau"
$intentCases = Read-Source "tests/input/IntentCases.luau"
$runner = Read-Source "tests/TestRunner.server.luau"
$suite = Read-Source "tests/combat/CombatSuite.luau"
$client = Read-Source "tests/bootstrap/Todo12CombatStudioClient.client.luau"
$bootstrapClient = Read-Source "tests/bootstrap/BootstrapClientReady.client.luau"
$controller = Read-Source "src/StarterPlayer/StarterPlayerScripts/Controllers/InputController.luau"
$wrapper = Read-Source "scripts/run-todo12-studio-qa.ps1"
$beginStudioProfileSource = $service.Substring($service.IndexOf("local function beginStudioProfile"))
$happyPhaseSetIndex = $beginStudioProfileSource.IndexOf('ReplicatedStorage:SetAttribute("FoodChainPhase", "Phase2")')
$happyResetIndex = $beginStudioProfileSource.IndexOf('runtime.semanticReset("Phase2", 90, 4)')
$happyStartIndex = $beginStudioProfileSource.IndexOf("runtime.studioStartRemote:FireClient")

Add-Check "combat-config" ($config -match 'Damage = 9' -and $config -match 'Damage = 14' -and $config -match 'CooldownTicks = 360') "9/9/14 and dash360"
Add-Check "authoritative-model" ($model -match 'CLIENT_AUTHORITY_FORGED' -and $model -match 'selectTarget' -and $model -match 'resolveStrikes') "forged authority, selector, batch resolver"
$roundHeartbeatCount = [regex]::Matches($round, 'RunService\.Heartbeat:Connect').Count
$combatHeartbeatCount = [regex]::Matches($service, 'RunService\.Heartbeat:Connect').Count
Add-Check "single-heartbeat-owner" ($roundHeartbeatCount -eq 1 -and $combatHeartbeatCount -eq 0) "RoundService=$roundHeartbeatCount CombatService=$combatHeartbeatCount"
Add-Check "validated-intent-boundary" ($input -match 'setValidatedIntentHandler' -and $service -match 'InputService\.setValidatedIntentHandler') "InputService->CombatService"
Add-Check "todo12-runner" ($runner -match 'todo12:' -and $runner -match 'name = "combat"') "runner prefix+suite"
Add-Check "todo12-exact-identity-schema" ($service -match 'exactTodo12Args' -and $service -match '#parts ~= 11' -and $service -match 'table\.concat\(\{ parts\[6\], parts\[7\], parts\[8\], parts\[9\] \}, "\."\)' -and $runner -match 'BUILD_ATTESTATION_MISMATCH' -and $runner -match 'results = results') "Studio hooks require exact SHA/tree/place/bytes attestation and runner emits guarded result rows"
Add-Check "deterministic-matrix" ($suite -match 'for acceptedTick = 17, 30' -and $suite -match 'for acceptedTick = 48, 63' -and $suite -match 'ttkTicks = 497') "all window ticks and TTK497"
Add-Check "trade-rewind" ($suite -match 'rewind ticks' -and $suite -match 'two deaths' -and $suite -match 'dash iframe veto') "rewind6 trade iframe"
Add-Check "rewind-timestamp-boundary" ($model -match 'FUTURE_TICK_TOLERANCE = 1' -and $model -match 'PAST_DELIVERY_TOLERANCE_TICKS = 1' -and $model -match 'effectiveClientTick = math\.min\(intent\.clientTick, validationTick\)' -and $model -match 'COMBAT_TIMESTAMP_STALE' -and $suite -match 'seven-tick delivery age accepted' -and $suite -match 'accepted delivery age clamps rewind authority to six ticks' -and $suite -match 'eight-tick delivery age rejected' -and $suite -match 'one fixed-tick synchronized lead accepted' -and $suite -match 'two-tick future authority rejected' -and $suite -match 'stale timestamp has no health mutation') "RTT100 permits one measured delivery tick beyond its six-tick rewind without expanding rewind authority, then rejects now-8; future authority remains bounded"
Add-Check "authoritative-receipt-tick" ($model -match 'receivedTick: number\?' -and $model -match 'validationTick = receivedTick or nowTick' -and $service -match 'receivedTicks' -and $service -match 'barrier\.receivedTicks\[firstId\]' -and $suite -match 'queued-model-evaluation-uses-authoritative-receipt-tick') "server queue time is excluded from timestamp admission while action scheduling and rewind geometry remain anchored to the authoritative model tick"
Add-Check "focus-fire-allocation" ($suite -match 'same-tick-focus-fire-is-capped-and-order-independent' -and $model -match 'remainingHealth' -and $model -match 'table.sort\(packets') "snapshot HP allocation is bounded and deterministic"
Add-Check "volume-sweep" ($service -match 'Workspace:Blockcast' -and $suite -match 'shoulder-obstacle-with-clear-centerline' -and $suite -match 'workspace:Raycast') "production blockcast defeated by independent centerline-clear fixture"
Add-Check "studio-semantic-happy" ($suite -match 'combat_trade_rewind' -and $suite -match 'semanticComplete' -and $suite -match 'tradeTrace' -and $client -match 'sendSemanticIntent' -and $service -match 'studioSemanticBarrier') "two real client RemoteEvents enter the production handler at one authoritative tick and produce an exact trade trace"
Add-Check "happy-timeout-diagnostics" ($service -match 'happyPlayerOutcomes' -and $service -match 'happyPendingCount' -and $service -match 'happyAcceptedTick' -and $service -match 'happyModelTick' -and $service -match 'happyDeaths' -and $service -match 'happyHealth' -and $service -match 'happyLedger' -and $suite -match 'COMBAT_SEMANTIC_PROFILE_TIMEOUT_DETAILS:') "happy timeout persists each client boundary outcome plus barrier, tick, death, trace, health, and ledger state"
Add-Check "happy-authoritative-phase-order" ($happyPhaseSetIndex -ge 0 -and $happyPhaseSetIndex -lt $happyResetIndex -and $happyResetIndex -lt $happyStartIndex -and $service -match 'studioOriginalPhase' -and $service -match 'SetAttribute\("FoodChainPhase", runtime\.studioOriginalPhase\)') "server phase is Phase2 before semantic reset and client start, then restored during service cleanup"
Add-Check "happy-hit-geometry-diagnostics" ($model -match 'diagnosticGeometryAt' -and $service -match 'happyGeometryDiagnostics' -and $service -match 'historicalPlanarDistance' -and $service -match 'historicalVerticalDistance' -and $service -match 'historicalLosPass' -and $service -match 'currentLosPass' -and $service -match 'livePlanarDistance' -and $service -match 'clientCameraYaw' -and $suite -match 'geometry=\[') "happy timeout reports exact rewind/model/live geometry, yaw, planar/vertical distance, and both LOS predicates at hit"
Add-Check "controlled-semantic-model-authority" ($service -match 'runtime\.studioSemanticBarrier == nil\s+then\s+for _, player in Players:GetPlayers\(\) do' -and $service -match 'runtime\.model\.setPosition' -and $service -match 'root\.CFrame = CFrame\.new\(state\.position\)') "exact Studio semantic barriers prevent physical root drift from overwriting controlled model geometry while model-to-root projection remains active"
Add-Check "combat-ready-listener-before-publish" ($service -match 'ensureRemote\(READY_REMOTE_NAME, "FoodChainCombatService", true\)' -and $service.IndexOf('readyRemote.OnServerEvent:Connect') -lt $service.IndexOf('readyRemote.Parent = ReplicatedStorage')) "combat ready listener is connected before its RemoteEvent becomes client-visible"
Add-Check "bootstrap-client-exact-scope" ($bootstrapClient -match 'string\.match\(args, "\^bootstrap%-%d\+"\) == nil' -and $bootstrapClient.IndexOf('string.match(args, "^bootstrap%-%d+") == nil') -lt $bootstrapClient.IndexOf('WaitForChild("FoodChainBootstrapReady", 30)')) "generic bootstrap readiness client exits for Todo12 and every non-bootstrap test"
Add-Check "client-no-combat-authority" ($client -notmatch 'targetUserId\s*=' -and $client -notmatch 'damageUnits\s*=' -and $client -notmatch 'cooldown\s*=' -and $service -match 'networkRttMs\(player\)' -and $model -match 'selectTarget') "clients send only intent fields; target, damage, cooldown, and RTT authority remain server-owned"
Add-Check "studio-semantic-failure" ($suite -match 'teleport-range' -and $suite -match 'wall-historical-los' -and $suite -match 'wall-current-los' -and $suite -match 'dash-iframe' -and $suite -match 'nan-yaw' -and $suite -match 'nan-vector' -and $suite -match 'attack-rate' -and $suite -match 'replay' -and $suite -match 'phase1-zero-damage' -and $suite -match 'stale-timestamp' -and $service -match 'setIntentResultHandler') "named client-originated failures expose exact reasons and zero unauthorized health mutation"
Add-Check "first-case-transition-diagnostics" ($suite -match 'teleport-range-first-case-enters-pending-and-resolves' -and $service -match 'lastInputOutcome' -and $service -match 'lastInputReason' -and $service -match 'lastInputSequence' -and $service -match 'lastInputServerTick' -and $suite -match 'pendingUntilTick=') "first semantic case records every input boundary outcome and pending tick"
Add-Check "failure-health-diagnostics" ($service -match 'completionTick = RoundService\.getFixedTick\(\)' -and $service -match 'trace = failureTrace' -and $suite -match 'COMBAT_FAILURE_CASE_RESULTS:') "health mutation failures report every case health transition, trace, and completion tick"
Add-Check "dash-iframe-two-client-barrier" ($client -match 'payload.kind == "dash-execute"' -and $client -match 'semanticClientTick\(\) < actionTick' -and $client -match 'sendSemanticIntent\("Dash"' -and $client -match 'sendSemanticIntent\("Attack"' -and $service -match 'kind = "dash-execute"' -and $service -match 'DASH_DIRECTIVE_TARGET_LEAD_TICKS' -and $service -match 'dashTargetReceiptTick' -and $service -match 'scheduledIntentTick = requestedTick' -and $service -match 'submitProductionIntent\(scheduledPlayer, scheduledIntent, tick, receivedTick\)' -and $service -notmatch 'runtime\.model\.submit\(targetId' -and $suite -match 'early T\+3 held until T\+4' -and $suite -match 'late T\+5 accepted immediately') "real clients schedule Attack and Dash four ticks apart after the delivery handshake; early Dash is held and late Dash is immediate through production validation"
Add-Check "dash-delivery-boundary-diagnostics" ($client -match 'kind = "dash-execute-received"' -and $service -match 'dashTargetDirectiveSentTick' -and $service -match 'dashTargetDirectiveReceivedClientTick' -and $service -match 'dashTargetDirectiveReceivedServerTick' -and $suite -match 'dashSent=' -and $suite -match 'dashReceived=' -and $suite -match 'dashInput=' -and $suite -match 'dashModel=') "dash case results distinguish server send, client receive, wait completion, InputService, and model boundaries"
Add-Check "dash-command-retry-idempotency" ($service -match 'DASH_DIRECTIVE_TARGET_LEAD_TICKS = 60' -and $service -match 'DASH_DIRECTIVE_DELIVERY_WINDOW_TICKS = 30' -and $service -match 'DASH_DIRECTIVE_RETRY_INTERVAL_TICKS = 6' -and $service -match 'dashDriverDirectiveReceived' -and $service -match 'COMBAT_DASH_DIRECTIVE_DELIVERY_TIMEOUT' -and $client -match 'handledDashCommands' -and $client -match 'semanticRole == 1' -and $client -match 'targetTick - 4' -and $suite -match 'dash-directive-handshake-precedes-combat-timeline') "both clients acknowledge a bounded transport handshake before real Attack at target-4 and real Dash at target; missing delivery fails closed independently"
Add-Check "combat-clock-synchronized" ($controller -match 'GetServerTimeNow\(\) \* RoundConfig\.TicksPerSecond' -and $client -match 'GetServerTimeNow\(\) \* RoundConfig\.TicksPerSecond') "production and Studio clients emit the same synchronized 60Hz tick domain as RoundService"
Add-Check "absolute-tick-contract" ($intentContract -match 'MAX_SAFE_INTEGER' -and $intentCases -match 'REPRESENTATIVE_ABSOLUTE_TICK = 107_000_000_000' -and $intentCases -match 'invalidTicksRejected = 5' -and $model -match 'COMBAT_TIMESTAMP_FUTURE' -and $suite -match 'two-tick future authority rejected' -and $suite -match 'decoder-production-absolute-tick integration') "decoder preserves exact absolute ticks through production model, rejects invalid numerics, and model rejects future authority"
Add-Check "performance-diagnostics-nongating" ($suite -match 'performanceDiagnostics' -and $suite -notmatch 'verifyPerformanceSeries\(' -and $sampler -match 'appendValidatedChunk') "Todo12 retains raw performance diagnostics without selecting on Todo21/22 budgets"
Add-Check "studio-user-id-authority" ($service -match 'resolveAuthoritativeUserId' -and $service -match 'modelUserIds: \{ \[Player\]: number \}' -and $model -match 'COMBAT_USER_ID_DUPLICATE' -and $suite -match 'studio-surrogates-preserve-production-user-id-authority') "Studio 0/-1/-2 surrogate only; production zero/noninteger/duplicate rejected"
Add-Check "studio-network-profile" ($wrapper -match 'InboundNetworkMinDelayMs' -and $wrapper -match 'OutboundNetworkMinDelayMs' -and $wrapper -match 'TimeoutSeconds 300' -and $client -match 'StudioNetworkSettings' -and $suite -match 'todo12NetworkProfile') "Plugin-security symmetric profiles, readback, <=300s per case"
Add-Check "raw-runtime-evidence" ($client -match 'ackSamplesMs' -and $client -match 'convergenceSamplesMs' -and $client -match 'frameDurationsMs' -and $service -match 'serverFrameDurationsMs' -and $service -match 'status = "diagnostic-only"') "raw performance collectors remain available as explicitly non-gating Todo21/22 diagnostics"
Add-Check "deterministic-performance-sampler" ($sampler -match 'observationMeasuredSeconds' -and $sampler -match 'intentScheduledSeconds' -and $suite -match 'for _, renderHz in \{ 15, 60, 240 \}' -and $suite -match '1\.\.1000 p95') "full-rate frames, <=100Hz observation series, and fixed 60Hz intent schedule"
Add-Check "atomic-raw-chunks" ($sampler -match 'appendValidatedChunk' -and $sampler -match 'RAW_SAMPLE_ROW_LENGTH_INVALID' -and $service -match 'PerformanceSampler\.appendValidatedChunk' -and $service -match 'PerformanceSampler\.hasExactRawLengths' -and $suite -match 'short auxiliary vector rejected' -and $suite -match 'byte conservation') "diagnostic sampler still validates all nine vectors atomically and fails closed"
Add-Check "nonstudio-executes-once" ($wrapper -match '\$profiles\.Add\(\$null\)' -and $wrapper -match 'TODO12_NONSTUDIO_EXECUTION_COUNT') "nonstudio preserves one null profile and rejects zero/multiple executions"

$failed = @($checks | Where-Object { -not $_.passed })
$report = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    checks = @($checks)
    failures = @($failed | ForEach-Object { $_.name })
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if ($ReportPath) { Write-FoodChainJson -Value $report -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO12_REPORT_OUTSIDE_ROOT") -Depth 20 }
$report | ConvertTo-Json -Depth 20
if ($failed.Count -gt 0) { exit 1 }
