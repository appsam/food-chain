Set-StrictMode -Version Latest

function Get-FoodChainRoot {
    param([string]$ScriptRoot = $PSScriptRoot)

    $root = [IO.Path]::GetFullPath((Join-Path $ScriptRoot ".."))
    $trimmed = $root.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    if ($IsWindows -and $trimmed -cne "D:\develop\game\roblox") {
        throw "FOOD_CHAIN_ROOT_MISMATCH: expected D:\develop\game\roblox, got $root"
    }
    return $trimmed
}

function Get-FoodChainBootstrapReleases {
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$OperatingSystem,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Architecture,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Root
    )

    $platform = $OperatingSystem.ToLowerInvariant()
    $architectureName = $Architecture.ToLowerInvariant()
    $platformKey = switch -Regex ($platform) {
        '^(windows|win32|win)$' { "windows"; break }
        '^(darwin|macos|osx)$' { "macos"; break }
        default { throw "FOOD_CHAIN_PLATFORM_UNSUPPORTED: operatingSystem=$OperatingSystem architecture=$Architecture" }
    }
    $architectureKey = switch -Regex ($architectureName) {
        '^(arm64|aarch64)$' { "aarch64"; break }
        '^(x64|x86_64|amd64)$' { "x86_64"; break }
        default { throw "FOOD_CHAIN_ARCHITECTURE_UNSUPPORTED: operatingSystem=$OperatingSystem architecture=$Architecture" }
    }
    $combination = "$platformKey-$architectureKey"
    if ($combination -notin @("windows-x86_64", "macos-aarch64", "macos-x86_64")) {
        throw "FOOD_CHAIN_PLATFORM_UNSUPPORTED: operatingSystem=$OperatingSystem architecture=$Architecture"
    }

    $binarySuffix = if ($platformKey -ceq "windows") { ".exe" } else { "" }
    $payloadRoot = Join-Path (Join-Path $Root ".cache") "payloads"
    $asset = switch ($combination) {
        "windows-x86_64" {
            @{
                rokit = @{ file = "rokit-1.2.0-windows-x86_64.zip"; sha256 = "f9ba1704014ff67d51e8005f605955c7c26d2429a5312a9419dc477fc310e96d" }
                rojo = @{ file = "rojo-7.7.0-windows-x86_64.zip"; sha256 = "2179c44862a10ecbd725bdfeb4abc64e16dc4aad9b6c8f3e1a7c46a87280b949" }
                stylua = @{ file = "stylua-windows-x86_64.zip"; sha256 = "e77d0ea1226b8b389b43f702240091249a96eea25857281f90ea24d0eb9eb969" }
                selene = @{ file = "selene-0.31.0-windows.zip"; sha256 = "c5d5d087daa8e38bd71680b2202a407e5d4bc00fd584a648dec17ef9b29a2b73" }
            }
        }
        "macos-aarch64" {
            @{
                rokit = @{ file = "rokit-1.2.0-macos-aarch64.zip"; sha256 = "eb8e6b4f8026db2b80ad0887c50f342958ecdbacbdeda2fd6028b3c4f774a3ee" }
                rojo = @{ file = "rojo-7.7.0-macos-aarch64.zip"; sha256 = "000f663eb406ec4670e1b675069a5e9fdb6e131505ff60f6a8e28bc8a97488cd" }
                stylua = @{ file = "stylua-macos-aarch64.zip"; sha256 = "92ff0889e16324801bc072692974bb67f8161e62010fc90f96c62a17f81f32c7" }
                selene = @{ file = "selene-0.31.0-macos.zip"; sha256 = "67f644e57e14ccb74a0c272bc44af0dc7909d8bdff58e4e59bb3524717da5741" }
            }
        }
        "macos-x86_64" {
            @{
                rokit = @{ file = "rokit-1.2.0-macos-x86_64.zip"; sha256 = "9643ca30421e9c3dda1f4996bb03b3a43b08dfdc17c28198843e2233e446ba10" }
                rojo = @{ file = "rojo-7.7.0-macos-x86_64.zip"; sha256 = "9bd69697ca3a0abf0ec847c779013e7315501b2d997d63d5e1766e14d49d9c66" }
                stylua = @{ file = "stylua-macos-x86_64.zip"; sha256 = "53c50a1605d0a6345d160a1a5a21db40bcf2bf9cd23c17f7c277a63a1bff3a7f" }
                selene = @{ file = "selene-0.31.0-macos.zip"; sha256 = "67f644e57e14ccb74a0c272bc44af0dc7909d8bdff58e4e59bb3524717da5741" }
            }
        }
    }

    $specifications = @(
        @{ name = "rokit"; version = "1.2.0"; owner = "rojo-rbx/rokit"; tag = "v1.2.0"; destination = Join-Path (Join-Path $Root ".tools") "rokit"; pattern = '1\.2\.0' },
        @{ name = "rojo"; version = "7.7.0"; owner = "rojo-rbx/rojo"; tag = "v7.7.0"; destination = Join-Path $payloadRoot "rojo-7.7.0"; pattern = '7\.7\.0' },
        @{ name = "stylua"; version = "2.5.2"; owner = "JohnnyMorganz/StyLua"; tag = "v2.5.2"; destination = Join-Path $payloadRoot "stylua-2.5.2"; pattern = '2\.5\.2' },
        @{ name = "selene"; version = "0.31.0"; owner = "Kampfkarren/selene"; tag = "0.31.0"; destination = Join-Path $payloadRoot "selene-0.31.0"; pattern = '0\.31\.0' }
    )
    foreach ($specification in $specifications) {
        $selectedAsset = $asset[$specification.name]
        [ordered]@{
            name = $specification.name
            version = $specification.version
            url = "https://github.com/$($specification.owner)/releases/download/$($specification.tag)/$($selectedAsset.file)"
            sha256 = $selectedAsset.sha256
            destination = $specification.destination
            binary = "$($specification.name)$binarySuffix"
            versionPattern = $specification.pattern
        }
    }
}

