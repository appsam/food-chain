[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Release.Common.ps1")

$root = Get-FoodChainRoot
$commit = (& git -C $root rev-parse HEAD).Trim()
$tree = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
$fixtureRoot = Join-Path $root ".tmp/todo23-integration-$([Guid]::NewGuid().ToString('N'))"
$checks = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) { $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }
function Expect-Failure([string]$Name, [scriptblock]$Action, [string]$Token) {
    $message = ""; try { & $Action } catch { $message = $_.Exception.Message }
    Add-Check $Name ($message.Contains($Token)) "expected=$Token actual=$message"
}
try {
    New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
    $build = Join-Path $fixtureRoot "food-chain.rbxlx"
    [IO.File]::WriteAllText($build, '<roblox version="4"/>', [Text.UTF8Encoding]::new($false))
    $candidate = Join-Path $fixtureRoot "candidate-without-premanifest"
    Expect-Failure "candidate-before-premanifest-refused" { & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -CandidatePath $candidate | Out-Null } "RELEASE_ARGUMENT_REQUIRED:PremanifestPath"
    $artifacts = [System.Collections.Generic.List[string]]::new()
    $positive = [System.Collections.Generic.List[object]]::new()
    $negative = [System.Collections.Generic.List[object]]::new()
    foreach ($task in 1..23) {
        $positiveArtifact = Join-Path $fixtureRoot ("positive-{0:D2}.txt" -f $task)
        $negativeArtifact = Join-Path $fixtureRoot ("negative-{0:D2}.txt" -f $task)
        [IO.File]::WriteAllText($positiveArtifact, "positive-$task", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($negativeArtifact, "negative-$task", [Text.UTF8Encoding]::new($false))
        $artifacts.Add($positiveArtifact); $artifacts.Add($negativeArtifact)
        $positive.Add([ordered]@{task=$task;status="PASS";criterion="fixture";invocation="fixture-$task";observable="executed";artifact=$positiveArtifact})
        $negative.Add([ordered]@{task=$task;status="EXPECTED_FAILURE";fixture="fixture-$task";rejected=$true;expectedFailure="EXPECTED";capturedFailure="EXPECTED";invocation="fixture-$task";artifact=$negativeArtifact})
    }
    $premanifest = Join-Path $fixtureRoot "premanifest-positive.json"
    $negativePath = Join-Path $fixtureRoot "premanifest-negative.json"
    $placeHash = Get-FoodChainSha256 $build
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;lane="task-23";phase="premanifest";manifestRead=$false;manifestPresent=$false;mappedTaskCount=23;positiveCount=23;failures=@();entries=@($positive)}) $premanifest 60
    Write-FoodChainJson ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;treeSha=$tree;placeSha256=$placeHash;lane="task-23";phase="premanifest";negativeCount=23;entries=@($negative)}) $negativePath 60
    $validCandidate = Join-Path $fixtureRoot "candidate-with-closed-premanifest"
    $created = & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -PremanifestPath $premanifest -CandidatePath $validCandidate | ConvertFrom-Json
    Add-Check "closed-premanifest-candidate-accepted" ($created.status -ceq "PASS" -and (Test-Path -LiteralPath (Join-Path $validCandidate "identity.json") -PathType Leaf)) "status=$($created.status) candidate=$validCandidate"
    if (-not $IsWindows) { & chmod -R u+w $validCandidate }
    Remove-Item -LiteralPath $validCandidate -Recurse -Force
    Remove-Item -LiteralPath $artifacts[0] -Force
    Expect-Failure "premanifest-missing-child-refused" { & (Join-Path $root "scripts/release.ps1") -Action CreateStudioCandidate -Commit $commit -BuildPath $build -PremanifestPath $premanifest -CandidatePath (Join-Path $fixtureRoot "candidate-with-missing-child") | Out-Null } "RELEASE_EVIDENCE_CHILD_MISSING"
} finally {
    if (Test-Path -LiteralPath $fixtureRoot) { if (-not $IsWindows) { & chmod -R u+w $fixtureRoot }; Remove-Item -LiteralPath $fixtureRoot -Recurse -Force }
}
$failed = @($checks | Where-Object { -not $_.passed })
$result = [ordered]@{schemaVersion=1;status=if($failed.Count -eq 0){"PASS"}else{"FAIL"};rcSha=$commit;checks=@($checks);failures=@($failed|ForEach-Object name);capturedAt=[DateTimeOffset]::Now.ToString("o")}
if ($ReportPath) { Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_REPORT_OUTSIDE_ROOT") 40 }
$result | ConvertTo-Json -Depth 40
if ($failed.Count -gt 0) { exit 1 }
