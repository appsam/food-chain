[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$StudioId,
    [int]$DelaySeconds = 305,
    [Parameter(Mandatory)][string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts/Project.Common.ps1")

$root = Get-FoodChainRoot
$wrapper = Join-Path $root "scripts/Invoke-RobloxMcp.ps1"
$pwsh = Join-Path $PSHOME "pwsh"
$token = [Guid]::NewGuid().ToString("N")
$folderName = "FoodChainAsyncLong_$token"
$calls = [System.Collections.Generic.List[object]]::new()

function Invoke-InstalledMcp([string]$Code) {
    $callWatch = [Diagnostics.Stopwatch]::StartNew()
    $output = (& $pwsh -NoProfile -File $wrapper -Operation RunCode -StudioId $StudioId -DataModelType Edit `
        -Code $Code -TimeoutSeconds 30 -AllowDirectExecutable 2>&1 | Out-String)
    $callWatch.Stop()
    if ($LASTEXITCODE -ne 0) { throw "TODO23_LONG_MCP_FAILED:$output" }
    $calls.Add([ordered]@{seconds=[Math]::Round($callWatch.Elapsed.TotalSeconds,3);envelope=$output|ConvertFrom-Json -Depth 60})
    return $calls[$calls.Count - 1].envelope
}

$watch = [Diagnostics.Stopwatch]::StartNew()
$terminal = $null
try {
    $startCode = "local h=game:GetService(`"HttpService`"); local s=game:GetService(`"ServerStorage`"); local f=Instance.new(`"Folder`"); f.Name=`"$folderName`"; f:SetAttribute(`"Token`",`"$token`"); f:SetAttribute(`"State`",`"RUNNING`"); f.Parent=s; task.delay($DelaySeconds,function() if f.Parent then f:SetAttribute(`"State`",`"PASS`"); f:SetAttribute(`"Value`",`"crossed-300-seconds`") end end); return h:JSONEncode({token=`"$token`",state=`"RUNNING`"})"
    Invoke-InstalledMcp $startCode | Out-Null
    do {
        Start-Sleep -Seconds 20
        $pollCode = "local h=game:GetService(`"HttpService`"); local f=game:GetService(`"ServerStorage`"):FindFirstChild(`"$folderName`"); return h:JSONEncode(f and {token=f:GetAttribute(`"Token`"),state=f:GetAttribute(`"State`"),value=f:GetAttribute(`"Value`")} or {token=`"$token`",state=`"MISSING`"})"
        $poll = Invoke-InstalledMcp $pollCode
        $terminal = $poll.payload.parsed
    } while ($terminal.state -ceq "RUNNING" -and $watch.Elapsed.TotalSeconds -lt ($DelaySeconds + 60))
} finally {
    $cleanupCode = "local h=game:GetService(`"HttpService`"); local s=game:GetService(`"ServerStorage`"); local f=s:FindFirstChild(`"$folderName`"); if f and f:GetAttribute(`"Token`")==`"$token`" then f:Destroy() end; return h:JSONEncode({exists=s:FindFirstChild(`"$folderName`")~=nil})"
    $cleanup = Invoke-InstalledMcp $cleanupCode
    $watch.Stop()
}

$maxCallSeconds = [double](@($calls | ForEach-Object seconds | Measure-Object -Maximum).Maximum)
$passed = $terminal.token -ceq $token -and $terminal.state -ceq "PASS" -and $terminal.value -ceq "crossed-300-seconds" -and
    $watch.Elapsed.TotalSeconds -gt 300 -and $maxCallSeconds -lt 30 -and $cleanup.payload.parsed.exists -eq $false
$result = [ordered]@{
    schemaVersion=1;status=if($passed){"PASS"}else{"FAIL"};scenario="installed Studio async state across server ceiling"
    token=$token;delaySeconds=$DelaySeconds;elapsedSeconds=[Math]::Round($watch.Elapsed.TotalSeconds,3)
    callCount=$calls.Count;maxCallSeconds=$maxCallSeconds;terminal=$terminal;cleanup=$cleanup.payload.parsed
    capturedAt=[DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson $result (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO23_LONG_REPORT_OUTSIDE_ROOT") 30
$result | ConvertTo-Json -Depth 30
if (-not $passed) { exit 1 }
