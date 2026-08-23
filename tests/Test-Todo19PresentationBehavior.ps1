[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$config = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Presentation/PresentationConfig.luau") -Raw
$builder = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/PresentationWorldBuilder.luau") -Raw
$controller = Get-Content -LiteralPath (Join-Path $root "src/StarterPlayer/StarterPlayerScripts/Controllers/PresentationController.luau") -Raw
$worldConfig = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/WorldConfig.luau") -Raw
$altarBuilder = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/AltarWorldBuilder.luau") -Raw
$arenaBuilder = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/ArenaWorldBuilder.luau") -Raw
$hud = Get-Content -LiteralPath (Join-Path $root "src/StarterGui/App/HudView.luau") -Raw
$layout = Get-Content -LiteralPath (Join-Path $root "src/StarterGui/App/Layout.luau") -Raw
$clientMain = Get-Content -LiteralPath (Join-Path $root "src/StarterPlayer/StarterPlayerScripts/ClientMain.client.luau") -Raw
$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()
function Add-BehaviorCheck([string]$Name, [bool]$Passed, [string]$Observable) {
    $checks.Add([ordered]@{ name = $Name; passed = $Passed; observable = $Observable })
    if (-not $Passed) { $failures.Add($Name) }
}

$shapes = @("Enum.PartType.Ball", "Enum.PartType.Block", "Enum.PartType.Cylinder")
$missingShapes = @($shapes | Where-Object { $config -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "shape-distinct-silhouettes" ($missingShapes.Count -eq 0 -and ([regex]::Matches($config, 'body\s*=\s*Vector3\.new').Count -ge 3)) "missing=$($missingShapes -join ',') bodyTokens=$([regex]::Matches($config, 'body\s*=\s*Vector3\.new').Count)"

$qualityMarkers = @("setViewport", "applyQuality", "decorativeDensity", "DetailLevel")
$missingQuality = @($qualityMarkers | Where-Object { ($controller + $builder) -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "quality-applied-to-rendering" ($missingQuality.Count -eq 0) "missing=$($missingQuality -join ',')"

$accessibilityMarkers = @("FoodChainApp", "ColorAssist", "ReducedMotion", "ColorAssistOnly", "billboard.Enabled")
$missingAccessibility = @($accessibilityMarkers | Where-Object { ($controller + $builder) -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "accessibility-applied-to-rendering" ($missingAccessibility.Count -eq 0) "missing=$($missingAccessibility -join ',')"

$reducedMotionPatterns = @(
    'if\s+reducedMotion\s+then\s+Config\.Quality\.ReducedMotion\.transitionSeconds',
    'if\s+transitionSeconds\s*<=\s*0\s+then',
    'task\.delay\(transitionSeconds'
)
$missingReducedMotion = @($reducedMotionPatterns | Where-Object { $controller -notmatch $_ })
$zeroTransitionToken = $config -match 'ReducedMotion\s*=\s*table\.freeze\(\{\s*transitionSeconds\s*=\s*0'
Add-BehaviorCheck "reduced-motion-removes-feedback-transition" ($zeroTransitionToken -and $missingReducedMotion.Count -eq 0) "zeroTransitionToken=$zeroTransitionToken missing=$($missingReducedMotion -join ',')"

$eventMarkers = @("FoodChainCraftResult", "FoodChainCombatResult", "FoodChainGadgetResult", "OnClientEvent", "FoodChainClaimReceiptCount", "ScoreAwarded")
$missingEvents = @($eventMarkers | Where-Object { $controller -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "feedback-wired-to-client-events" ($missingEvents.Count -eq 0) "missing=$($missingEvents -join ',')"

$telegraphMarkers = @("GetInstanceAddedSignal", "ServerOwnedGadget", "ArenaBoundary", "SelectionBox", "FoodChainRoundDeadline", "RunService.Heartbeat", "ArenaTelegraph")
$missingTelegraphs = @($telegraphMarkers | Where-Object { $controller -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "telegraphs-bound-to-lifecycle" ($missingTelegraphs.Count -eq 0) "missing=$($missingTelegraphs -join ',')"

$fallbackMarkers = @("HapticService", "VibrationMotor.Small", "Config.Haptics")
$missingFallback = @($fallbackMarkers | Where-Object { $controller -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "empty-audio-haptic-fallback" ($missingFallback.Count -eq 0) "missing=$($missingFallback -join ',')"

Add-BehaviorCheck "sector-label-offset-consumed" ($builder -match "Config\.Geometry\.labelOffset") "labelOffsetConsumed=$($builder -match 'Config\.Geometry\.labelOffset')"

$identityReadable = $config -match 'identityLabelTextSize\s*=\s*(4[0-9]|[5-9][0-9])' `
    -and $config -match 'identityLabelMaxDistance\s*=\s*(8[0-9]{2}|[9][0-9]{2}|[1-9][0-9]{3,})' `
    -and $config -match 'motifScale\s*=\s*1\.[5-9]' `
    -and $builder -match 'sector\.Wayfinding' `
    -and $builder -match 'string\.find\(text, "\\n"'
Add-BehaviorCheck "sector-identity-camera-readable" $identityReadable "largeLabel=$($config -match 'identityLabelTextSize') maxDistance=$($config -match 'identityLabelMaxDistance') wayfinding=$($builder -match 'sector\.Wayfinding')"

$motifGeometryPreserved = $config -match 'motifScale\s*=\s*1\.[5-9]' `
    -and $builder -match 'local function buildLandmarkMotif' `
    -and $builder -match 'buildLandmarkMotif\(model, sector, frame\)'
Add-BehaviorCheck "sector-motif-geometry-preserved" $motifGeometryPreserved "motifScale=$($config -match 'motifScale\s*=\s*1\.[5-9]') motifBuilder=$($builder -match 'local function buildLandmarkMotif') motifConsumer=$($builder -match 'buildLandmarkMotif\(model, sector, frame\)')"

$physicalSectorSigns = $config -match 'sectorSignPanelSize\s*=\s*Vector3\.new' `
    -and $config -match 'sectorSignCanvasSize\s*=\s*Vector2\.new' `
    -and $builder -match 'local function buildSectorSign' `
    -and $builder -match 'SectorSignPanel' `
    -and $builder -match 'SectorIdentitySignPanel' `
    -and $builder -match 'Instance\.new\("SurfaceGui"\)' `
    -and $builder -match 'surfaceGui\.Face\s*=\s*Enum\.NormalId\.Front' `
    -and $builder -match 'backSurface\.Face\s*=\s*Enum\.NormalId\.Back' `
    -and $builder -match 'buildPhysicalText\(' `
    -and $builder -match 'block:SetAttribute\("PhysicalGlyph", true\)' `
    -and $builder -match 'signTitle\.Text\s*=\s*sector\.Label' `
    -and $builder -match 'signWayfinding\.Text\s*=\s*sector\.Wayfinding' `
    -and $builder -match 'buildSectorSign\(model, sector\)'
Add-BehaviorCheck "sector-identity-physical-camera-facing-sign-panels" $physicalSectorSigns "panelToken=$($config -match 'sectorSignPanelSize\s*=\s*Vector3\.new') canvasToken=$($config -match 'sectorSignCanvasSize\s*=\s*Vector2\.new') physicalPanel=$($builder -match 'SectorIdentitySignPanel') surfaceGui=$($builder -match 'Instance\.new\("SurfaceGui"\)') frontFace=$($builder -match 'surfaceGui\.Face\s*=\s*Enum\.NormalId\.Front') title=$($builder -match 'signTitle\.Text\s*=\s*sector\.Label') wayfinding=$($builder -match 'signWayfinding\.Text\s*=\s*sector\.Wayfinding') consumer=$($builder -match 'buildSectorSign\(model, sector\)')"

$forbiddenWorldColorConstructors = [regex]::Matches(($worldConfig + "`n" + $altarBuilder + "`n" + $arenaBuilder), 'Color3\.(fromRGB|new)')
$semanticWorldTokens = $config -match 'local World = table\.freeze' `
    -and $worldConfig -match 'Presentation\.World' `
    -and $altarBuilder -match 'Presentation\.Colors\.altarPlatform' `
    -and $arenaBuilder -match 'Presentation\.Geometry\.arenaBoundarySize'
Add-BehaviorCheck "semantic-world-presentation-tokens" ($forbiddenWorldColorConstructors.Count -eq 0 -and $semanticWorldTokens) "directColorConstructors=$($forbiddenWorldColorConstructors.Count) semanticConsumers=$semanticWorldTokens"

$launchLive = $config -match 'renderMode\s*=\s*"live-procedural-screen-card"' `
    -and $hud -match 'buildLaunchCard' `
    -and $hud -match 'Presentation\.Launch\.title' `
    -and $hud -match 'Presentation\.Launch\.tagline'
Add-BehaviorCheck "live-launch-card-copy" $launchLive "liveSurface=$($hud -match 'buildLaunchCard') requiredCopy=$($hud -match 'Presentation\.Launch\.tagline')"

$mobileCopyBacking = $hud -match 'local function workflowCopy' `
    -and [regex]::Matches($hud, 'workflowCopy\(').Count -ge 3 `
    -and $hud -match '`\{id\}\.backing`' `
    -and $hud -match 'Tokens\.Colors\.surfaceQuiet' `
    -and $hud -match 'Tokens\.Colors\.text'
Add-BehaviorCheck "mobile-utility-copy-contrast-backing" $mobileCopyBacking "backing=$($hud -match 'workflowCopy') highContrastText=$($hud -match 'Tokens\.Colors\.text')"

$desktopPresentationBaseline = $config -match 'sectorSignTitleTextSize\s*=\s*(9[2-9]|[1-9][0-9]{2,})' `
    -and $builder -match 'signTitle\.Text\s*=\s*sector\.Label' `
    -and $builder -match 'buildLandmarkMotif\(model, sector, frame\)' `
    -and $mobileCopyBacking
Add-BehaviorCheck "desktop-sector-and-mobile-hud-baseline" $desktopPresentationBaseline "desktopTitle=$($config -match 'sectorSignTitleTextSize\s*=\s*(9[2-9]|[1-9][0-9]{2,})') motifs=$($builder -match 'buildLandmarkMotif\(model, sector, frame\)') hudBacking=$mobileCopyBacking"

$largePhonePanel = $config -match 'sectorSignPanelSize\s*=\s*Vector3\.new\((5[8-9]|[6-9][0-9]),\s*(3[0-9]|[4-9][0-9])'
$largePhoneTitle = $config -match 'sectorSignTitleTextSize\s*=\s*(11[2-9]|1[2-9][0-9]|[2-9][0-9]{2,})'
$largePhoneWayfinding = $config -match 'sectorSignWayfindingTextSize\s*=\s*(4[8-9]|[5-9][0-9]|[1-9][0-9]{2,})'
$phoneReadablePresentation = $largePhonePanel `
    -and $largePhoneTitle `
    -and $largePhoneWayfinding `
    -and $builder -match 'MandatoryWarningPanel' `
    -and $builder -match 'buildMandatoryWarningPanel\(' `
    -and $builder -match 'Config\.Telegraphs\.TrapWarning\.WarningLabel'
Add-BehaviorCheck "phone-readable-sector-and-warning-panels" $phoneReadablePresentation "largePanel=$largePhonePanel title112=$largePhoneTitle wayfinding48=$largePhoneWayfinding warningPanel=$($builder -match 'MandatoryWarningPanel')"

$unclutteredAltarTrap = $config -match 'trapWitnessPosition\s*=\s*Vector3\.new\((6[8-9]|7[0-9]),\s*0\.12,\s*(6[8-9]|7[0-9])\)' `
    -and $builder -match 'TrapWarningPanel' `
    -and $builder -match 'WarningPanelSurface'
Add-BehaviorCheck "altar-trap-warning-regions-separated" $unclutteredAltarTrap "trapSeparated=$($config -match 'trapWitnessPosition\s*=\s*Vector3\.new\((6[8-9]|7[0-9]),\s*0\.12,\s*(6[8-9]|7[0-9])\)') physicalWarning=$($builder -match 'TrapWarningPanel')"

$launchVisibleAtBoot = $clientMain -match 'local preview\s*=\s*previewForReplicatedPhase\(\)' `
    -and $clientMain -match 'return PreviewState\.waiting\(\)' `
    -and $clientMain -match 'preview\s*=\s*previewForReplicatedPhase\(\)' `
    -and $hud -match 'if preview\.globalPhase == "WAITING_FOR_6" then\s+buildLaunchCard\(parent, report\)'
Add-BehaviorCheck "launch-copy-visible-in-first-waiting-viewport" $launchVisibleAtBoot "phaseAwareBoot=$($clientMain -match 'local preview\s*=\s*previewForReplicatedPhase\(\)') waitingFallback=$($clientMain -match 'return PreviewState\.waiting\(\)') liveMount=$($hud -match 'buildLaunchCard\(parent, report\)')"

$launchResponsiveAfterCameraSwap = $hud -match 'card\.AnchorPoint\s*=\s*Vector2\.new\(0\.5,\s*0\.5\)' `
    -and $hud -match 'card\.Position\s*=\s*UDim2\.fromScale\(0\.5,\s*0\.5\)' `
    -and $clientMain -match 'workspace:GetPropertyChangedSignal\("CurrentCamera"\)' `
    -and $clientMain -match 'viewportConnection\s*=\s*nextCamera:GetPropertyChangedSignal\("ViewportSize"\)'
Add-BehaviorCheck "launch-card-centers-after-device-camera-swap" $launchResponsiveAfterCameraSwap "centered=$($hud -match 'card\.Position\s*=\s*UDim2\.fromScale') cameraRebound=$($clientMain -match 'workspace:GetPropertyChangedSignal\("CurrentCamera"\)')"

$hudContainmentAfterSimulatorSwap = $clientMain -match 'task\.delay\(1,\s*viewportChanged\)' `
    -and $clientMain -match 'task\.delay\(3,\s*viewportChanged\)' `
    -and $layout -match 'safeRect\.height\s*<\s*300' `
    -and $clientMain -match 'GetPropertyChangedSignal\("ViewportSize"\):Connect\(viewportChanged\)[\s\S]*mountForViewport\(\)[\s\S]*PresentationController\.start\(\)' `
    -and $hud -match 'report\.regions\.score\.x\s*-\s*phaseRect\.x\s*-\s*12'
Add-BehaviorCheck "hud-contained-after-device-simulator-swap" $hudContainmentAfterSimulatorSwap "compactSafeHeight=$($layout -match 'safeRect\.height\s*<\s*300') settledRemounts=$($clientMain -match 'task\.delay\(1,\s*viewportChanged\)' -and $clientMain -match 'task\.delay\(3,\s*viewportChanged\)') phaseScoreGap=$($hud -match 'report\.regions\.score\.x\s*-\s*phaseRect\.x\s*-\s*12')"

$readabilityMarkers = @(
    'Label = "RAW INGREDIENT"',
    'Label = "CRAFTED RECIPE"',
    'Label = "UTILITY GADGET"',
    'WarningLabel = "TRAP — KEEP CLEAR"',
    'WarningLabel = "ARENA EDGE — MOVES INWARD"',
    'FootprintRail',
    'AltarFace',
    'ArenaShrinkLabel'
)
$missingReadability = @($readabilityMarkers | Where-Object { ($config + $builder + $controller) -notmatch [regex]::Escape($_) })
Add-BehaviorCheck "distance-readable-grouped-forms" ($missingReadability.Count -eq 0) "missing=$($missingReadability -join ',')"

$explicitCueMetadata = $config -match 'playback\s*=\s*"local-safe-haptic"' -and $controller -match 'cue\.playback\s*==\s*"local-safe-haptic"'
Add-BehaviorCheck "explicit-local-safe-audio-cues" $explicitCueMetadata "configMetadata=$($config -match 'playback\s*=\s*"local-safe-haptic"') controllerFallback=$($controller -match 'cue\.playback\s*==\s*"local-safe-haptic"')"

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    suite = "todo19-presentation-behavior"
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    checks = @($checks)
    failures = @($failures)
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
if ($ReportPath) { Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO19_BEHAVIOR_REPORT_OUTSIDE_ROOT") -Depth 20 }
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
