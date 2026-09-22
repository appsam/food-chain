[CmdletBinding()]
param(
    [ValidateSet("Pin", "Red", "Green")][string]$Phase = "Green",
    [string]$EvidenceDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root "scripts/Project.Common.ps1")
. (Join-Path $root "scripts/Release.Common.ps1")
. (Join-Path $PSScriptRoot "StudioCatalogEvidenceFixture.Common.ps1")
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$commit = (& git -C $root rev-parse HEAD).Trim()
$ownedTemporary = [string]::IsNullOrWhiteSpace($EvidenceDir)
$output = if ($ownedTemporary) { Join-Path $root ".tmp/final-performance-evidence-$PID" } else { [IO.Path]::GetFullPath($EvidenceDir) }
$fixtureRoot = Join-Path $output "validator-only-fixtures"
$checks = [System.Collections.Generic.List[object]]::new()

function Write-Json([object]$Value, [string]$Path) {
    $directory = Split-Path -Parent $Path
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    [IO.File]::WriteAllText($Path, ($Value | ConvertTo-Json -Depth 100), [Text.UTF8Encoding]::new($false))
}

function Invoke-Audit([string]$Metrics, [string]$Manifest = "") {
    $arguments = @("-NoProfile", "-NonInteractive", "-File", (Join-Path $root "scripts/FinalAudit.ps1"), "-Mode", "quality", "-Commit", $commit, "-SourceRoot", $root, "-Metrics", $Metrics)
    if ($Manifest) { $arguments += @("-Manifest", $Manifest) }
    $stdout = Join-Path $output "audit-$([guid]::NewGuid().ToString('N')).stdout.txt"
    $stderr = Join-Path $output "audit-$([guid]::NewGuid().ToString('N')).stderr.txt"
    $process = Start-Process -FilePath $pwsh -ArgumentList $arguments -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    return [ordered]@{ exitCode=$process.ExitCode; stdout=(Get-Content -LiteralPath $stdout -Raw); stderr=(Get-Content -LiteralPath $stderr -Raw) }
}

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable})
}

