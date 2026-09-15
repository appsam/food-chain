Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-Digest([string]$Text) {
    [int64]$digest = 5381
    foreach ($byte in [Text.Encoding]::UTF8.GetBytes($Text)) { $digest = (($digest * 33) + $byte) % 2147483647 }
    return "djb2-{0:x8}" -f $digest
}

function New-StudioReport([string]$Injection) {
    $definitions = @(
        @("server_frame_p95","p95","ms",16.7), @("server_frame_p99","p99","ms",33.3),
        @("fixed_step_backlog","max","ticks",2), @("lua_memory_growth","max","MiB",16),
        @("total_memory_growth","max","MiB",64), @("instance_cleanup","max","instances",2),
        @("remote_inbound_p95","p95","KiB/s/player",8), @("remote_outbound_p95","p95","KiB/s/player",24),
        @("combined_burst","max","KiB/s/player",64), @("ack_50_p95","p95","ms",180),
        @("ack_150_p95","p95","ms",380), @("convergence_150_p99","p99","ms",700)
    )
    $phaseDeadlock = $Injection -ceq "phase_deadlock"
    $metrics = @($definitions | ForEach-Object {
        $name=[string]$_[0]; $limit=[double]$_[3]; $value=$limit/2; $raw=@(1..1800 | ForEach-Object {$value}); $diagnostic=$null
        if ($Injection -ceq $name) { $value=$limit+1; $raw=@(1..1800 | ForEach-Object {$value}); $diagnostic="$name`:THRESHOLD value=$value threshold=$limit" }
        if ($Injection -ceq "nan" -and $name -ceq "server_frame_p95") { $value="NaN"; $diagnostic="$name`:NON_FINITE" }
        if ($Injection -ceq "zero_denominator" -and $name -ceq "server_frame_p95") { $value=$null; $raw=@(); $diagnostic="$name`:ZERO_DENOMINATOR" }
        if ($Injection -ceq "missing_sample" -and $name -ceq "server_frame_p95") { $raw=@($raw | Select-Object -First 1799); $diagnostic="$name`:MISSING_SAMPLE expected=1800 actual=1799" }
        if ($phaseDeadlock) { $raw=@(); $value=$null }
        [ordered]@{name=$name;statistic=$_[1];unit=$_[2];threshold=$limit;value=$value;samples=$raw.Count;minimumSamples=1000;passed=-not $diagnostic;diagnostic=$diagnostic;raw=$raw}
    })
    $remoteCalls = [ordered]@{}
    foreach ($name in @("FoodChainInputIntent","FoodChainRoundIntent","FoodChainCompassRequest","FoodChainTodo9InventoryIntent","FoodChainCraftChoice","FoodChainCraftRequest","FoodChainCraftCancel","FoodChainGadgetClientReady","FoodChainGadgetRequest","FoodChainCombatClientReady","FoodChainCombatScenarioControl","FoodChainCombatMetrics")) { $remoteCalls[$name]=1 }
    $rateKeys=[ordered]@{}; $sequenceKeys=[ordered]@{}
    foreach ($id in 1..12) { $rateKeys[[string]$id]=1; $sequenceKeys[[string]$id]=1 }
    $failures = @()
    if ($phaseDeadlock) { $failures=@("phase_deadlock:PHASE_DEADLOCK") }
    return [ordered]@{
        schemaVersion=3;configuration=[ordered]@{players=12;warmupSeconds=60;minutes=30;launchedClients=1;latencyMs=@(50,150)}
        workload=[ordered]@{interrupted=$Injection -ceq "interrupt_resume";resumedDeterministically=$true;operations=12000}
        witnesses=[ordered]@{handlerCalls=12;backendReads=12;backendUpdates=12;receiptCalls=12;receiptGranted=1}
        legitimateRates=[ordered]@{accepted=12;rejected=0};remoteFuzz=[ordered]@{serverErrors=0;unauthorizedMutations=0}
        transactions=[ordered]@{grants=1;invariantViolations=0;compensationItems=0}
        productionCallbacks=[ordered]@{callbackCount=12;allCallbacksObserved=$true;remoteCalls=$remoteCalls}
        syntheticPrincipals=[ordered]@{ids=@(1..12);distinctIds=12;transactionKeys=@(1..12|ForEach-Object{"tx-$_"});rateKeys=$rateKeys;sequenceKeys=$sequenceKeys}
        metrics=$metrics;failures=$failures;cleanup=[ordered]@{principalsReleased=12;instanceDelta=0;partialAcceptedReports=0}
    }
}

