[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
. (Join-Path $root "scripts/Project.Common.ps1")

$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Observable)
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add("${Name}: ${Observable}") }
}

$resolvedRoot = Get-FoodChainRoot
Add-Check "script-derived-repository-root" ($resolvedRoot -ceq $root) "expected=$root actual=$resolvedRoot"

$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ("food-chain-root-contract-" + [Guid]::NewGuid().ToString("N"))
$fixtureScripts = Join-Path $fixtureRoot "scripts"
New-Item -ItemType Directory -Path $fixtureScripts -Force | Out-Null
try {
    $relocatedRoot = Get-FoodChainRoot -ScriptRoot $fixtureScripts
    Add-Check "relocatable-repository-root" ($relocatedRoot -ceq $fixtureRoot) "expected=$fixtureRoot actual=$relocatedRoot"
} finally {
    Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$darwin = Get-FoodChainBootstrapReleases -OperatingSystem "Darwin" -Architecture "Arm64" -Root $root
$darwinByName = @{}
foreach ($release in $darwin) { $darwinByName[$release.name] = $release }
$expectedDarwin = @(
    @{ name = "rokit"; asset = "rokit-1.2.0-macos-aarch64.zip"; binary = "rokit"; sha256 = "eb8e6b4f8026db2b80ad0887c50f342958ecdbacbdeda2fd6028b3c4f774a3ee" },
    @{ name = "rojo"; asset = "rojo-7.7.0-macos-aarch64.zip"; binary = "rojo"; sha256 = "000f663eb406ec4670e1b675069a5e9fdb6e131505ff60f6a8e28bc8a97488cd" },
    @{ name = "stylua"; asset = "stylua-macos-aarch64.zip"; binary = "stylua"; sha256 = "92ff0889e16324801bc072692974bb67f8161e62010fc90f96c62a17f81f32c7" },
    @{ name = "selene"; asset = "selene-0.31.0-macos.zip"; binary = "selene"; sha256 = "67f644e57e14ccb74a0c272bc44af0dc7909d8bdff58e4e59bb3524717da5741" }
)
foreach ($expected in $expectedDarwin) {
    $actual = $darwinByName[$expected.name]
    $asset = [IO.Path]::GetFileName(([Uri]$actual.url).AbsolutePath)
    $passed = $asset -ceq $expected.asset -and $actual.binary -ceq $expected.binary -and $actual.sha256 -ceq $expected.sha256
    Add-Check "darwin-arm64-release:$($expected.name)" $passed "asset=$asset binary=$($actual.binary) sha256=$($actual.sha256)"
}

$windows = Get-FoodChainBootstrapReleases -OperatingSystem "Windows" -Architecture "X64" -Root $root
$windowsByName = @{}
foreach ($release in $windows) { $windowsByName[$release.name] = $release }
$expectedWindows = @(
    @{ name = "rokit"; asset = "rokit-1.2.0-windows-x86_64.zip"; sha256 = "f9ba1704014ff67d51e8005f605955c7c26d2429a5312a9419dc477fc310e96d" },
    @{ name = "rojo"; asset = "rojo-7.7.0-windows-x86_64.zip"; sha256 = "2179c44862a10ecbd725bdfeb4abc64e16dc4aad9b6c8f3e1a7c46a87280b949" },
    @{ name = "stylua"; asset = "stylua-windows-x86_64.zip"; sha256 = "e77d0ea1226b8b389b43f702240091249a96eea25857281f90ea24d0eb9eb969" },
    @{ name = "selene"; asset = "selene-0.31.0-windows.zip"; sha256 = "c5d5d087daa8e38bd71680b2202a407e5d4bc00fd584a648dec17ef9b29a2b73" }
)
foreach ($expected in $expectedWindows) {
    $actual = $windowsByName[$expected.name]
    $asset = [IO.Path]::GetFileName(([Uri]$actual.url).AbsolutePath)
    $passed = $asset -ceq $expected.asset -and $actual.binary -ceq "$($expected.name).exe" -and $actual.sha256 -ceq $expected.sha256
    Add-Check "windows-x64-preserved:$($expected.name)" $passed "asset=$asset binary=$($actual.binary) sha256=$($actual.sha256)"
}

$studioFixture = Join-Path ([IO.Path]::GetTempPath()) ("RobloxStudio-contract-" + [Guid]::NewGuid().ToString("N"))
[IO.File]::WriteAllText($studioFixture, "fixture")
$savedStudioOverride = $env:ROBLOX_STUDIO_PATH
try {
    $env:ROBLOX_STUDIO_PATH = $studioFixture
    $resolvedStudio = Get-FoodChainStudioExecutable
    Add-Check "studio-environment-override" ($resolvedStudio -ceq [IO.Path]::GetFullPath($studioFixture)) "expected=$studioFixture actual=$resolvedStudio"
} finally {
    $env:ROBLOX_STUDIO_PATH = $savedStudioOverride
    Remove-Item -LiteralPath $studioFixture -Force -ErrorAction SilentlyContinue
}

if (-not $IsWindows) {
    $contractRoot = $root
    $modeFixture = Join-Path ([IO.Path]::GetTempPath()) ("food-chain-mode-contract-" + [Guid]::NewGuid().ToString("N"))
    [IO.File]::WriteAllText($modeFixture, "fixture")
    try {
        [IO.File]::SetUnixFileMode($modeFixture, [IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite)
        Set-FoodChainExecutable -Path $modeFixture | Out-Null
        $mode = [IO.File]::GetUnixFileMode($modeFixture)
        Add-Check "unix-executable-bit" (($mode -band [IO.UnixFileMode]::UserExecute) -ne 0) "mode=$mode"
    } finally {
        Remove-Item -LiteralPath $modeFixture -Force -ErrorAction SilentlyContinue
    }
}

$versionExpectations = @(
    @{ name = "rokit"; pattern = "1.2.0" },
    @{ name = "rojo"; pattern = "7.7.0" },
    @{ name = "stylua"; pattern = "2.5.2" },
    @{ name = "selene"; pattern = "0.31.0" }
)
foreach ($expectation in $versionExpectations) {
    try {
        $path = Get-FoodChainToolPath -Name $expectation.name
        $output = (& $path --version 2>&1 | Out-String).Trim()
        Add-Check "shared-tool-invocation:$($expectation.name)" ($LASTEXITCODE -eq 0 -and $output -match $expectation.pattern) "path=$path exit=$LASTEXITCODE output=$output"
    } catch {
        Add-Check "shared-tool-invocation:$($expectation.name)" $false $_.Exception.Message
    }
}

if (-not $IsWindows) {
    $adversarialRoot = Join-Path ([IO.Path]::GetTempPath()) ("food-chain-home-fallback-" + [Guid]::NewGuid().ToString("N"))
    $adversarialScripts = Join-Path $adversarialRoot "scripts"
    $adversarialRokitDirectory = Join-Path (Join-Path $adversarialRoot ".tools") "rokit"
    $adversarialHome = Join-Path $adversarialRoot "home"
    $homeBin = Join-Path (Join-Path $adversarialHome ".rokit") "bin"
    $homeRojo = Join-Path $homeBin "rojo"
    $fakeStudio = Join-Path $adversarialRoot "RobloxStudio"
    $savedHome = $env:HOME
    $savedUserProfile = $env:USERPROFILE
    $savedStudio = $env:ROBLOX_STUDIO_PATH
    try {
        New-Item -ItemType Directory -Path $adversarialScripts, $adversarialRokitDirectory, $homeBin -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $root "scripts/Bootstrap.Common.ps1") -Destination $adversarialScripts
        Copy-Item -LiteralPath (Join-Path $root "scripts/Project.Common.ps1") -Destination $adversarialScripts
        Copy-Item -LiteralPath (Join-Path $root "scripts/bootstrap.ps1") -Destination $adversarialScripts
        Copy-Item -LiteralPath (Get-FoodChainToolPath -Name "rokit") -Destination (Join-Path $adversarialRokitDirectory "rokit")
        Set-FoodChainExecutable -Path (Join-Path $adversarialRokitDirectory "rokit") | Out-Null
        [IO.File]::WriteAllText((Join-Path $adversarialRoot "rokit.toml"), @"
[tools]
rojo = "rojo-rbx/rojo@7.7.0"
stylua = "JohnnyMorganz/StyLua@2.5.2"
selene = "Kampfkarren/selene@0.31.0"
"@)
        [IO.File]::WriteAllText($homeRojo, "#!/bin/sh`nprintf 'Rojo 7.7.0\n'`n")
        Set-FoodChainExecutable -Path $homeRojo | Out-Null
        [IO.File]::WriteAllText($fakeStudio, "fixture")

        $resolverOverride = @'

function Get-FoodChainToolPath {
    param([Parameter(Mandatory)][ValidateSet("rokit", "rojo", "stylua", "selene")][string]$Name)
    $fixtureRoot = Get-FoodChainRoot
    if ($Name -ceq "rokit") { return Join-Path (Join-Path (Join-Path $fixtureRoot ".tools") "rokit") "rokit" }
    if ($Name -ceq "rojo") { return Join-Path (Join-Path (Join-Path $env:HOME ".rokit") "bin") "rojo" }
    throw "ADVERSARIAL_REPOSITORY_TOOL_MISSING: $Name"
}
'@
        Add-Content -LiteralPath (Join-Path $adversarialScripts "Project.Common.ps1") -Value $resolverOverride

        $env:HOME = $adversarialHome
        $env:USERPROFILE = $adversarialHome
        $env:ROBLOX_STUDIO_PATH = $fakeStudio
        $homeOutput = (& $homeRojo --version 2>&1 | Out-String).Trim()
        function Invoke-WebRequest {
            param($Uri, $OutFile, $MaximumRedirection, $TimeoutSec)
            throw "ADVERSARIAL_DOWNLOAD_ATTEMPT: $Uri"
        }

        $bootstrapFailure = ""
        try {
            . (Join-Path $adversarialScripts "bootstrap.ps1") -Manifest "rokit.toml" -Lane "task-1"
        } catch {
            $bootstrapFailure = $_.Exception.Message
        }
        $rojoDownloadSelected = $bootstrapFailure -match 'ADVERSARIAL_DOWNLOAD_ATTEMPT: .*rojo-7\.7\.0-macos-aarch64\.zip'
        Add-Check "home-tool-not-reused-by-bootstrap" ($homeOutput -match '7\.7\.0' -and $rojoDownloadSelected) "homeTool=$homeRojo homeVersion=$homeOutput failure=$bootstrapFailure"
    } finally {
        Remove-Item Function:\Invoke-WebRequest -ErrorAction SilentlyContinue
        $env:HOME = $savedHome
        $env:USERPROFILE = $savedUserProfile
        $env:ROBLOX_STUDIO_PATH = $savedStudio
        Remove-Item -LiteralPath $adversarialRoot -Recurse -Force -ErrorAction SilentlyContinue
        $root = $contractRoot
    }
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    root = $root
    checkCount = $checks.Count
    failureCount = $failures.Count
    failures = @($failures)
    checks = @($checks)
}
$result | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { exit 1 }
