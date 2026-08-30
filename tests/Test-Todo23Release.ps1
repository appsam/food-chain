[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Release.Common.ps1")

$root = Get-FoodChainRoot
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) { $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Expect-Failure([string]$Name, [scriptblock]$Action, [string]$Token) {
    $message = ""
    try { & $Action } catch { $message = $_.Exception.Message }
    Add-Check $Name ($message.Contains($Token)) "expected=$Token actual=$message"
}

$commit = (& git -C $root rev-parse HEAD).Trim()
$config = Get-ReleaseJson (Join-Path $root "config/release.json")
$checklist = Get-ReleaseJson (Join-Path $root "config/user-qa-checklist.json")
Assert-DisabledReleaseConfig $config
Assert-ReleaseChecklist $checklist
Add-Check "disabled-commerce-positive" $true "null place/version/IDs, false flags, PendingExternal cloud"
Add-Check "checklist-positive" (@($checklist.items).Count -eq 11) "required external items=11"

$badCommerce = $config | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
$badCommerce.commerceEnabled = $true
Expect-Failure "commerce-enablement-refused" { Assert-DisabledReleaseConfig $badCommerce } "RELEASE_COMMERCE_MUST_REMAIN_DISABLED"
$badId = $config | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
$badId.external.developerProductId = 123
Expect-Failure "non-null-product-refused" { Assert-DisabledReleaseConfig $badId } "RELEASE_NON_NULL_EXTERNAL_ID:developerProductId"
$badChecklist = $checklist | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
$badChecklist.items[0].status = "Complete"
Expect-Failure "completed-checklist-refused" { Assert-ReleaseChecklist $badChecklist } "RELEASE_CHECKLIST_STATUS_MUST_BE_PENDING"
$duplicateChecklist = $checklist | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
$duplicateChecklist.items[1].id = $duplicateChecklist.items[0].id
Expect-Failure "duplicate-checklist-refused" { Assert-ReleaseChecklist $duplicateChecklist } "RELEASE_CHECKLIST_DUPLICATE_ID"
Expect-Failure "publish-refused" { & (Join-Path $root "scripts/release.ps1") -Action PublishPreflight -Commit $commit | Out-Null } "RELEASE_PUBLICATION_REFUSED"
Expect-Failure "freeze-before-manifest-refused" { & (Join-Path $root "scripts/release.ps1") -Action Freeze -Commit $commit -BuildPath (Join-Path $root "build/food-chain.rbxlx") -ManifestPath (Join-Path $root "build/release-manifest.json") -CandidatePath (Join-Path $root ".tmp/forbidden-frozen") | Out-Null } "RELEASE_PREMANIFEST_FREEZE_REFUSED"

$fixtureRoot = Join-Path $root ".tmp/task23-focused-$([Guid]::NewGuid().ToString('N'))"
try {
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $candidate = Join-Path $fixtureRoot "studio-candidate"
    New-Item -ItemType Directory -Path $candidate | Out-Null
    $candidateBuild = Join-Path $candidate "food-chain.rbxlx"
    [IO.File]::WriteAllText($candidateBuild, "candidate-bytes", [Text.UTF8Encoding]::new($false))
    $tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    $identity = [ordered]@{schemaVersion=1;rcSha=$commit;treeSha=$tree;lane="task-23";placeSha256=("0"*64);placeBytes=(Get-Item $candidateBuild).Length;manifestPresent=$false;isFrozenCandidate=$false}
    Write-FoodChainJson $identity (Join-Path $candidate "identity.json") 20
    Expect-Failure "candidate-substitution-refused" { Assert-StudioCandidateIdentity -CandidatePath $candidateBuild -Commit $commit -TreeSha $tree | Out-Null } "RELEASE_STUDIO_CANDIDATE_HASH_MISMATCH"

    if (-not $IsWindows) { & chmod 444 $candidateBuild; & chmod 755 $candidate }
    Expect-Failure "writable-candidate-directory-refused" { Assert-ReadOnlyDirectory -Path $candidate } "RELEASE_CANDIDATE_DIRECTORY_WRITABLE"

    $summaryOnly = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=("0"*64);lane="task-23";cases=@([ordered]@{expectedPlayers=6;processSeconds=1;result=[ordered]@{projectErrors=0}},[ordered]@{expectedPlayers=8;processSeconds=1;result=[ordered]@{projectErrors=0}});catalog=@("gadgets")} | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
    Expect-Failure "summary-only-catalog-refused" { Assert-StudioCatalogEvidence -Report $summaryOnly -Commit $commit -TreeSha $tree -PlaceSha256 ("0"*64) | Out-Null } "RELEASE_STUDIO_CATALOG_RAW_MISSING"

    $partialReplay = [ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;negativeCount=23;entries=@([ordered]@{fixture="malformed-input";rejected=$true})} | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
    Expect-Failure "non-invoked-negative-ledger-refused" { Assert-ReleaseNegativeReplay -Report $partialReplay -Commit $commit | Out-Null } "RELEASE_NEGATIVE_REPLAY_COUNT_INVALID"

    $orderedEnvelope = [ordered]@{status="PASS";terminal=$true;interrupted=$false;cleanupClosed=$true;attempts=@([ordered]@{status="PASS"})}
    $orderedAccepted = $true
    try { Assert-ReleaseEvidenceEnvelope $orderedEnvelope } catch { $orderedAccepted = $false }
    Add-Check "ordered-runtime-report-accepted" $orderedAccepted "release scripts emit ordered dictionaries before JSON serialization"
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) {
        if (-not $IsWindows) { & chmod -R u+w $fixtureRoot }
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
}

$failed = @($checks | Where-Object {-not $_.passed})
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};rcSha=$commit;lane="task-23";checks=@($checks);failures=@($failed|ForEach-Object{$_.name});capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPORT_OUTSIDE_ROOT") 40 }
$result | ConvertTo-Json -Depth 40
if ($failed.Count -gt 0) { exit 1 }
