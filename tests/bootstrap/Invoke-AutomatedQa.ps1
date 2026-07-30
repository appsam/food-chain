[CmdletBinding()]
param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path,
    [string]$StudioAdversarialPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $Root "scripts\Bootstrap.Common.ps1")

function Invoke-Child {
    param(
        [Parameter(Mandatory)][string]$File,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Arguments,
        [int]$TimeoutSeconds = 15
    )
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = "pwsh.exe"
    foreach ($argument in @("-NoProfile", "-NonInteractive", "-File", $File) + $Arguments) { $psi.ArgumentList.Add($argument) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($psi)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit(3000) | Out-Null
    }
    return [ordered]@{
        exitCode = if ($timedOut) { 124 } else { $process.ExitCode }
        timedOut = $timedOut
        output = (($stdout.Result + [Environment]::NewLine + $stderr.Result).Trim())
    }
}

function Add-Scenario {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $script:scenarios.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
}

$rootPath = [IO.Path]::GetFullPath($Root).TrimEnd("\")
if ($rootPath -cne "D:\develop\game\roblox") { throw "AUTOMATED_QA_ROOT_MISMATCH: $rootPath" }
$evidence = Join-Path $rootPath ".omo\start-work\artifacts\todo-1"
if (-not $StudioAdversarialPath) { $StudioAdversarialPath = Join-Path $evidence "studio-adversarial.json" }
$openScript = Join-Path $rootPath "scripts\open-studio.ps1"
$bootstrapScript = Join-Path $rootPath "scripts\bootstrap.ps1"
$handoffScript = Join-Path $rootPath "scripts\Test-PlanningHandoff.ps1"
$place = Join-Path $rootPath "build\bootstrap-smoke.rbxlx"
$bindingPath = Join-Path $rootPath "build\bootstrap-smoke.binding.json"
$head = Get-FoodChainHead -Root $rootPath
$scenarios = [System.Collections.Generic.List[object]]::new()

$result = Invoke-Child -File $openScript -Arguments @("-Place", (Join-Path $rootPath "build\missing.rbxlx"), "-Commit", $head, "-Lane", "task-1")
Add-Scenario "wrong-place" ($result.exitCode -ne 0 -and $result.output -match "OPEN_STUDIO_PLACE_NOT_FOUND") "exit=$($result.exitCode) $($result.output)"

$result = Invoke-Child -File $openScript -Arguments @("-Place", $place, "-Commit", ("0" * 40), "-Lane", "task-1")
Add-Scenario "bad-sha" ($result.exitCode -ne 0 -and $result.output -match "FOOD_CHAIN_STALE_COMMIT") "exit=$($result.exitCode) $($result.output)"

$result = Invoke-Child -File $openScript -Arguments @("-Place", $place, "-Commit", $head, "-Lane", "task-2")
Add-Scenario "wrong-lane" ($result.exitCode -ne 0 -and $result.output -match "OPEN_STUDIO_WRONG_LANE") "exit=$($result.exitCode) $($result.output)"

$result = Invoke-Child -File $bootstrapScript -Arguments @() -TimeoutSeconds 10
Add-Scenario "omitted-manifest" ($result.exitCode -ne 0 -and $result.output -match "Manifest") "exit=$($result.exitCode) timedOut=$($result.timedOut) $($result.output)"

$result = Invoke-Child -File $bootstrapScript -Arguments @("-Manifest", (Join-Path $rootPath "tests\bootstrap\fixtures\rokit-without-selene.toml")) -TimeoutSeconds 10
Add-Scenario "selene-omitted-manifest" ($result.exitCode -ne 0 -and $result.output -match "FOOD_CHAIN_MANIFEST_PIN_MISSING.*Kampfkarren/selene@0.31.0") "exit=$($result.exitCode) $($result.output)"

try {
    Assert-FoodChainOwnerAuthenticated -OwnerAuthenticated $false | Out-Null
    Add-Scenario "logged-out-owner" $false "owner assertion unexpectedly accepted false"
} catch {
    Add-Scenario "logged-out-owner" ($_.Exception.Message -match "OWNER_STUDIO_REAUTH_REQUIRED") $_.Exception.Message
}

$handoffFixture = Join-Path $rootPath ".tmp\handoff-dirty-fixture"
try {
    if (Test-Path -LiteralPath $handoffFixture) { Remove-Item -LiteralPath $handoffFixture -Recurse -Force }
    $handoffMappings = @(
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md"; target = "PLAN_KO.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\plans\roblox-food-chain.md"; target = ".omo\plans\roblox-food-chain.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain.md"; target = ".omo\drafts\roblox-food-chain.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-planning-brief.md"; target = ".omo\drafts\roblox-food-chain-planning-brief.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-gameplay-scenarios.md"; target = ".omo\drafts\roblox-food-chain-gameplay-scenarios.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md"; target = ".omo\drafts\roblox-food-chain-player-economy-contract.ko.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-project-status.md"; target = "PROJECT_STATUS.md" }
    )
    foreach ($item in $handoffMappings) {
        $destination = Join-Path $handoffFixture $item.target
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath $item.source -Destination $destination
    }
    [IO.File]::WriteAllText((Join-Path $handoffFixture "unexpected.txt"), "fixture", [Text.UTF8Encoding]::new($false))
    $result = Invoke-Child -File $handoffScript -Arguments @("-TargetRoot", $handoffFixture)
    Add-Scenario "handoff-target-dirty" ($result.exitCode -ne 0 -and $result.output -match "HANDOFF_TARGET_DIRTY") "exit=$($result.exitCode) $($result.output)"
} finally {
    if (Test-Path -LiteralPath $handoffFixture) { Remove-Item -LiteralPath $handoffFixture -Recurse -Force }
}

$staleHandoffFixture = Join-Path $rootPath ".tmp\handoff-stale-fixture"
$staleHandoffAttempt = Join-Path $evidence "attempt-stale-handoff-fix\automated-qa\stale-planning-recovery"
try {
    if (Test-Path -LiteralPath $staleHandoffFixture) { Remove-Item -LiteralPath $staleHandoffFixture -Recurse -Force }
    $handoffMappings = @(
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md"; target = "PLAN_KO.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\plans\roblox-food-chain.md"; target = ".omo\plans\roblox-food-chain.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain.md"; target = ".omo\drafts\roblox-food-chain.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-planning-brief.md"; target = ".omo\drafts\roblox-food-chain-planning-brief.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-gameplay-scenarios.md"; target = ".omo\drafts\roblox-food-chain-gameplay-scenarios.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md"; target = ".omo\drafts\roblox-food-chain-player-economy-contract.ko.md" },
        @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-project-status.md"; target = "PROJECT_STATUS.md" }
    )
    foreach ($item in $handoffMappings) {
        $destination = Join-Path $staleHandoffFixture $item.target
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath $item.source -Destination $destination
    }

    $staleTarget = Join-Path $staleHandoffFixture "PLAN_KO.md"
    [IO.File]::WriteAllText($staleTarget, "stale planning bytes for recovery fixture", [Text.UTF8Encoding]::new($false))
    $expectedOldHash = (Get-FileHash -LiteralPath $staleTarget -Algorithm SHA256).Hash.ToLowerInvariant()
    $expectedSourceHash = (Get-FileHash -LiteralPath $handoffMappings[0].source -Algorithm SHA256).Hash.ToLowerInvariant()

    $withoutRecovery = Invoke-Child -File $handoffScript -Arguments @(
        "-TargetRoot", $staleHandoffFixture
    )
    $hashAfterRejectedRecovery = (Get-FileHash -LiteralPath $staleTarget -Algorithm SHA256).Hash.ToLowerInvariant()
    Add-Scenario "stale-planning-no-recovery" (
        $withoutRecovery.exitCode -ne 0 -and
        $withoutRecovery.output -match "HANDOFF_HASH_MISMATCH" -and
        $hashAfterRejectedRecovery -ceq $expectedOldHash
    ) "exit=$($withoutRecovery.exitCode) old=$expectedOldHash final=$hashAfterRejectedRecovery output=$($withoutRecovery.output)"

    $outsideAttempt = Invoke-Child -File $handoffScript -Arguments @(
        "-TargetRoot", $staleHandoffFixture,
        "-RecoverStale",
        "-AttemptDirectory", "C:\food-chain-forbidden-attempt"
    )
    $hashAfterOutsideAttempt = (Get-FileHash -LiteralPath $staleTarget -Algorithm SHA256).Hash.ToLowerInvariant()
    Add-Scenario "handoff-recovery-attempt-outside-d" (
        $outsideAttempt.exitCode -ne 0 -and
        $outsideAttempt.output -match "HANDOFF_ATTEMPT_OUTSIDE_D" -and
        $hashAfterOutsideAttempt -ceq $expectedOldHash
    ) "exit=$($outsideAttempt.exitCode) old=$expectedOldHash final=$hashAfterOutsideAttempt output=$($outsideAttempt.output)"

    $overlapAttempt = Invoke-Child -File $handoffScript -Arguments @(
        "-TargetRoot", $staleHandoffFixture,
        "-RecoverStale",
        "-AttemptDirectory", (Join-Path $staleHandoffFixture ".omo")
    )
    $hashAfterOverlapAttempt = (Get-FileHash -LiteralPath $staleTarget -Algorithm SHA256).Hash.ToLowerInvariant()
    Add-Scenario "handoff-recovery-attempt-overlaps-mapping" (
        $overlapAttempt.exitCode -ne 0 -and
        $overlapAttempt.output -match "HANDOFF_ATTEMPT_OVERLAPS_MAPPING" -and
        $hashAfterOverlapAttempt -ceq $expectedOldHash
    ) "exit=$($overlapAttempt.exitCode) old=$expectedOldHash final=$hashAfterOverlapAttempt output=$($overlapAttempt.output)"

    $result = Invoke-Child -File $handoffScript -Arguments @(
        "-TargetRoot", $staleHandoffFixture,
        "-RecoverStale",
        "-AttemptDirectory", $staleHandoffAttempt
    )
    $recovery = $null
    try { $recovery = $result.output | ConvertFrom-Json } catch {}
    $recoveryArtifactPath = Join-Path $staleHandoffAttempt "planning-handoff.json"
    $recoveryArtifact = if (Test-Path -LiteralPath $recoveryArtifactPath -PathType Leaf) {
        Get-Content -LiteralPath $recoveryArtifactPath -Raw | ConvertFrom-Json
    } else {
        $null
    }
    $mappingResult = @(
        if ($recoveryArtifact) {
            $recoveryArtifact.mappings | Where-Object { $_.target -ceq "PLAN_KO.md" }
        }
    )
    $backupHash = if ($mappingResult.Count -eq 1 -and (Test-Path -LiteralPath $mappingResult[0].backupPath -PathType Leaf)) {
        (Get-FileHash -LiteralPath $mappingResult[0].backupPath -Algorithm SHA256).Hash.ToLowerInvariant()
    } else {
        $null
    }
    $finalHash = (Get-FileHash -LiteralPath $staleTarget -Algorithm SHA256).Hash.ToLowerInvariant()
    $staleRecoveryPassed = (
        $result.exitCode -eq 0 -and
        $null -ne $recovery -and
        $recovery.status -ceq "PASS" -and
        $null -ne $recoveryArtifact -and
        $recoveryArtifact.status -ceq "PASS" -and
        $mappingResult.Count -eq 1 -and
        $mappingResult[0].action -ceq "recovered" -and
        $mappingResult[0].oldTargetSha256 -ceq $expectedOldHash -and
        $mappingResult[0].backupSha256 -ceq $expectedOldHash -and
        $backupHash -ceq $expectedOldHash -and
        $mappingResult[0].sourceSha256 -ceq $expectedSourceHash -and
        $mappingResult[0].newTargetSha256 -ceq $expectedSourceHash -and
        $mappingResult[0].targetSha256 -ceq $expectedSourceHash -and
        $finalHash -ceq $expectedSourceHash -and
        $mappingResult[0].sameVolumeTemp -eq $true -and
        $mappingResult[0].replacementMethod -ceq "System.IO.File.Replace"
    )
    Add-Scenario "stale-planning-recovery" $staleRecoveryPassed "exit=$($result.exitCode) old=$expectedOldHash backup=$backupHash source=$expectedSourceHash final=$finalHash artifact=$recoveryArtifactPath output=$($result.output)"
} finally {
    if (Test-Path -LiteralPath $staleHandoffFixture) { Remove-Item -LiteralPath $staleHandoffFixture -Recurse -Force }
}

$dirtyPath = Join-Path $rootPath ".todo1-dirty-probe"
try {
    [IO.File]::WriteAllText($dirtyPath, "intentional automated dirty-worktree fixture", [Text.UTF8Encoding]::new($false))
    $result = Invoke-Child -File $openScript -Arguments @("-Place", $place, "-Commit", $head, "-Lane", "task-1")
    Add-Scenario "dirty-worktree" ($result.exitCode -ne 0 -and $result.output -match "FOOD_CHAIN_DIRTY_WORKTREE") "exit=$($result.exitCode) $($result.output)"
} finally {
    if (Test-Path -LiteralPath $dirtyPath) { Remove-Item -LiteralPath $dirtyPath -Force }
}

$bindingBytes = [IO.File]::ReadAllBytes($bindingPath)
try {
    $binding = [Text.Encoding]::UTF8.GetString($bindingBytes) | ConvertFrom-Json
    $binding.commitSha = "0" * 40
    Write-FoodChainJson -Value $binding -Path $bindingPath
    $result = Invoke-Child -File $openScript -Arguments @("-Place", $place, "-Commit", $head, "-Lane", "task-1")
    Add-Scenario "stale-binding" ($result.exitCode -ne 0 -and $result.output -match "OPEN_STUDIO_STALE_BINDING") "exit=$($result.exitCode) $($result.output)"
} finally {
    [IO.File]::WriteAllBytes($bindingPath, $bindingBytes)
}

$bindingBytes = [IO.File]::ReadAllBytes($bindingPath)
try {
    $binding = [Text.Encoding]::UTF8.GetString($bindingBytes) | ConvertFrom-Json
    $binding.placeSha256 = "0" * 64
    Write-FoodChainJson -Value $binding -Path $bindingPath
    $result = Invoke-Child -File $openScript -Arguments @("-Place", $place, "-Commit", $head, "-Lane", "task-1")
    Add-Scenario "bad-place-sha" ($result.exitCode -ne 0 -and $result.output -match "OPEN_STUDIO_BAD_PLACE_SHA") "exit=$($result.exitCode) $($result.output)"
} finally {
    [IO.File]::WriteAllBytes($bindingPath, $bindingBytes)
}

$watchdog = [Diagnostics.ProcessStartInfo]::new()
$watchdog.FileName = "pwsh.exe"
foreach ($argument in @("-NoProfile", "-NonInteractive", "-Command", "Start-Sleep -Seconds 30")) { $watchdog.ArgumentList.Add($argument) }
$watchdog.UseShellExecute = $false
$watchdog.CreateNoWindow = $true
$hung = [Diagnostics.Process]::Start($watchdog)
$bounded = -not $hung.WaitForExit(1000)
if ($bounded) {
    $hung.Kill($true)
    $hung.WaitForExit(3000) | Out-Null
}
Add-Scenario "hung-command-watchdog" ($bounded -and $hung.HasExited) "boundedAtSeconds=1 killed=$($hung.HasExited)"

if (-not (Test-Path -LiteralPath $StudioAdversarialPath -PathType Leaf)) {
    foreach ($name in @("missing-ready", "duplicate-ready", "extra-player", "extra-ready", "project-error", "inner-timeout")) {
        Add-Scenario $name $false "missing real Studio adversarial evidence: $StudioAdversarialPath"
    }
} else {
    $studio = Get-Content -LiteralPath $StudioAdversarialPath -Raw | ConvertFrom-Json
    foreach ($name in @("missing-ready", "duplicate-ready", "extra-player", "extra-ready", "project-error", "inner-timeout")) {
        $entry = @($studio.scenarios | Where-Object { $_.name -ceq $name })
        $passed = $entry.Count -eq 1 -and $entry[0].passed -eq $true
        $launchedObserved = "<missing>"
        $expectedObserved = "<missing>"
        $serverObserved = "<missing>"
        if ($entry.Count -eq 1) {
            if ($entry[0].entry.PSObject.Properties.Name -contains "launchedPlayers") {
                $launchedObserved = $entry[0].entry.launchedPlayers
            }
            if ($entry[0].entry.result.PSObject.Properties.Name -contains "expectedPlayers") {
                $expectedObserved = $entry[0].entry.result.expectedPlayers
            }
            if ($entry[0].entry.result.PSObject.Properties.Name -contains "serverPlayers") {
                $serverObserved = $entry[0].entry.result.serverPlayers
            }
        }
        if ($passed) {
            $passed = (
                $entry[0].entry.result.status -ceq "FOOD_CHAIN_BOOTSTRAP_FAIL" -and
                $entry[0].entry.endTestCount -eq 1 -and
                $entry[0].entry.cleanupSeconds -le 15 -and
                $entry[0].entry.editModeActive -eq $true -and
                $entry[0].entry.childProcessCount -eq 0
            )
        }
        if ($passed -and $name -ceq "extra-player") {
            $passed = (
                $entry[0].entry.launchedPlayers -eq 7 -and
                $entry[0].entry.result.status -ceq "FOOD_CHAIN_BOOTSTRAP_FAIL" -and
                $entry[0].entry.result.reason -ceq "extra-player" -and
                $entry[0].entry.result.expectedPlayers -eq 6 -and
                $entry[0].entry.result.serverPlayers -eq 7 -and
                $entry[0].entry.endTestCount -eq 1 -and
                $entry[0].entry.cleanupSeconds -le 15 -and
                $entry[0].entry.editModeActive -eq $true -and
                $entry[0].entry.childProcessCount -eq 0
            )
        }
        Add-Scenario $name $passed $(if ($entry.Count -eq 1) {
            "realStudioReason=$($entry[0].entry.result.reason) launched=$launchedObserved expected=$expectedObserved server=$serverObserved"
        } else {
            "entryCount=$($entry.Count)"
        })
    }
}

$failed = @($scenarios | Where-Object { -not $_.passed })
$qa = [ordered]@{
    schemaVersion = 1
    status = if ($failed.Count -eq 0) { "PASS" } else { "FAIL" }
    commitSha = $head
    scenarios = @($scenarios)
    failed = @($failed | ForEach-Object { $_.name })
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $qa -Path (Join-Path $evidence "automated-qa.json")
$qa | ConvertTo-Json -Depth 15
if ($failed.Count -ne 0) { exit 1 }