function Write-Result([int]$Id, $Result) {
    [Console]::Out.WriteLine(([ordered]@{jsonrpc="2.0";id=$Id;result=$Result} | ConvertTo-Json -Compress -Depth 100))
    [Console]::Out.Flush()
}

$statePath = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_STATE", "Process")
$commit = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_COMMIT", "Process")
$tree = [Environment]::GetEnvironmentVariable("TODO21_MCP_FIXTURE_TREE", "Process")
while ($null -ne ($line = [Console]::In.ReadLine())) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $request = $line | ConvertFrom-Json -Depth 100
    if ($request.PSObject.Properties.Name -notcontains "id") { continue }
    if ($request.method -ceq "initialize") { Write-Result $request.id ([ordered]@{protocolVersion="2025-06-18";capabilities=[ordered]@{};serverInfo=[ordered]@{name="todo21-fixture";version="1"}}); continue }
    if ($request.method -ceq "tools/list") {
        Write-Result $request.id ([ordered]@{tools=@([ordered]@{name="execute_luau";inputSchema=[ordered]@{type="object";properties=[ordered]@{command=[ordered]@{type="string"};studio_id=[ordered]@{type="string"}}}})})
        continue
    }
    $name = [string]$request.params.name
    if ($name -ceq "list_roblox_studios") { $text=([ordered]@{studios=@([ordered]@{id="fixture-studio";name="food-chain.rbxlx"})}|ConvertTo-Json -Compress) }
    else {
        $code = [string]$request.params.arguments.command
        if ($code.Contains("BUILD_IDENTITY_MISSING")) { $text=([ordered]@{commit=$commit;tree=$tree;clean=$true;project="FoodChain";gameName="food-chain.rbxlx"}|ConvertTo-Json -Compress) }
        elseif ($code.Contains("ExecuteMultiplayerTestAsync")) {
            $injection = [regex]::Match($code, 'todo21:adversarial:happy:7302026:([^:"]*)').Groups[1].Value
            $studio = New-StudioReport $injection
            $raw = [ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=1;testCount=1;results=@([ordered]@{suite="adversarial";test="production-coupled-twelve-principal-load";class="happy";status="PASS";observable=$studio})}
            $encoded = $raw | ConvertTo-Json -Compress -Depth 100
            [IO.File]::WriteAllText($statePath,$encoded,[Text.UTF8Encoding]::new($false))
            $text=([ordered]@{schemaVersion=1;transport="todo21.chunked-json";reportId="fixture-report";totalChunks=1;totalBytes=[Text.Encoding]::UTF8.GetByteCount($encoded);digest=Get-Digest $encoded}|ConvertTo-Json -Compress)
        } elseif ($code.Contains('transport = "todo21.chunk"')) {
            $encoded=[IO.File]::ReadAllText($statePath)
            $text=([ordered]@{schemaVersion=1;transport="todo21.chunk";reportId="fixture-report";index=0;totalChunks=1;totalBytes=[Text.Encoding]::UTF8.GetByteCount($encoded);chunkBytes=[Text.Encoding]::UTF8.GetByteCount($encoded);chunkDigest=Get-Digest $encoded;payload=$encoded}|ConvertTo-Json -Compress -Depth 100)
        } elseif ($code.Contains("TODO21_REPORT_CLEANUP_OK")) {
            $text=([ordered]@{status="TODO21_REPORT_CLEANUP_OK";reportId="fixture-report";removed=$true}|ConvertTo-Json -Compress)
        } else { $text="true" }
    }
    Write-Result $request.id ([ordered]@{content=@([ordered]@{type="text";text=$text});isError=$false})
}
