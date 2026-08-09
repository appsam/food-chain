[CmdletBinding()]
param([string]$ReportPath = ".omo/evidence/todo-9/debug-macos-place-zero/green/launcher-contract.json")
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "../scripts/Bootstrap.Common.ps1")
$root = Get-FoodChainRoot
$place = Join-Path $root "build/food-chain.rbxlx"
$launch = Get-FoodChainLocalPlaceLaunch -Place $place
$expectedArgs = @("--task", "EditFile", "--localPlaceFile", [IO.Path]::GetFullPath($place))
if ((@($launch.arguments) -join "|") -cne ($expectedArgs -join "|")) { throw "LOCAL_PLACE_ARGUMENTS_INVALID" }
if (@($launch.arguments) -contains "--file" -or @($launch.arguments) -contains "0") { throw "LOCAL_PLACE_CLOUD_FALLBACK_PRESENT" }
if ($launch.placeSha256 -cne (Get-FoodChainSha256 -Path $place)) { throw "LOCAL_PLACE_HASH_MISMATCH" }
$result = [ordered]@{ status="PASS"; executable=$launch.executable; arguments=@($launch.arguments); place=$launch.place; placeSha256=$launch.placeSha256; cloudFallback=$false; capturedAt=[DateTimeOffset]::Now.ToString("o") }
Write-FoodChainJson -Value $result -Path (Join-Path $root $ReportPath)
$result | ConvertTo-Json -Depth 8
