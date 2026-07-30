Set-StrictMode -Version Latest

function Get-FoodChainRoot {
    $root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
    if ($root.TrimEnd("\") -cne "D:\develop\game\roblox") {
        throw "FOOD_CHAIN_ROOT_MISMATCH: expected D:\develop\game\roblox, got $root"
    }
    return $root.TrimEnd("\")
}

function Get-FoodChainSha256 {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "FOOD_CHAIN_FILE_MISSING: $Path"
    }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-FoodChainGit {
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($git) { return $git.Source }
    $fallback = "D:\Git\cmd\git.exe"
    if (Test-Path -LiteralPath $fallback -PathType Leaf) { return $fallback }
    throw "FOOD_CHAIN_GIT_MISSING: git.exe was not found"
}

function Get-FoodChainStudioExecutable {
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

function Assert-FoodChainDescendant {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$FailureName
    )
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd("\") + "\"
    $pathFull = [IO.Path]::GetFullPath($Path)
    if (-not $pathFull.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
        throw "${FailureName}: path escapes D-local root: $pathFull"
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
