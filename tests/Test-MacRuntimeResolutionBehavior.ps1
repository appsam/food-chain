[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($IsWindows) {
    throw "MAC_RUNTIME_RESOLUTION_MACOS_REQUIRED"
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$multiplayerWrapper = Join-Path $root "scripts/run-studio-multiplayer.ps1"
$todo9Launcher = Join-Path $root "tests/Invoke-Todo9StudioQa.sh"
$tokens = $null
$parseErrors = $null
$wrapperAst = [Management.Automation.Language.Parser]::ParseFile(
    $multiplayerWrapper,
    [ref]$tokens,
    [ref]$parseErrors
)
if ($parseErrors.Count -gt 0) {
    throw "MAC_RUNTIME_RESOLVER_PARSE_FAILED: $($parseErrors -join '; ')"
}
$resolverAst = $wrapperAst.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -ceq "Resolve-StudioQaRuntimePlatform"
}, $true)
if ($null -eq $resolverAst) {
    throw "MAC_RUNTIME_RESOLVER_MISSING"
}
. ([ScriptBlock]::Create($resolverAst.Extent.Text))

$mac = Resolve-StudioQaRuntimePlatform -IsWindowsPlatform $false `
    -UserHome "/Users/qa" -LocalAppData "" -PowerShellHome "/opt/powershell/7"
if (@($mac.processNames).Count -ne 2 -or
    $mac.processNames[0] -cne "RobloxStudio" -or
    $mac.processNames[1] -cne "RobloxPlayer") {
    throw "MAC_RUNTIME_PROCESS_NAMES_INVALID: $($mac.processNames -join ',')"
}
if ($mac.logRoot -cne "/Users/qa/Library/Logs/Roblox") {
    throw "MAC_RUNTIME_LOG_ROOT_INVALID: $($mac.logRoot)"
}
if ($mac.powerShellPath -cne "/opt/powershell/7/pwsh") {
    throw "MAC_RUNTIME_POWERSHELL_PATH_INVALID: $($mac.powerShellPath)"
}

$windows = Resolve-StudioQaRuntimePlatform -IsWindowsPlatform $true `
    -UserHome "C:\Users\qa" -LocalAppData "C:\Users\qa\AppData\Local" `
    -PowerShellHome "C:\Program Files\PowerShell\7"
if (@($windows.processNames).Count -ne 2 -or
    $windows.processNames[0] -cne "RobloxStudioBeta" -or
    $windows.processNames[1] -cne "RobloxPlayerBeta") {
    throw "WINDOWS_RUNTIME_PROCESS_NAMES_INVALID: $($windows.processNames -join ',')"
}
if ($windows.logRoot -cne "C:\Users\qa\AppData\Local\Roblox\logs") {
    throw "WINDOWS_RUNTIME_LOG_ROOT_INVALID: $($windows.logRoot)"
}
if ($windows.powerShellPath -cne "C:\Program Files\PowerShell\7\pwsh.exe") {
    throw "WINDOWS_RUNTIME_POWERSHELL_PATH_INVALID: $($windows.powerShellPath)"
}

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ("todo9-relocated-contract-" + [Guid]::NewGuid().ToString("N"))
$relocatedTests = Join-Path $temporaryRoot "tests"
$relocatedBuild = Join-Path $temporaryRoot "build"
New-Item -ItemType Directory -Path $relocatedTests, $relocatedBuild | Out-Null
try {
    $relocatedLauncher = Join-Path $relocatedTests "Invoke-Todo9StudioQa.sh"
    Copy-Item -LiteralPath $todo9Launcher -Destination $relocatedLauncher
    $physicalRoot = (& /bin/bash -c 'cd "$1" && pwd -P' bash $temporaryRoot | Out-String).Trim()
    $outsidePlace = Join-Path $temporaryRoot "outside.rbxlx"
    $report = Join-Path $temporaryRoot "report.txt"
    $originalStudioPath = [Environment]::GetEnvironmentVariable("ROBLOX_STUDIO_PATH", "Process")
    try {
        $env:ROBLOX_STUDIO_PATH = "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
        $relocatedOutput = (& /bin/bash $relocatedLauncher --case happy --place $outsidePlace `
            --commit "0000000000000000000000000000000000000000" --lane task-9 --report $report 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 2) {
            throw "TODO9_RELOCATED_ROOT_EXIT_INVALID: exit=$LASTEXITCODE output=$relocatedOutput"
        }
        $expectedPlace = "$physicalRoot/build/food-chain.rbxlx"
        if (-not $relocatedOutput.Contains("expected=$expectedPlace", [StringComparison]::Ordinal)) {
            throw "TODO9_RELOCATED_ROOT_INVALID: $relocatedOutput"
        }

        $missingStudio = Join-Path $temporaryRoot "missing-studio"
        $env:ROBLOX_STUDIO_PATH = $missingStudio
        $overrideOutput = (& /bin/bash $relocatedLauncher --case happy --place $outsidePlace `
            --commit "0000000000000000000000000000000000000000" --lane task-9 --report $report 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 2 -or
            -not $overrideOutput.Contains("TODO9_QA_STUDIO_MISSING: $missingStudio", [StringComparison]::Ordinal)) {
            throw "TODO9_STUDIO_OVERRIDE_INVALID: exit=$LASTEXITCODE output=$overrideOutput"
        }
    } finally {
        [Environment]::SetEnvironmentVariable("ROBLOX_STUDIO_PATH", $originalStudioPath, "Process")
    }
} finally {
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}

[ordered]@{
    schemaVersion = 1
    status = "PASS"
    mac = $mac
    windows = $windows
    todo9RelocatedRoot = "PASS"
    todo9StudioOverride = "PASS"
} | ConvertTo-Json -Compress -Depth 10
