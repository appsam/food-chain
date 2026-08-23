[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-ContractCheck([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add($Name) }
}

function Read-Text([string]$RelativePath) {
    $path = Join-Path $root $RelativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return "" }
    return Get-Content -LiteralPath $path -Raw
}

$manifestPath = Join-Path $root "assets/manifest.json"
$manifestText = Read-Text "assets/manifest.json"
$presentationText = Read-Text "src/ReplicatedStorage/Shared/Presentation/PresentationConfig.luau"
$controllerText = Read-Text "src/StarterPlayer/StarterPlayerScripts/Controllers/PresentationController.luau"
$builderText = Read-Text "src/ServerScriptService/World/PresentationWorldBuilder.luau"
$hudText = Read-Text "src/StarterGui/App/HudView.luau"
$launchText = Read-Text "assets/launch-art.json"
$worldPresentationText = $presentationText + "`n" + $builderText

$manifestValid = $false
$manifestCount = 0
$localArtifactsValid = $false
$opaquePaths = @()
if ($manifestText) {
    try {
        $manifest = $manifestText | ConvertFrom-Json
        $manifestCount = @($manifest.assets).Count
        $manifestValid = $manifest.schemaVersion -eq 1 -and $manifestCount -ge 12
        $opaquePaths = @($manifest.assets | Where-Object { [string]$_.path -like "generated://*" } | ForEach-Object { $_.key })
        $localArtifactEntries = @($manifest.assets | Where-Object { $_.kind -in @("live-procedural-launch-surface", "local-safe-audio-cue") })
        $localArtifactsValid = $localArtifactEntries.Count -ge 6 -and @($localArtifactEntries | Where-Object {
            $candidate = Join-Path $root ([string]$_.path).Split('#')[0]
            -not (Test-Path -LiteralPath $candidate -PathType Leaf)
        }).Count -eq 0
    } catch { $manifestValid = $false }
}
Add-ContractCheck "asset-manifest" $manifestValid "path=$manifestPath assets=$manifestCount"
Add-ContractCheck "reviewable-local-presentation-artifacts" ($opaquePaths.Count -eq 0 -and $localArtifactsValid) "opaque=$($opaquePaths -join ',') localArtifactsValid=$localArtifactsValid"

$launchSurfaceValid = $false
try {
    $launch = $launchText | ConvertFrom-Json
    $requiredCopy = @($launch.'live-surface'.requiredCopy)
    $launchSurfaceValid = $launch.schemaVersion -eq 2 `
        -and $launch.'live-surface'.renderMode -ceq "live-procedural-screen-card" `
        -and $requiredCopy -contains "FOOD CHAIN" `
        -and $requiredCopy -contains "COLLECT • CRAFT • CONTEST" `
        -and $hudText -match 'buildLaunchCard' `
        -and $hudText -match 'Presentation\.Launch\.title' `
        -and $hudText -match 'Presentation\.Launch\.tagline'
} catch { $launchSurfaceValid = $false }
Add-ContractCheck "rendered-live-launch-surface" $launchSurfaceValid "renderMode=live-procedural-screen-card requiredCopy=FOOD_CHAIN/COLLECT_CRAFT_CONTEST"

$sectorIds = @("TIDE_SHELF", "SUN_QUARRY", "MOSS_BASIN", "EMBER_RUINS")
$missingSectors = @($sectorIds | Where-Object { $worldPresentationText -notmatch [regex]::Escape($_) })
Add-ContractCheck "original-sector-identity" ($missingSectors.Count -eq 0) "missing=$($missingSectors -join ',')"

$requiredSilhouettes = @("IngredientSilhouette", "RecipeSilhouette", "GadgetSilhouette")
$missingSilhouettes = @($requiredSilhouettes | Where-Object { $worldPresentationText -notmatch [regex]::Escape($_) })
Add-ContractCheck "gameplay-silhouettes" ($missingSilhouettes.Count -eq 0) "missing=$($missingSilhouettes -join ',')"

$requiredTelegraphs = @("TrapWarning", "ArenaBoundary", "HitFeedback", "ScoreFeedback", "CraftFeedback")
$missingTelegraphs = @($requiredTelegraphs | Where-Object { $presentationText -notmatch [regex]::Escape($_) })
Add-ContractCheck "mandatory-telegraph-observables" ($missingTelegraphs.Count -eq 0) "missing=$($missingTelegraphs -join ',')"

$requiredModes = @("DesktopHigh", "MobileLow", "ColorAssist", "ReducedMotion")
$missingModes = @($requiredModes | Where-Object { $presentationText -notmatch [regex]::Escape($_) })
Add-ContractCheck "effect-quality-accessibility" ($missingModes.Count -eq 0) "missing=$($missingModes -join ',')"

$requiredAudio = @("Pickup", "CraftComplete", "TrapArmed", "HitConfirmed", "ScoreAwarded")
$missingAudio = @($requiredAudio | Where-Object { $controllerText -notmatch [regex]::Escape($_) })
Add-ContractCheck "spatial-audio-hooks" ($missingAudio.Count -eq 0) "missing=$($missingAudio -join ',')"

$authoritySafe = $controllerText -match "PresentationOnly" -and $controllerText -match "never authoritative"
Add-ContractCheck "presentation-nonauthority" $authoritySafe "presentationOnly=$($controllerText -match 'PresentationOnly') authorityDisclaimer=$($controllerText -match 'never authoritative')"

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    suite = "todo19-presentation-contract"
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    checks = @($checks)
    failures = @($failures)
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO19_REPORT_OUTSIDE_ROOT") -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
