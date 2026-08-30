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

$qaSource = Get-Content -LiteralPath (Join-Path $root "scripts/qa.ps1") -Raw
$verifySource = Get-Content -LiteralPath (Join-Path $root "scripts/verify-release.ps1") -Raw
$replaySource = Get-Content -LiteralPath (Join-Path $root "scripts/Invoke-ReleaseReplay.ps1") -Raw
$serverHarness = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/StudioMultiplayerHarness.server.luau") -Raw
$clientHarness = Get-Content -LiteralPath (Join-Path $root "tests/bootstrap/BootstrapClientReady.client.luau") -Raw
Add-Check "release-replay-cli-contract" ($qaSource.Contains('"release-replay"') -and $qaSource.Contains('"studio-catalog"')) "both suites routed"
Add-Check "read-only-verifier-contract" ($verifySource.Contains('RELEASE_VERIFY_OUTPUT_INSIDE_CANDIDATE') -and $verifySource.Contains('RELEASE_VERIFY_SELF_HASH_CYCLE') -and $verifySource.Contains('RELEASE_VERIFY_MUTATION_DETECTED')) "non-mutating/cycle guards present"
Add-Check "premanifest-does-not-read-manifest" (-not $replaySource.Contains('Get-ReleaseJson (Join-Path $root "build/release-manifest.json")')) "manifest presence is guarded but content is never read"
Add-Check "exact-entry-count-contract" ($replaySource.Contains('$task -le 23') -and $replaySource.Contains('expectedPositiveCount=23') -and $replaySource.Contains('expectedNegativeCount=23')) "23 positive and 23 negative"
Add-Check "task23-shared-oracle-routing" ($serverHarness.Contains('^task2[23]%-%a+%-%d+') -and $clientHarness.Contains('^task2[23]%-%a+%-%d+')) "task22 and task23 labels enter the unchanged full-round oracle path"

$failed = @($checks | Where-Object {-not $_.passed})
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};rcSha=$commit;lane="task-23";checks=@($checks);failures=@($failed|ForEach-Object{$_.name});capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPORT_OUTSIDE_ROOT") 40 }
$result | ConvertTo-Json -Depth 40
if ($failed.Count -gt 0) { exit 1 }
