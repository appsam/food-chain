[CmdletBinding()]
param(
    [ValidateSet("Pin", "Red", "Green")][string]$Phase = "Green",
    [string]$EvidenceDir = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$commit = (& git -C $root rev-parse HEAD).Trim()
$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
$ownedTemporary = [string]::IsNullOrWhiteSpace($EvidenceDir)
$output = if ($ownedTemporary) { Join-Path $root ".tmp/final-compliance-checkboxes-$PID" } else { [IO.Path]::GetFullPath($EvidenceDir) }
$checks = [System.Collections.Generic.List[object]]::new()

function Write-Json([object]$Value, [string]$Path) {
    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    [IO.File]::WriteAllText($Path, ($Value | ConvertTo-Json -Depth 50), [Text.UTF8Encoding]::new($false))
}

function Invoke-CheckboxProbe([string]$State, [string]$Name) {
    $probe = Join-Path $output $Name
    New-Item -ItemType Directory -Path $probe -Force | Out-Null
    $plan = Join-Path $probe "plan.md"
    $sections = @(1..23 | ForEach-Object { "- [$State] $_. Task $_`n  What to do: do task $_`n  Must NOT do: skip forbidden $_`n  Acceptance criteria (agent-executable): verify task $_" })
    [IO.File]::WriteAllText($plan, ($sections -join "`n") + "`n## Final verification wave`n", [Text.UTF8Encoding]::new($false))
    $missingArtifact = Join-Path $probe "missing-artifact.json"
    $entries = @(1..23 | ForEach-Object { [ordered]@{task=$_;status="PASS";criterion="criterion";invocation="invocation";observable="observable";artifact=$missingArtifact;rawResultReferences=@()} })
    $premanifest = Join-Path $probe "premanifest.json"
    Write-Json ([ordered]@{schemaVersion=1;status="PASS";rcSha=$commit;entries=$entries}) $premanifest
    $manifest = Join-Path $probe "manifest.json"
    $preSha = (Get-FileHash -LiteralPath $premanifest -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Json ([ordered]@{schemaVersion=1;rcSha=$commit;treeSha=((& git -C $root rev-parse 'HEAD^{tree}').Trim());hashDomain=[ordered]@{buildSha256=("a"*64);evidence=[ordered]@{premanifest=[ordered]@{path=$premanifest;sha256=$preSha};children=@()}}}) $manifest
    $stdout = Join-Path $probe "stdout.txt"; $stderr = Join-Path $probe "stderr.txt"
    $arguments = @("-NoProfile","-NonInteractive","-File",(Join-Path $root "scripts/FinalAudit.ps1"),"-Mode","compliance","-Commit",$commit,"-Plan",$plan,"-Manifest",$manifest)
    $process = Start-Process -FilePath $pwsh -ArgumentList $arguments -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $text = "$(Get-Content -LiteralPath $stdout -Raw)`n$(Get-Content -LiteralPath $stderr -Raw)"
    return [ordered]@{exitCode=$process.ExitCode;text=$text;passedParser=($process.ExitCode -ne 0 -and $text -match "FINAL_COMPLIANCE_TASK_ARTIFACT_MISSING:1")}
}

function Add-Check([string]$Name, [bool]$Passed, [string]$Observable) { $checks.Add([ordered]@{name=$Name;passed=$Passed;observable=$Observable}) }

New-Item -ItemType Directory -Path $output -Force | Out-Null
try {
    if ($Phase -in @("Pin","Green")) {
        $unchecked = Invoke-CheckboxProbe " " "unchecked"
        Add-Check "unchecked-task-section-parses" $unchecked.passedParser "exit=$($unchecked.exitCode)"
    }
    if ($Phase -in @("Red","Green")) {
        $checked = Invoke-CheckboxProbe "x" "checked"
        Add-Check "checked-task-section-parses" $checked.passedParser "exit=$($checked.exitCode)"
    }
    $result = [ordered]@{schemaVersion=1;status=if(@($checks|Where-Object{-not $_.passed}).Count -eq 0){"PASS"}else{"FAIL"};phase=$Phase;checks=@($checks)}
    Write-Json $result (Join-Path $output "$($Phase.ToLowerInvariant()).json")
    $result | ConvertTo-Json -Depth 10
    if ($result.status -cne "PASS") { exit 1 }
} finally {
    if ($ownedTemporary -and (Test-Path -LiteralPath $output)) { Remove-Item -LiteralPath $output -Recurse -Force }
}
