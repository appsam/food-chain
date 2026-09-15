[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add($Name) }
}

try {
    $versions = @(
        @{ name = "rokit"; pattern = "1.2.0" },
        @{ name = "rojo"; pattern = "7.7.0" },
        @{ name = "stylua"; pattern = "2.5.2" },
        @{ name = "selene"; pattern = "0.31.0" }
    )
    foreach ($version in $versions) {
        $toolPath = Get-FoodChainToolPath -Name $version.name
        $toolResult = Invoke-FoodChainProcess -FileName $toolPath -Arguments @("--version") -WorkingDirectory $root -TimeoutSeconds 15
        $output = ($toolResult.stdout + $toolResult.stderr).Trim()
        Add-Check "tool-$($version.name)" ($toolResult.exitCode -eq 0 -and $output -match $version.pattern) "path=$toolPath exit=$($toolResult.exitCode) version=$output"
    }

    $dotConfig = Join-Path $root ".stylua.toml"
    $legacyConfig = Join-Path $root "stylua.toml"
    $configPass = (Test-Path -LiteralPath $dotConfig -PathType Leaf) -and (Get-FoodChainSha256 -Path $dotConfig) -ceq (Get-FoodChainSha256 -Path $legacyConfig)
    Add-Check "stylua-config-reconciled" $configPass "canonical=$dotConfig compatibility=$legacyConfig"

    $validatorPath = Join-Path $root "scripts\validate-topology.ps1"
    $bindingPath = Join-Path $root ".tmp\BootstrapBuildBinding.luau"
    $createdBinding = -not (Test-Path -LiteralPath $bindingPath -PathType Leaf)
    if ($createdBinding) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $bindingPath) -Force | Out-Null
        $head = (& git -C $root rev-parse HEAD).Trim()
        $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
        $trackedStatus = (& git -C $root status --porcelain --untracked-files=no | Out-String).Trim()
        $sourcesClean = [string]::IsNullOrWhiteSpace($trackedStatus).ToString().ToLowerInvariant()
        $binding = "-- Generated temporarily by scripts/check.ps1.`nreturn table.freeze({`n    schemaVersion = 2,`n    commitSha = `"$head`",`n    treeSha = `"$tree`",`n    sourcesClean = $sourcesClean,`n    projectName = `"FoodChain`",`n    lane = `"check`",`n})`n"
        [IO.File]::WriteAllText($bindingPath, $binding, [Text.UTF8Encoding]::new($false))
    }
    $validator = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $validatorPath, "-Project", (Join-Path $root "default.project.json")) -WorkingDirectory $root -TimeoutSeconds 30
    if ($createdBinding -and (Test-Path -LiteralPath $bindingPath)) { Remove-Item -LiteralPath $bindingPath -Force }
    $topology = $validator.stdout | ConvertFrom-Json
    Add-Check "topology-validator" ($validator.exitCode -eq 0 -and $topology.status -ceq "PASS" -and $topology.parser -ceq "System.Text.Json.JsonDocument") "exit=$($validator.exitCode) status=$($topology.status) roots=$($topology.declaredPaths.Count) parser=$($topology.parser)"

    $files = @(Get-FoodChainLuauFiles)
    $stylua = Get-FoodChainToolPath -Name "stylua"
    $styluaArguments = @("--check", "--config-path", $dotConfig)
    $styluaArguments += $files
    $styluaResult = Invoke-FoodChainProcess -FileName $stylua -Arguments $styluaArguments -WorkingDirectory $root -TimeoutSeconds 60
    Add-Check "stylua-format" ($styluaResult.exitCode -eq 0 -and -not $styluaResult.timedOut) "files=$($files.Count) exit=$($styluaResult.exitCode) output=$($styluaResult.stdout.Trim())"

    $selene = Get-FoodChainToolPath -Name "selene"
    $seleneArguments = @("--config", (Join-Path $root "selene.toml"))
    $seleneArguments += $files
    $seleneResult = Invoke-FoodChainProcess -FileName $selene -Arguments $seleneArguments -WorkingDirectory $root -TimeoutSeconds 60
    Add-Check "selene-lint" ($seleneResult.exitCode -eq 0 -and -not $seleneResult.timedOut) "files=$($files.Count) exit=$($seleneResult.exitCode) timedOut=$($seleneResult.timedOut) stdout=$($seleneResult.stdout.Trim()) stderr=$($seleneResult.stderr.Trim())"

    $noAnyPath = Join-Path $root "scripts\check-no-any.ps1"
    $noAnyResult = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $noAnyPath, "-Root", $root) -WorkingDirectory $root -TimeoutSeconds 30
    $noAny = $noAnyResult.stdout | ConvertFrom-Json
    $noAnyPassed = $noAnyResult.exitCode -eq 0 -and -not $noAnyResult.timedOut -and $noAny.status -ceq "PASS" -and $noAny.matchingLineCount -eq 0 -and $noAny.tokenCount -eq 0 -and $noAny.findingCount -eq 0 -and $noAny.selfTest.passed
    $noAnyLocations = @($noAny.matches | ForEach-Object { "$($_.path):$($_.line):$($_.column):$($_.class)" }) -join ','
    $broadClassCounts = "any=$($noAny.classCounts.'literal-any'),unknown=$($noAny.classCounts.'top-unknown'),unknownMap=$($noAny.classCounts.'unknown-value-map'),wholeAssertion=$($noAny.classCounts.'whole-object-assertion')"
    Add-Check "app-no-any" $noAnyPassed "files=$($noAny.files) lines=$($noAny.matchingLineCount) findings=$($noAny.findingCount) classes=$broadClassCounts selfTest=$($noAny.selfTest.passed) localizedProseIgnored=$($noAny.selfTest.localizedProseIgnored) locations=$noAnyLocations"

    $todo6StrictResult = Invoke-FoodChainProcess -FileName (Get-FoodChainPowerShellPath) -Arguments @("-NoProfile", "-NonInteractive", "-File", $noAnyPath, "-Root", $root, "-Scope", "todo6") -WorkingDirectory $root -TimeoutSeconds 30
    $todo6Strict = $todo6StrictResult.stdout | ConvertFrom-Json
    $todo6StrictPassed = $todo6StrictResult.exitCode -eq 0 -and -not $todo6StrictResult.timedOut -and $todo6Strict.status -ceq "PASS" -and $todo6Strict.findingCount -eq 0 -and $todo6Strict.selfTest.passed
    $todo6StrictLocations = @($todo6Strict.matches | ForEach-Object { "$($_.path):$($_.line):$($_.column):$($_.class)" }) -join ','
    Add-Check "todo6-strict-types" $todo6StrictPassed "files=$($todo6Strict.files) findings=$($todo6Strict.findingCount) selfTest=$($todo6Strict.selfTest.passed) locations=$todo6StrictLocations"
} catch {
    $failures.Add("check-exception")
    $checks.Add([ordered]@{ name = "check-exception"; passed = $false; observable = $_.Exception.Message })
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    root = $root
    checks = @($checks)
    failures = @($failures)
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
if ($ReportPath) {
    $report = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
    Write-FoodChainJson -Value $result -Path $report -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
