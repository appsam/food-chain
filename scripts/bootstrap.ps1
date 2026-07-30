[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Manifest,
    [ValidatePattern('^[a-z0-9][a-z0-9-]*$')][string]$Lane = "task-1",
    [string]$Commit,
    [ValidateRange(15, 300)][int]$DownloadTimeoutSeconds = 90
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$studioPath = Get-FoodChainStudioExecutable # Resolve before any process-local environment override.
$manifestPath = if ([IO.Path]::IsPathRooted($Manifest)) { [IO.Path]::GetFullPath($Manifest) } else { [IO.Path]::GetFullPath((Join-Path $root $Manifest)) }
$manifestPath = Assert-FoodChainDescendant -Root $root -Path $manifestPath -FailureName "FOOD_CHAIN_MANIFEST_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "FOOD_CHAIN_MANIFEST_MISSING: $manifestPath"
}
$manifestText = Get-Content -LiteralPath $manifestPath -Raw
$requiredPins = @(
    'rojo-rbx/rojo@7.7.0',
    'JohnnyMorganz/StyLua@2.5.2',
    'Kampfkarren/selene@0.31.0'
)
foreach ($pin in $requiredPins) {
    if (-not $manifestText.Contains($pin, [StringComparison]::Ordinal)) {
        throw "FOOD_CHAIN_MANIFEST_PIN_MISSING: $pin"
    }
}

$boundCommit = "UNCOMMITTED"
if ($Commit) {
    $boundCommit = Assert-FoodChainCleanHead -Root $root -Commit $Commit
} elseif (Test-Path -LiteralPath (Join-Path $root ".git") -PathType Container) {
    $candidateHead = Get-FoodChainHead -Root $root
    $boundCommit = Assert-FoodChainCleanHead -Root $root -Commit $candidateHead
}

$paths = [ordered]@{
    tools = Join-Path $root ".tools"
    bin = Join-Path $root ".tools\bin"
    cache = Join-Path $root ".cache"
    downloads = Join-Path $root ".cache\downloads"
    payloads = Join-Path $root ".cache\payloads"
    temporary = Join-Path $root ".tmp"
    build = Join-Path $root "build"
    evidence = Join-Path $root ".omo\start-work\artifacts\todo-1"
}
foreach ($path in $paths.Values) {
    Assert-FoodChainDescendant -Root $root -Path $path -FailureName "FOOD_CHAIN_STORAGE_ESCAPE" | Out-Null
    New-Item -ItemType Directory -Path $path -Force | Out-Null
}

$releases = @(
    [ordered]@{ name = "rokit"; version = "1.2.0"; url = "https://github.com/rojo-rbx/rokit/releases/download/v1.2.0/rokit-1.2.0-windows-x86_64.zip"; sha256 = "f9ba1704014ff67d51e8005f605955c7c26d2429a5312a9419dc477fc310e96d"; destination = Join-Path $root ".tools\rokit"; binary = "rokit.exe" },
    [ordered]@{ name = "rojo"; version = "7.7.0"; url = "https://github.com/rojo-rbx/rojo/releases/download/v7.7.0/rojo-7.7.0-windows-x86_64.zip"; sha256 = "2179c44862a10ecbd725bdfeb4abc64e16dc4aad9b6c8f3e1a7c46a87280b949"; destination = Join-Path $root ".cache\payloads\rojo-7.7.0"; binary = "rojo.exe" },
    [ordered]@{ name = "stylua"; version = "2.5.2"; url = "https://github.com/JohnnyMorganz/StyLua/releases/download/v2.5.2/stylua-windows-x86_64.zip"; sha256 = "e77d0ea1226b8b389b43f702240091249a96eea25857281f90ea24d0eb9eb969"; destination = Join-Path $root ".cache\payloads\stylua-2.5.2"; binary = "stylua.exe" },
    [ordered]@{ name = "selene"; version = "0.31.0"; url = "https://github.com/Kampfkarren/selene/releases/download/0.31.0/selene-0.31.0-windows.zip"; sha256 = "c5d5d087daa8e38bd71680b2202a407e5d4bc00fd584a648dec17ef9b29a2b73"; destination = Join-Path $root ".cache\payloads\selene-0.31.0"; binary = "selene.exe" }
)

