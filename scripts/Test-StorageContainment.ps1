[CmdletBinding()]
param(
    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
if (-not $OutputPath) { $OutputPath = Join-Path $root ".omo\start-work\artifacts\todo-1\storage-audit.json" }
$OutputPath = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
$preflightPath = Join-Path $root ".omo\start-work\artifacts\todo-1\preflight.json"
$preflight = Get-Content -LiteralPath $preflightPath -Raw | ConvertFrom-Json

function Get-Snapshot {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        return [ordered]@{ path = $Path.Replace("\", "/"); kind = "missing"; topLevelChildren = @() }
    }
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        return [ordered]@{ path = $Path.Replace("\", "/"); kind = "file"; topLevelChildren = @(); sha256 = Get-FoodChainSha256 -Path $Path }
    }
    $children = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
    return [ordered]@{ path = $Path.Replace("\", "/"); kind = "directory"; topLevelChildren = $children }
}

$cPaths = @(
    "C:\Users\sdj11\.rokit",
    "C:\Users\sdj11\AppData\Local\Rokit",
    "C:\Users\sdj11\.cache\rokit",
    "C:\Users\sdj11\AppData\Local\Roblox\Versions",
    "C:\Users\sdj11\AppData\Local\Roblox\Downloads",
    "C:\Users\sdj11\AppData\Local\Roblox\logs",
    "C:\Users\sdj11\AppData\Local\Roblox\mcp.bat"
)
$after = @($cPaths | ForEach-Object { Get-Snapshot -Path $_ })
$unauthorized = [System.Collections.Generic.List[object]]::new()
foreach ($path in @("C:\Users\sdj11\.rokit", "C:\Users\sdj11\AppData\Local\Rokit", "C:\Users\sdj11\.cache\rokit")) {
    $beforeEntry = @($preflight.cToolCacheSnapshots | Where-Object { $_.path.Replace("\", "/") -ieq $path.Replace("\", "/") })
    $afterEntry = @($after | Where-Object { $_.path -ieq $path.Replace("\", "/") })
    if ($beforeEntry.Count -eq 1 -and $beforeEntry[0].kind -ceq "missing" -and $afterEntry.Count -eq 1 -and $afterEntry[0].kind -cne "missing") {
        $unauthorized.Add([ordered]@{ path = $path; reason = "new tool/cache location outside D" })
    }
}

$requiredDLocal = @(
    (Join-Path $root ".tools"),
    (Join-Path $root ".cache"),
    (Join-Path $root ".tmp"),
    (Join-Path $root "build"),
    (Join-Path $root ".omo\start-work\artifacts\todo-1")
)
$dLocal = @($requiredDLocal | ForEach-Object {
    [ordered]@{ path = [IO.Path]::GetFullPath($_); exists = Test-Path -LiteralPath $_; descendant = [IO.Path]::GetFullPath($_).StartsWith($root + "\", [StringComparison]::OrdinalIgnoreCase) }
})

$result = [ordered]@{
    schemaVersion = 1
    capturedAt = [DateTimeOffset]::Now.ToString("o")
    status = if ($unauthorized.Count -eq 0 -and @($dLocal | Where-Object { -not $_.exists -or -not $_.descendant }).Count -eq 0) { "PASS" } else { "FAIL" }
    root = $root
    baselinePath = $preflightPath
    before = $preflight.cToolCacheSnapshots
    after = $after
    dLocalRoots = $dLocal
    newUnauthorizedOutsideD = @($unauthorized)
    allowedVendorExceptions = @(
        "C:\Users\sdj11\AppData\Local\Roblox\Versions",
        "C:\Users\sdj11\AppData\Local\Roblox\Downloads",
        "C:\Users\sdj11\AppData\Local\Roblox\logs",
        "C:\Users\sdj11\AppData\Local\Roblox\mcp.bat",
        "current Codex/VS Code binaries and control metadata",
        "normal operating-system logs"
    )
}
Write-FoodChainJson -Value $result -Path $OutputPath
$result | ConvertTo-Json -Depth 15
if ($result.status -cne "PASS") { exit 1 }
