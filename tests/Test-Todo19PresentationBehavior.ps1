[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$config = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Presentation/PresentationConfig.luau") -Raw
$builder = Get-Content -LiteralPath (Join-Path $root "src/ServerScriptService/World/PresentationWorldBuilder.luau") -Raw
$controller = Get-Content -LiteralPath (Join-Path $root "src/StarterPlayer/StarterPlayerScripts/Controllers/PresentationController.luau") -Raw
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