$releaseResults = [System.Collections.Generic.List[object]]::new()
foreach ($release in $releases) {
    $zipPath = Join-Path $paths.downloads "$($release.name)-$($release.version).zip"
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf) -or (Get-FoodChainSha256 -Path $zipPath) -cne $release.sha256) {
        $downloadPath = "$zipPath.partial"
        Invoke-WebRequest -Uri $release.url -OutFile $downloadPath -MaximumRedirection 8 -TimeoutSec $DownloadTimeoutSeconds
        $downloadHash = Get-FoodChainSha256 -Path $downloadPath
        if ($downloadHash -cne $release.sha256) {
            throw "FOOD_CHAIN_DOWNLOAD_HASH_MISMATCH: $($release.name) expected=$($release.sha256) actual=$downloadHash"
        }
        Move-Item -LiteralPath $downloadPath -Destination $zipPath -Force
    }
    $zipHash = Get-FoodChainSha256 -Path $zipPath
    if ($zipHash -cne $release.sha256) {
        throw "FOOD_CHAIN_CACHE_HASH_MISMATCH: $($release.name) expected=$($release.sha256) actual=$zipHash"
    }

    $destination = $release.destination
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    $existingBinary = Get-ChildItem -LiteralPath $destination -Filter $release.binary -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $existingBinary) {
        Expand-Archive -LiteralPath $zipPath -DestinationPath $destination -Force
        $existingBinary = Get-ChildItem -LiteralPath $destination -Filter $release.binary -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if (-not $existingBinary) { throw "FOOD_CHAIN_ARCHIVE_BINARY_MISSING: $($release.name)/$($release.binary)" }

    $targetBinary = if ($release.name -ceq "rokit") { Join-Path $root ".tools\rokit\rokit.exe" } else { Join-Path $paths.bin $release.binary }
    if ($existingBinary.FullName -cne $targetBinary) {
        Copy-Item -LiteralPath $existingBinary.FullName -Destination $targetBinary -Force
    }
    $releaseResults.Add([ordered]@{ name = $release.name; version = $release.version; archive = $zipPath; archiveSha256 = $zipHash; binary = $targetBinary })
}

$rokitEnvironment = [ordered]@{}
$overrideNames = @("USERPROFILE", "HOME", "APPDATA", "LOCALAPPDATA", "TEMP", "TMP")
foreach ($name in $overrideNames) { $rokitEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, "Process") }
$rokitProfile = Join-Path $root ".cache\rokit-profile"
$rokitAppData = Join-Path $root ".cache\rokit-appdata"
$rokitLocalAppData = Join-Path $root ".cache\rokit-localappdata"
$rokitTemp = Join-Path $root ".tmp\rokit"
foreach ($path in @($rokitProfile, $rokitAppData, $rokitLocalAppData, $rokitTemp)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
$rokitOutput = ""
$rokitExitCode = 0
try {
    $env:USERPROFILE = $rokitProfile
    $env:HOME = $rokitProfile
    $env:APPDATA = $rokitAppData
    $env:LOCALAPPDATA = $rokitLocalAppData
    $env:TEMP = $rokitTemp
    $env:TMP = $rokitTemp
    $rokitOutput = (& (Join-Path $root ".tools\rokit\rokit.exe") --version 2>&1 | Out-String).Trim()
    $rokitExitCode = $LASTEXITCODE
} finally {
    foreach ($name in $overrideNames) {
        [Environment]::SetEnvironmentVariable($name, $rokitEnvironment[$name], "Process")
    }
}
if ($rokitExitCode -ne 0) {
    throw "FOOD_CHAIN_ROKIT_PORTABLE_PROBE_FAILED: exit=$rokitExitCode output=$rokitOutput"
}
$rokitFallback = $true

$expectedVersions = @(
    @{ name = "rokit"; path = Join-Path $root ".tools\rokit\rokit.exe"; pattern = '1\.2\.0' },
    @{ name = "rojo"; path = Join-Path $paths.bin "rojo.exe"; pattern = '7\.7\.0' },
    @{ name = "stylua"; path = Join-Path $paths.bin "stylua.exe"; pattern = '2\.5\.2' },
    @{ name = "selene"; path = Join-Path $paths.bin "selene.exe"; pattern = '0\.31\.0' }
)
$versionResults = [System.Collections.Generic.List[object]]::new()
foreach ($item in $expectedVersions) {
    $output = (& $item.path --version 2>&1 | Out-String).Trim()
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0 -or $output -notmatch $item.pattern) {
        throw "FOOD_CHAIN_TOOL_VERSION_MISMATCH: $($item.name) exit=$exitCode output=$output"
    }
    $versionResults.Add([ordered]@{ name = $item.name; path = $item.path; exitCode = $exitCode; output = $output })
}