function New-LegacyMetrics([string]$Over = "") {
    $definitions = @(
        @("server_frame_p95",16.7), @("server_frame_p99",33.3), @("fixed_step_backlog",2),
        @("lua_memory_growth",16), @("total_memory_growth",64), @("instance_cleanup",2),
        @("remote_inbound_p95",8), @("remote_outbound_p95",24), @("combined_burst",64),
        @("ack_50_p95",180), @("ack_150_p95",380), @("convergence_150_p99",700)
    )
    return @($definitions | ForEach-Object {
        $value = [double]$_[1]
        if ([string]$_[0] -ceq $Over) { $value += 1 }
        [ordered]@{name=[string]$_[0];threshold=[double]$_[1];value=$value}
    })
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-MetricDefinitions {
    return @(
        [ordered]@{name="server_frame_p95";statistic="p95";unit="ms";threshold=16.7},
        [ordered]@{name="server_frame_p99";statistic="p99";unit="ms";threshold=33.3},
        [ordered]@{name="fixed_step_backlog";statistic="max";unit="ticks";threshold=2},
        [ordered]@{name="lua_memory_growth";statistic="max";unit="MiB";threshold=16},
        [ordered]@{name="total_memory_growth";statistic="max";unit="MiB";threshold=64},
        [ordered]@{name="instance_cleanup";statistic="max";unit="percent_over_warm_baseline_at_10s";threshold=2},
        [ordered]@{name="remote_inbound_p95";statistic="p95";unit="KiB/s/player";threshold=8},
        [ordered]@{name="remote_outbound_p95";statistic="p95";unit="KiB/s/player";threshold=24},
        [ordered]@{name="combined_burst";statistic="max";unit="KiB/s/player";threshold=64},
        [ordered]@{name="ack_50_p95";statistic="p95";unit="ms";threshold=180},
        [ordered]@{name="ack_150_p95";statistic="p95";unit="ms";threshold=380},
        [ordered]@{name="convergence_150_p99";statistic="p99";unit="ms";threshold=700}
    )
}

function New-MetricReport([string]$Mutation = "") {
    $metrics = @(Get-MetricDefinitions | ForEach-Object {
        $count = if ($Mutation -ceq "short" -and $_.name -ceq "server_frame_p95") { 999 } else { 1800 }
        $value = [double]$_.threshold
        if ($Mutation -ceq "over" -and $_.name -ceq "server_frame_p95") { $value += 1 }
        $raw = @(@(1..$count) | ForEach-Object { $value })
        if ($Mutation -ceq "nonfinite" -and $_.name -ceq "server_frame_p95") { $raw[0] = "NaN" }
        if ($Mutation -ceq "infinity" -and $_.name -ceq "server_frame_p95") { $raw[0] = "Infinity" }
        if ($Mutation -ceq "malformed" -and $_.name -ceq "server_frame_p95") { $raw[0] = "not-a-number" }
        $reported = if ($Mutation -ceq "misleading" -and $_.name -ceq "server_frame_p95") { $value - 1 } else { $value }
        [ordered]@{name=$_.name;statistic=$_.statistic;unit=$_.unit;threshold=$_.threshold;value=$reported;samples=$count;minimumSamples=1000;passed=$true;diagnostic=$null;raw=$raw}
    })
    return [ordered]@{
        fixturePurpose="validator-only; never candidate QA";schemaVersion=3;status="PASS";injection=""
        configuration=[ordered]@{players=12;launchedClients=1;warmupSeconds=60;minutes=30;latencyMs=@(50,150)}
        workload=[ordered]@{simulatedSeconds=1860;postWarmupSeconds=1800;interrupted=$false;resumedDeterministically=$false;discardedPartialReports=0}
        metrics=$metrics;failures=@();cleanup=[ordered]@{principalsReleased=12;instanceDelta=0;partialAcceptedReports=0}
    }
}

function New-RawRows([object]$PerformanceReport) {
    return @(
        [ordered]@{suite="gadget-transactions";test="gadget";class="happy";status="PASS"},
        [ordered]@{suite="crafting";test="recipe";class="happy";status="PASS"},
        [ordered]@{suite="ability_pipeline";test="ability";class="happy";status="PASS"},
        [ordered]@{suite="match";test="utilities";class="happy";status="PASS"},
        [ordered]@{suite="combat";test="combat-trade-rewind-current-veto-and-ledger-expiry";class="happy";status="PASS"},
        [ordered]@{suite="match";test="transition-atomic";class="happy";status="PASS"},
        [ordered]@{suite="match";test="spawn_fallback";class="happy";status="PASS"},
        [ordered]@{suite="match";test="score_ledger";class="happy";status="PASS"},
        [ordered]@{suite="persistence";test="save";class="happy";status="PASS"},
        [ordered]@{suite="receipts";test="receipt";class="happy";status="PASS"},
        [ordered]@{suite="match";test="reconnect";class="happy";status="PASS"},
        [ordered]@{suite="match";test="late-join";class="happy";status="PASS"},
        [ordered]@{suite="match";test="localization";class="happy";status="PASS"},
        [ordered]@{suite="match";test="accessibility";class="happy";status="PASS"},
        [ordered]@{suite="match";test="performance-budget";class="happy";status="PASS"},
        [ordered]@{suite="adversarial";test="critical-injection";class="failure";status="PASS"},
        [ordered]@{suite="adversarial";test="production-coupled-twelve-principal-load";class="happy";status="PASS";observable=$PerformanceReport}
    )
}

function New-BoundRuntimeFixture([string]$Name) {
    $directory = Join-Path $fixtureRoot $Name
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    $placeSha = "a" * 64
    $performance = New-MetricReport
    $rows = New-RawRows $performance
    $witnesses = [System.Collections.Generic.List[object]]::new()
    $children = [System.Collections.Generic.List[object]]::new()
    $allRows = [System.Collections.Generic.List[object]]::new()
    foreach ($device in @("desktop","gamepad","phone","tablet")) {
        foreach ($latency in @(50,150)) {
            $result = [ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$rows.Count;testCount=$rows.Count;device=$device;latencyMs=$latency;runtimeWitnessed=$true;results=$rows}
            foreach ($row in $rows) { $allRows.Add($row) }
            $childPath = Join-Path $directory "studio-catalog-raw-$device-$latency.json"
            Write-Json ([ordered]@{schemaVersion=1;status="PASS";kind="raw-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$placeSha;device=$device;latencyMs=$latency;runtimeWitnessed=$true;rawCatalog=$result}) $childPath
            $witnesses.Add([ordered]@{device=$device;latencyMs=$latency;status="PASS";runtimeWitnessed=$true;deviceProfile=[ordered]@{source="StudioDeviceSimulatorService";readbackMatched=$true};networkProfile=[ordered]@{source="StudioNetworkSettings";readbackMatched=$true};artifact=$childPath;result=$result})
            $children.Add([ordered]@{kind="raw-catalog";device=$device;latencyMs=$latency;path=$childPath})
        }
    }
    $cases = @(
        [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeSha;case="full-round-6";expectedPlayers=6;processSeconds=1;result=[ordered]@{projectErrors=0}},
        [ordered]@{schemaVersion=1;status="PASS";kind="studio-case";rcSha=$commit;treeSha=$tree;placeSha256=$placeSha;case="full-round-8";expectedPlayers=8;processSeconds=1;result=[ordered]@{projectErrors=0}}
    )
    foreach ($case in $cases) {
        $casePath = Join-Path $directory "studio-$($case.case).json"
        Write-Json $case $casePath
        $children.Add([ordered]@{kind="studio-case";case=$case.case;expectedPlayers=$case.expectedPlayers;path=$casePath})
    }
    $indexes = @{gadgets=0;recipes=1;abilities=2;utilities=3;combat_trade_rewind=4;transition_atomic=5;ability_pipeline=2;spawn_fallback=6;score_ledger=7;persistence=8;receipts=9;reconnect=10;"late-join"=11;localization=12;accessibility=13;performance=14;"critical-injections"=15}
    $entries = @($indexes.Keys | ForEach-Object { [ordered]@{name=$_;status="PASS";rawResultIndexes=@([int]$indexes[$_]);observable="validator fixture"} })
    $entries += [ordered]@{name="console";status="PASS";rawResultIndexes=@();observable="projectErrors=0"}
    $studioPath = Join-Path $directory "studio-catalog.json"
    $studio = [ordered]@{
        schemaVersion=1;status="PASS";producer="scripts/run-studio-multiplayer.ps1";studioProduced=$true;evidenceRole="candidate-catalog";rcSha=$commit;treeSha=$tree;placeSha256=$placeSha
        cases=$cases;rawCatalog=[ordered]@{status="FOOD_CHAIN_TESTS_OK";failed=0;passed=$allRows.Count;testCount=$allRows.Count;results=@($allRows)}
        runtimeWitnesses=@($witnesses);evidenceChildren=@($children);catalogEntries=$entries
    }
    Add-StudioCatalogTargetedFixture -Report $studio -Children $children -Directory $directory -Commit $commit -TreeSha $tree -PlaceSha256 $placeSha
    $studio.evidenceChildren = @($children)
    Write-Json $studio $studioPath
    $hashRecords = @($studioPath) + @($children | ForEach-Object { $_.path }) | ForEach-Object { [ordered]@{path=$_;sha256=Get-Sha256 $_} }
    $manifestPath = Join-Path $directory "release-manifest.json"
    Write-Json ([ordered]@{schemaVersion=1;rcSha=$commit;hashDomain=[ordered]@{identity=[ordered]@{rcSha=$commit;treeSha=$tree;lane="task-23"};buildSha256=$placeSha;evidence=[ordered]@{studio=[ordered]@{path=$studioPath;sha256=Get-Sha256 $studioPath};children=$hashRecords}}}) $manifestPath
    return [ordered]@{studio=$studioPath;manifest=$manifestPath;tree=$tree;placeSha256=$placeSha}
}

New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
try {
    if ($Phase -ceq "Pin") {
        $path = Join-Path $fixtureRoot "validator-only-over-budget.json"
        Write-Json ([ordered]@{fixturePurpose="validator-only; never candidate QA";metrics=(New-LegacyMetrics "server_frame_p95")}) $path
        $run = Invoke-Audit $path
        Add-Check "pin-named-over-budget-rejection" ($run.exitCode -ne 0 -and "$($run.stdout)`n$($run.stderr)" -match "FINAL_QUALITY_BUDGET_EXCEEDED:server_frame_p95") "exit=$($run.exitCode)"
    } elseif ($Phase -ceq "Red") {
        $path = Join-Path $fixtureRoot "validator-only-generated-at-limit.json"
        Write-Json ([ordered]@{fixturePurpose="validator-only; never candidate QA";metrics=(New-LegacyMetrics)}) $path
        $run = Invoke-Audit $path
        Add-Check "red-generated-at-limit-is-not-runtime-evidence" ($run.exitCode -ne 0) "expected nonzero; observed exit=$($run.exitCode)"
    } else {
        $legacyPath = Join-Path $fixtureRoot "validator-only-generated-at-limit.json"
        Write-Json ([ordered]@{fixturePurpose="validator-only; never candidate QA";metrics=(New-LegacyMetrics)}) $legacyPath
        $legacy = Invoke-Audit $legacyPath
        Add-Check "generated-summary-cannot-pass" ($legacy.exitCode -ne 0 -and "$($legacy.stdout)`n$($legacy.stderr)" -match "FINAL_QUALITY_MANIFEST_REQUIRED") "exit=$($legacy.exitCode)"

        $bound = New-BoundRuntimeFixture "bound-runtime"
        $valid = Invoke-Audit $bound.studio $bound.manifest
        Add-Check "bound-runtime-raw-evidence-passes" ($valid.exitCode -eq 0 -and $valid.stdout -match '"validatedMetricCount": 96') "exit=$($valid.exitCode)"

        $badHashManifest = Get-Content -LiteralPath $bound.manifest -Raw | ConvertFrom-Json -Depth 100
        $badHashManifest.hashDomain.evidence.studio.sha256 = "0" * 64
        $badHashPath = Join-Path $fixtureRoot "bad-hash-manifest.json"
        Write-Json $badHashManifest $badHashPath
        $badHash = Invoke-Audit $bound.studio $badHashPath
        Add-Check "tampered-hash-rejected" ($badHash.exitCode -ne 0 -and "$($badHash.stdout)`n$($badHash.stderr)" -match "FINAL_QUALITY_STUDIO_HASH_MISMATCH") "exit=$($badHash.exitCode)"

        $staleManifest = Get-Content -LiteralPath $bound.manifest -Raw | ConvertFrom-Json -Depth 100
        $staleManifest.hashDomain.identity.rcSha = "0" * 40
        $stalePath = Join-Path $fixtureRoot "stale-manifest.json"
        Write-Json $staleManifest $stalePath
        $stale = Invoke-Audit $bound.studio $stalePath
        Add-Check "stale-sha-rejected" ($stale.exitCode -ne 0 -and "$($stale.stdout)`n$($stale.stderr)" -match "FINAL_QUALITY_SOURCE_IDENTITY_STALE") "exit=$($stale.exitCode)"

        foreach ($mutation in @("short","misleading","nonfinite","infinity","malformed","over")) {
            $fixturePath = Join-Path $fixtureRoot "validator-only-$mutation.json"
            Write-Json (New-MetricReport $mutation) $fixturePath
            $arguments = @("-NoProfile","-NonInteractive","-File",(Join-Path $root "scripts/FinalAudit.ps1"),"-Mode","quality","-Commit",$commit,"-SourceRoot",$root,"-Metrics",$fixturePath,"-ValidatorFixture")
            $stdout = Join-Path $output "validator-$mutation.stdout.txt"; $stderr = Join-Path $output "validator-$mutation.stderr.txt"
            $process = Start-Process -FilePath $pwsh -ArgumentList $arguments -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
            $text = "$(Get-Content -LiteralPath $stdout -Raw)`n$(Get-Content -LiteralPath $stderr -Raw)"
            $expected = @{short="FINAL_QUALITY_SAMPLE_COUNT_INVALID";misleading="FINAL_QUALITY_RAW_PARSED_MISMATCH";nonfinite="FINAL_QUALITY_METRIC_NON_FINITE";infinity="FINAL_QUALITY_METRIC_NON_FINITE";malformed="FINAL_QUALITY_METRIC_NON_FINITE";over="FINAL_QUALITY_BUDGET_EXCEEDED"}[$mutation]
            Add-Check "validator-$mutation-rejected" ($process.ExitCode -ne 0 -and $text -match $expected) "exit=$($process.ExitCode) expected=$expected"
        }

        $boundaryPath = Join-Path $fixtureRoot "validator-only-boundary.json"
        Write-Json (New-MetricReport) $boundaryPath
        $boundaryArguments = @("-NoProfile","-NonInteractive","-File",(Join-Path $root "scripts/FinalAudit.ps1"),"-Mode","quality","-Commit",$commit,"-SourceRoot",$root,"-Metrics",$boundaryPath,"-ValidatorFixture")
        $boundaryOut = Join-Path $output "validator-boundary.stdout.txt"; $boundaryErr = Join-Path $output "validator-boundary.stderr.txt"
        $boundary = Start-Process -FilePath $pwsh -ArgumentList $boundaryArguments -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $boundaryOut -RedirectStandardError $boundaryErr
        $boundaryText = "$(Get-Content -LiteralPath $boundaryOut -Raw)`n$(Get-Content -LiteralPath $boundaryErr -Raw)"
        Add-Check "validator-boundary-is-explicitly-non-gating" ($boundary.ExitCode -ne 0 -and $boundaryText -match "FINAL_QUALITY_VALIDATOR_FIXTURE_NON_GATING") "exit=$($boundary.ExitCode)"
    }

    $result = [ordered]@{schemaVersion=1;status=if(@($checks|Where-Object{-not $_.passed}).Count -eq 0){"PASS"}else{"FAIL"};phase=$Phase;fixtureRole="validator-only; never candidate QA";checks=@($checks)}
    Write-Json $result (Join-Path $output "$($Phase.ToLowerInvariant()).json")
    $result | ConvertTo-Json -Depth 20
    if ($result.status -cne "PASS") { exit 1 }
} finally {
    if ($ownedTemporary -and (Test-Path -LiteralPath $output)) { Remove-Item -LiteralPath $output -Recurse -Force }
}