function Set-FoodChainExecutable {
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "FOOD_CHAIN_FILE_MISSING: $Path"
    }
    if (-not $IsWindows) {
        $mode = [IO.File]::GetUnixFileMode($Path)
        $executeMode = [IO.UnixFileMode]::UserExecute -bor [IO.UnixFileMode]::GroupExecute -bor [IO.UnixFileMode]::OtherExecute
        [IO.File]::SetUnixFileMode($Path, $mode -bor $executeMode)
    }
    return [IO.Path]::GetFullPath($Path)
}

function Get-FoodChainSha256 {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "FOOD_CHAIN_FILE_MISSING: $Path"
    }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-FoodChainGit {
    $gitName = if ($IsWindows) { "git.exe" } else { "git" }
    $git = Get-Command $gitName -ErrorAction SilentlyContinue
    if ($git) { return $git.Source }
    if ($IsWindows) {
        $fallback = "D:\Git\cmd\git.exe"
        if (Test-Path -LiteralPath $fallback -PathType Leaf) { return $fallback }
    }
    throw "FOOD_CHAIN_GIT_MISSING: git was not found"
}

function Get-FoodChainStudioExecutable {
    $override = [Environment]::GetEnvironmentVariable("ROBLOX_STUDIO_PATH", "Process")
    if (-not [string]::IsNullOrWhiteSpace($override)) {
        $overridePath = [IO.Path]::GetFullPath($override)
        if (-not (Test-Path -LiteralPath $overridePath -PathType Leaf)) {
            throw "FOOD_CHAIN_STUDIO_MISSING: ROBLOX_STUDIO_PATH does not name a file: $overridePath"
        }
        return $overridePath
    }

    if (-not $IsWindows) {
        $application = "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
        if (-not (Test-Path -LiteralPath $application -PathType Leaf)) {
            throw "FOOD_CHAIN_STUDIO_MISSING: expected $application"
        }
        return [IO.Path]::GetFullPath($application)
    }

    $running = @(Get-CimInstance Win32_Process -Filter "Name='RobloxStudioBeta.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -and (Test-Path -LiteralPath $_.ExecutablePath -PathType Leaf) } |
        Sort-Object ProcessId)
    if ($running.Count -gt 0) {
        return [IO.Path]::GetFullPath($running[0].ExecutablePath)
    }

    $versions = Join-Path $env:LOCALAPPDATA "Roblox\Versions"
    $candidates = @(Get-ChildItem -LiteralPath $versions -Filter RobloxStudioBeta.exe -File -Recurse -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc -Descending)
    if ($candidates.Count -eq 0) {
        throw "FOOD_CHAIN_STUDIO_MISSING: no Roblox-managed RobloxStudioBeta.exe was found"
    }
    return $candidates[0].FullName
}