$robloxStdPath = Join-Path $root "roblox.yml"
$seleneStdGenerated = $false
if (-not (Test-Path -LiteralPath $robloxStdPath -PathType Leaf)) {
    Push-Location $root
    try {
        & (Join-Path $paths.bin "selene.exe") generate-roblox-std
        if ($LASTEXITCODE -ne 0) { throw "FOOD_CHAIN_SELENE_STD_GENERATION_FAILED: exit=$LASTEXITCODE" }
        $seleneStdGenerated = $true
    } finally {
        Pop-Location
    }
}
& (Join-Path $paths.bin "selene.exe") --config (Join-Path $root "selene.toml") (Join-Path $root "tests\bootstrap\StudioMultiplayerHarness.server.luau") (Join-Path $root "tests\bootstrap\BootstrapClientReady.client.luau")
if ($LASTEXITCODE -ne 0) { throw "FOOD_CHAIN_SELENE_LINT_FAILED: exit=$LASTEXITCODE" }

$projectPath = Join-Path $root "default.project.json"
$placePath = Join-Path $paths.build "bootstrap-smoke.rbxlx"
$sourceMapPath = Join-Path $root "sourcemap.json"
$bindingModulePath = Join-Path $root ".tmp\BootstrapBuildBinding.luau"
$moduleCommit = $boundCommit
$moduleText = @"
-- Generated by scripts/bootstrap.ps1; this file is D-local and untracked.
return {
    commitSha = "$moduleCommit",
    lane = "$Lane",
    projectName = "FoodChainBootstrap",
}
"@
[IO.File]::WriteAllText($bindingModulePath, $moduleText, [Text.UTF8Encoding]::new($false))
& (Join-Path $paths.bin "rojo.exe") sourcemap $projectPath --output $sourceMapPath
if ($LASTEXITCODE -ne 0) { throw "FOOD_CHAIN_ROJO_SOURCEMAP_FAILED: exit=$LASTEXITCODE" }
& (Join-Path $paths.bin "rojo.exe") build $projectPath --output $placePath
if ($LASTEXITCODE -ne 0) { throw "FOOD_CHAIN_ROJO_BUILD_FAILED: exit=$LASTEXITCODE" }

$bindingPath = Join-Path $paths.build "bootstrap-smoke.binding.json"
$binding = [ordered]@{
    schemaVersion = 1
    placePath = [IO.Path]::GetFullPath($placePath)
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    commitSha = $boundCommit
    lane = $Lane
    manifestPath = $manifestPath
    manifestSha256 = Get-FoodChainSha256 -Path $manifestPath
    projectSha256 = Get-FoodChainSha256 -Path $projectPath
    studioExecutable = $studioPath
    createdAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $binding -Path $bindingPath

$result = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    root = $root
    lane = $Lane
    commitSha = $boundCommit
    studioExecutableResolvedBeforeOverride = $studioPath
    manifest = [ordered]@{ path = $manifestPath; sha256 = $binding.manifestSha256 }
    releases = @($releaseResults)
    rokit = [ordered]@{
        exitCode = $rokitExitCode
        output = $rokitOutput
        portableManualFallbackUsed = $rokitFallback
        fallbackReason = "Rokit 1.2.0 ignored process-local relocation variables during the first install attempt; official archives are hash-verified and manually extracted below D."
        environmentRestored = $true
    }
    versions = @($versionResults)
    seleneStandard = [ordered]@{ path = $robloxStdPath; generated = $seleneStdGenerated; sha256 = Get-FoodChainSha256 -Path $robloxStdPath }
    build = $binding
}
$evidencePath = Join-Path $paths.evidence "bootstrap-latest.json"
Write-FoodChainJson -Value $result -Path $evidencePath
$result | ConvertTo-Json -Depth 12
