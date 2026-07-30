[CmdletBinding()]
param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path,
    [ValidateSet("Automated", "Full")]
    [string]$Mode = "Full"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-ContractCheck {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add("${Name}: ${Observable}") }
}

function Get-Sha256 {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-VersionProbe {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [ordered]@{ exitCode = 127; output = "missing: $Path" }
    }
    $output = (& $Path --version 2>&1 | Out-String).Trim()
    [ordered]@{ exitCode = $LASTEXITCODE; output = $output }
}

$rootPath = [IO.Path]::GetFullPath($Root).TrimEnd("\")
Add-ContractCheck "canonical-root" ($rootPath -ceq "D:\develop\game\roblox") $rootPath

$mapping = @(
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md"; target = "PLAN_KO.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\plans\roblox-food-chain.md"; target = ".omo\plans\roblox-food-chain.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain.md"; target = ".omo\drafts\roblox-food-chain.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-planning-brief.md"; target = ".omo\drafts\roblox-food-chain-planning-brief.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-gameplay-scenarios.md"; target = ".omo\drafts\roblox-food-chain-gameplay-scenarios.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md"; target = ".omo\drafts\roblox-food-chain-player-economy-contract.ko.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-project-status.md"; target = "PROJECT_STATUS.md" }
)
foreach ($item in $mapping) {
    $sourceHash = Get-Sha256 $item.source
    $targetHash = Get-Sha256 (Join-Path $rootPath $item.target)
    Add-ContractCheck "handoff:$($item.target)" ($null -ne $sourceHash -and $sourceHash -ceq $targetHash) "source=$sourceHash target=$targetHash"
}

$preflightPath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\preflight.json"
$preflight = if (Test-Path -LiteralPath $preflightPath) { Get-Content -LiteralPath $preflightPath -Raw | ConvertFrom-Json } else { $null }
$preflightPass = $null -ne $preflight -and $preflight.baselinePass -eq $true -and $preflight.planningAllowlistCount -eq 7
Add-ContractCheck "passing-preflight" $preflightPass $(if ($preflight) { "status=$($preflight.status) count=$($preflight.planningAllowlistCount)" } else { "missing" })

$requiredFiles = @(
    ".gitignore", "rokit.toml", "default.project.json", "README.md", "docs\EXTERNAL_RESOURCES.md",
    "scripts\bootstrap.ps1", "scripts\open-studio.ps1", "scripts\run-studio-multiplayer.ps1",
    "scripts\Invoke-RobloxMcp.ps1", "tests\bootstrap\StudioMultiplayerHarness.server.luau",
    "tests\bootstrap\BootstrapClientReady.client.luau"
)
foreach ($relative in $requiredFiles) {
    Add-ContractCheck "required-file:$relative" (Test-Path -LiteralPath (Join-Path $rootPath $relative) -PathType Leaf) $relative
}

$manifestPath = Join-Path $rootPath "rokit.toml"
$manifestText = if (Test-Path -LiteralPath $manifestPath) { Get-Content -LiteralPath $manifestPath -Raw } else { "" }
$pins = @(
    @{ name = "rojo"; pattern = 'rojo-rbx/rojo@7\.7\.0' },
    @{ name = "stylua"; pattern = 'JohnnyMorganz/StyLua@2\.5\.2' },
    @{ name = "selene"; pattern = 'Kampfkarren/selene@0\.31\.0' }
)
foreach ($pin in $pins) { Add-ContractCheck "manifest-pin:$($pin.name)" ($manifestText -cmatch $pin.pattern) $pin.pattern }

$versionExpectations = @(
    @{ name = "rokit"; path = ".tools\rokit\rokit.exe"; pattern = '1\.2\.0' },
    @{ name = "rojo"; path = ".tools\bin\rojo.exe"; pattern = '7\.7\.0' },
    @{ name = "stylua"; path = ".tools\bin\stylua.exe"; pattern = '2\.5\.2' },
    @{ name = "selene"; path = ".tools\bin\selene.exe"; pattern = '0\.31\.0' }
)
foreach ($expectation in $versionExpectations) {
    $probe = Invoke-VersionProbe (Join-Path $rootPath $expectation.path)
    Add-ContractCheck "tool-version:$($expectation.name)" ($probe.exitCode -eq 0 -and $probe.output -match $expectation.pattern) "exit=$($probe.exitCode) output=$($probe.output)"
}

$gitReady = Test-Path -LiteralPath (Join-Path $rootPath ".git") -PathType Container
Add-ContractCheck "git-initialized" $gitReady (Join-Path $rootPath ".git")
if ($gitReady) {
    $gitRoot = (& git -C $rootPath rev-parse --show-toplevel 2>&1 | Out-String).Trim().Replace("/", "\")
    Add-ContractCheck "git-root" ($gitRoot -ieq $rootPath) $gitRoot
    $head = (& git -C $rootPath rev-parse HEAD 2>&1 | Out-String).Trim()
    $subject = (& git -C $rootPath log -1 --pretty=%s 2>&1 | Out-String).Trim()
    Add-ContractCheck "commit-subject" ($subject -ceq "chore(toolchain): bootstrap pinned Roblox workspace") "head=$head subject=$subject"
    $status = (& git -C $rootPath status --porcelain=v1 --untracked-files=all 2>&1 | Out-String).Trim()
    Add-ContractCheck "clean-worktree" ([string]::IsNullOrEmpty($status)) $(if ($status) { $status } else { "clean" })
    foreach ($item in $mapping) {
        & git -C $rootPath ls-files --error-unmatch -- $item.target *> $null
        Add-ContractCheck "tracked:$($item.target)" ($LASTEXITCODE -eq 0) "exit=$LASTEXITCODE"
    }
}

$buildPath = Join-Path $rootPath "build\bootstrap-smoke.rbxlx"
$bindingPath = Join-Path $rootPath "build\bootstrap-smoke.binding.json"
$binding = if (Test-Path -LiteralPath $bindingPath) { Get-Content -LiteralPath $bindingPath -Raw | ConvertFrom-Json } else { $null }
$buildHash = Get-Sha256 $buildPath
$bindingPass = $null -ne $binding -and $binding.placeSha256 -ceq $buildHash -and $binding.lane -ceq "task-1"
if ($gitReady -and $binding) {
    $head = (& git -C $rootPath rev-parse HEAD 2>&1 | Out-String).Trim()
    $bindingPass = $bindingPass -and $binding.commitSha -ceq $head
}
Add-ContractCheck "bound-build" $bindingPass "path=$buildPath hash=$buildHash"

$automatedPath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\automated-qa.json"
$automated = if (Test-Path -LiteralPath $automatedPath) { Get-Content -LiteralPath $automatedPath -Raw | ConvertFrom-Json } else { $null }
$requiredScenarios = @(
    "wrong-place", "bad-sha", "wrong-lane", "omitted-manifest",
    "handoff-target-dirty", "stale-planning-no-recovery",
    "handoff-recovery-attempt-outside-d", "handoff-recovery-attempt-overlaps-mapping",
    "stale-planning-recovery", "missing-ready", "duplicate-ready", "extra-player", "extra-ready",
    "project-error", "inner-timeout", "dirty-worktree", "stale-binding"
)
$automatedNames = if ($automated) { @($automated.scenarios | Where-Object passed | ForEach-Object name) } else { @() }
$automatedPass = $null -ne $automated -and $automated.status -ceq "PASS" -and @($requiredScenarios | Where-Object { $_ -notin $automatedNames }).Count -eq 0
Add-ContractCheck "automated-adversarial" $automatedPass "passed=$($automatedNames -join ',')"

$staleAttemptPath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\attempt-stale-handoff-fix\automated-qa\stale-planning-recovery"
$staleEvidencePath = Join-Path $staleAttemptPath "planning-handoff.json"
$staleEvidence = if (Test-Path -LiteralPath $staleEvidencePath -PathType Leaf) {
    Get-Content -LiteralPath $staleEvidencePath -Raw | ConvertFrom-Json
} else {
    $null
}
$staleMappings = @(
    if ($staleEvidence) {
        $staleEvidence.mappings | Where-Object { $_.target -ceq "PLAN_KO.md" }
    }
)
$staleProofPass = $staleMappings.Count -eq 1
$staleProofObservable = "missing=$staleEvidencePath"
if ($staleProofPass) {
    $staleMapping = $staleMappings[0]
    $backupPath = [IO.Path]::GetFullPath($staleMapping.backupPath)
    $attemptPath = [IO.Path]::GetFullPath($staleAttemptPath).TrimEnd("\")
    $backupHash = Get-Sha256 $backupPath
    $sourceHash = Get-Sha256 "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md"
    $backupUnderAttempt = $backupPath.StartsWith("$attemptPath\", [StringComparison]::OrdinalIgnoreCase)
    $hashAddressedBackup = $backupPath.Contains(
        "\planning-backups\$($staleMapping.oldTargetSha256)\",
        [StringComparison]::OrdinalIgnoreCase
    )
    $staleProofPass = (
        $staleEvidence.status -ceq "PASS" -and
        $staleEvidence.recoveryMode -eq $true -and
        $staleEvidence.planningFileCount -eq 7 -and
        $staleEvidence.recoveredCount -eq 1 -and
        $staleMapping.action -ceq "recovered" -and
        $staleMapping.oldTargetSha256 -cne $sourceHash -and
        $staleMapping.oldTargetSha256 -ceq $staleMapping.backupSha256 -and
        $staleMapping.oldTargetSha256 -ceq $staleMapping.atomicReplacementBackupSha256 -and
        $staleMapping.oldTargetSha256 -ceq $backupHash -and
        $staleMapping.sourceSha256 -ceq $sourceHash -and
        $staleMapping.newTargetSha256 -ceq $sourceHash -and
        $staleMapping.targetSha256 -ceq $sourceHash -and
        $staleMapping.sameVolumeTemp -eq $true -and
        $staleMapping.replacementMethod -ceq "System.IO.File.Replace" -and
        $backupUnderAttempt -and
        $hashAddressedBackup
    )
    $staleProofObservable = "old=$($staleMapping.oldTargetSha256) backup=$backupHash source=$sourceHash final=$($staleMapping.targetSha256) path=$backupPath"
}
Add-ContractCheck "stale-planning-backup-recovery" $staleProofPass $staleProofObservable

$storagePath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\storage-audit.json"
$storage = if (Test-Path -LiteralPath $storagePath) { Get-Content -LiteralPath $storagePath -Raw | ConvertFrom-Json } else { $null }
$storagePass = $null -ne $storage -and $storage.status -ceq "PASS" -and @($storage.newUnauthorizedOutsideD).Count -eq 0
Add-ContractCheck "storage-containment" $storagePass $(if ($storage) { "status=$($storage.status)" } else { "missing" })

if ($Mode -ceq "Full") {
    $studioQaPath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\studio-qa.json"
    $studioQa = if (Test-Path -LiteralPath $studioQaPath) { Get-Content -LiteralPath $studioQaPath -Raw | ConvertFrom-Json } else { $null }
    $studioPass = $null -ne $studioQa -and $studioQa.status -ceq "PASS" -and $studioQa.mcpConnection -ceq "green" -and $studioQa.sentinel -ceq "FOOD_CHAIN_MCP_OK" -and $studioQa.lane -ceq "task-1"
    if ($studioQa -and $gitReady) {
        $head = (& git -C $rootPath rev-parse HEAD 2>&1 | Out-String).Trim()
        $studioPass = $studioPass -and $studioQa.commitSha -ceq $head -and $studioQa.placeSha256 -ceq (Get-Sha256 $buildPath)
    }
    foreach ($players in @(6, 8)) {
        $caseName = "bootstrap-$players"
        $entry = @()
        if ($studioQa) {
            $entry = @($studioQa.cases | Where-Object { $_.case -ceq $caseName })
        }
        $casePass = $entry.Count -eq 1
        if ($casePass) {
            $result = $entry[0].result
            $actualProperties = @($result.PSObject.Properties.Name | Sort-Object)
            $expectedProperties = @("case", "expectedPlayers", "projectErrors", "readyClients", "serverPlayers", "status", "uniqueUserIds" | Sort-Object)
            $casePass = @(Compare-Object $actualProperties $expectedProperties).Count -eq 0 -and
                $result.status -ceq "FOOD_CHAIN_BOOTSTRAP_OK" -and $result.case -ceq $caseName -and
                $result.expectedPlayers -eq $players -and $result.serverPlayers -eq $players -and
                $result.readyClients -eq $players -and $result.uniqueUserIds -eq $players -and
                $result.projectErrors -eq 0 -and $entry[0].endTestCount -eq 1 -and
                $entry[0].readinessSeconds -le 60 -and $entry[0].watchdogSeconds -le 75 -and
                $entry[0].wallSeconds -le 90 -and $entry[0].cleanupSeconds -le 15 -and
                $entry[0].editModeActive -eq $true -and $entry[0].childProcessCount -eq 0
        }
        Add-ContractCheck "studio-case:$caseName" $casePass "entries=$($entry.Count)"
    }
    $studioAdversarialPath = Join-Path $rootPath ".omo\start-work\artifacts\todo-1\studio-adversarial.json"
    $studioAdversarial = if (Test-Path -LiteralPath $studioAdversarialPath -PathType Leaf) {
        Get-Content -LiteralPath $studioAdversarialPath -Raw | ConvertFrom-Json
    } else {
        $null
    }
    foreach ($scenarioName in @("missing-ready", "duplicate-ready", "extra-player", "extra-ready", "project-error", "inner-timeout")) {
        $scenarioEntries = @(
            if ($studioAdversarial) {
                $studioAdversarial.scenarios | Where-Object { $_.name -ceq $scenarioName }
            }
        )
        $scenarioPass = $scenarioEntries.Count -eq 1
        if ($scenarioPass) {
            $scenario = $scenarioEntries[0]
            $scenarioPass = (
                $scenario.passed -eq $true -and
                $scenario.entry.result.status -ceq "FOOD_CHAIN_BOOTSTRAP_FAIL" -and
                $scenario.entry.endTestCount -eq 1 -and
                $scenario.entry.cleanupSeconds -le 15 -and
                $scenario.entry.editModeActive -eq $true -and
                $scenario.entry.childProcessCount -eq 0
            )
        }
        Add-ContractCheck "studio-adversarial:$scenarioName" $scenarioPass $(if ($scenarioEntries.Count -eq 1) {
            "reason=$($scenarioEntries[0].entry.result.reason) cleanup=$($scenarioEntries[0].entry.cleanupSeconds) children=$($scenarioEntries[0].entry.childProcessCount) edit=$($scenarioEntries[0].entry.editModeActive)"
        } else {
            "entryCount=$($scenarioEntries.Count)"
        })
    }
    $extraPlayerEntries = @(
        if ($studioAdversarial) {
            $studioAdversarial.scenarios | Where-Object { $_.name -ceq "extra-player" }
        }
    )
    $extraPlayerPass = $extraPlayerEntries.Count -eq 1
    if ($extraPlayerPass) {
        $extraPlayer = $extraPlayerEntries[0]
        $extraPlayerPass = (
            $extraPlayer.passed -eq $true -and
            $extraPlayer.entry.launchedPlayers -eq 7 -and
            $extraPlayer.entry.result.status -ceq "FOOD_CHAIN_BOOTSTRAP_FAIL" -and
            $extraPlayer.entry.result.reason -ceq "extra-player" -and
            $extraPlayer.entry.result.expectedPlayers -eq 6 -and
            $extraPlayer.entry.result.serverPlayers -eq 7 -and
            $extraPlayer.entry.endTestCount -eq 1 -and
            $extraPlayer.entry.cleanupSeconds -le 15 -and
            $extraPlayer.entry.editModeActive -eq $true -and
            $extraPlayer.entry.childProcessCount -eq 0
        )
    }
    Add-ContractCheck "studio-extra-player" $extraPlayerPass $(if ($extraPlayerEntries.Count -eq 1) {
        "launched=$($extraPlayerEntries[0].entry.launchedPlayers) expected=$($extraPlayerEntries[0].entry.result.expectedPlayers) server=$($extraPlayerEntries[0].entry.result.serverPlayers) reason=$($extraPlayerEntries[0].entry.result.reason)"
    } else {
        "entryCount=$($extraPlayerEntries.Count)"
    })
    Add-ContractCheck "studio-mcp" $studioPass $(if ($studioQa) { "studio=$($studioQa.studioInstanceId) mcp=$($studioQa.mcpConnection) sentinel=$($studioQa.sentinel)" } else { "missing" })
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    mode = $Mode
    root = $rootPath
    checkCount = $checks.Count
    failureCount = $failures.Count
    failures = @($failures)
    checks = @($checks)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -ne 0) { exit 1 }