function Get-FoodChainLocalPlaceLaunch {
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Place)

    $root = Get-FoodChainRoot
    $candidate = if ([IO.Path]::IsPathRooted($Place)) { $Place } else { Join-Path $root $Place }
    $resolved = Assert-FoodChainDescendant -Root $root -Path $candidate -FailureName "LOCAL_STUDIO_PLACE_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) { throw "LOCAL_STUDIO_PLACE_MISSING: $resolved" }
    if ([IO.Path]::GetExtension($resolved) -cne ".rbxlx") { throw "LOCAL_STUDIO_PLACE_EXTENSION_INVALID: $resolved" }
    return [ordered]@{
        executable = Get-FoodChainStudioExecutable
        arguments = @("--task", "EditFile", "--localPlaceFile", $resolved)
        place = $resolved
        placeSha256 = Get-FoodChainSha256 -Path $resolved
    }
}

function Assert-FoodChainDescendant {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$FailureName
    )
    $separator = [IO.Path]::DirectorySeparatorChar
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd($separator, [IO.Path]::AltDirectorySeparatorChar) + $separator
    $pathFull = [IO.Path]::GetFullPath($Path)
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    if (-not $pathFull.StartsWith($rootFull, $comparison)) {
        throw "${FailureName}: path escapes project root: $pathFull"
    }
    return $pathFull
}

function Write-FoodChainJson {
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$Path,
        [int]$Depth = 12
    )
    $parent = Split-Path -Parent $Path
    if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    $json = $Value | ConvertTo-Json -Depth $Depth
    [IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
}

function Get-FoodChainHead {
    param([Parameter(Mandatory)][string]$Root)
    $git = Get-FoodChainGit
    $head = (& $git -C $Root rev-parse HEAD 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $head -notmatch '^[0-9a-f]{40}$') {
        throw "FOOD_CHAIN_GIT_HEAD_MISSING: $head"
    }
    return $head
}

function Assert-FoodChainCleanHead {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Commit
    )
    if ($Commit -cnotmatch '^[0-9a-f]{40}$') {
        throw "FOOD_CHAIN_BAD_COMMIT: expected a lowercase 40-character SHA, got '$Commit'"
    }
    $head = Get-FoodChainHead -Root $Root
    if ($head -cne $Commit) {
        throw "FOOD_CHAIN_STALE_COMMIT: requested=$Commit head=$head"
    }
    $git = Get-FoodChainGit
    $status = (& $git -C $Root status --porcelain=v1 --untracked-files=all 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "FOOD_CHAIN_GIT_STATUS_FAILED: $status" }
    if ($status) { throw "FOOD_CHAIN_DIRTY_WORKTREE: $status" }
    return $head
}

function Assert-FoodChainOwnerAuthenticated {
    param([Parameter(Mandatory)][bool]$OwnerAuthenticated)
    if (-not $OwnerAuthenticated) {
        throw "OWNER_STUDIO_REAUTH_REQUIRED: Roblox Studio reports no authenticated owner profile"
    }
    return $true
}
