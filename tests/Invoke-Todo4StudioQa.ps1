[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Place,
    [Parameter(Mandatory)][string]$OutputPath,
    [Parameter(Mandatory)][string]$ScreenshotDirectory,
    [int]$Seed = 7302026,
    [ValidateRange(10, 120)][int]$RegistrationTimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

function Convert-EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 60 } catch {}
    for ($start = 0; $start -lt $text.Length; $start++) {
        if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
        for ($end = $text.Length; $end -gt $start; $end--) {
            try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 60 } catch {}
        }
    }
    throw "TODO4_STUDIO_JSON_MISSING: $text"
}

function Start-McpSession {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = (Get-Command pwsh -ErrorAction Stop).Source
    foreach ($argument in @(
        "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Invoke-RobloxMcp.ps1"),
        "-Operation", "Session", "-TimeoutSeconds", "120", "-AllowDirectExecutable"
    )) {
        $psi.ArgumentList.Add($argument)
    }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    if (-not $process.Start()) { throw "TODO4_MCP_SESSION_START_FAILED" }
    return [ordered]@{
        process = $process
        stderrTask = $process.StandardError.ReadToEndAsync()
        nextRequestId = 0
        proxyProcessId = $null
    }
}

function Invoke-McpSession {
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)][string]$Operation,
        [string]$StudioId,
        [string]$Code,
        [string]$CaptureId,
        [double[]]$CameraPosition,
        [double[]]$LookAtPosition,
        [int]$TimeoutSeconds = 30
    )
    $Session.nextRequestId++
    $requestId = $Session.nextRequestId
    $request = [ordered]@{ sessionRequestId = $requestId; operation = $Operation; timeoutSeconds = $TimeoutSeconds }
    if ($StudioId) { $request["studioId"] = $StudioId }
    if ($Code) { $request["code"] = $Code }
    if ($CaptureId) { $request["captureId"] = $CaptureId }
    if ($CameraPosition) { $request["cameraPosition"] = @($CameraPosition) }
    if ($LookAtPosition) { $request["lookAtPosition"] = @($LookAtPosition) }
    $Session.process.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 20))
    $Session.process.StandardInput.Flush()
    $readTask = $Session.process.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(($TimeoutSeconds + 5) * 1000)) {
        throw "TODO4_MCP_SESSION_TIMEOUT: operation=$Operation"
    }
    $line = $readTask.Result
    if ($null -eq $line) { throw "TODO4_MCP_SESSION_CLOSED: operation=$Operation" }
    $response = $line | ConvertFrom-Json -Depth 60
    if ($response.sessionRequestId -ne $requestId) {
        throw "TODO4_MCP_SESSION_MISMATCH: expected=$requestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") {
        throw "TODO4_MCP_SESSION_FAILURE: operation=$Operation error=$($response.error)"
    }
    $Session.proxyProcessId = $response.proxyProcessId
    return $response
}

function Stop-McpSession {
    param($Session)
    if ($null -eq $Session) { return }
    try { $Session.process.StandardInput.Close() } catch {}
    if (-not $Session.process.WaitForExit(3000)) {
        $Session.process.Kill($true)
        $Session.process.WaitForExit(3000) | Out-Null
    }
    $Session.process.Dispose()
}

function Save-ScreenCapture {
    param(
        [Parameter(Mandatory)]$Response,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$CaptureId
    )
    if ($Response.payload.isError) { throw "TODO4_CAPTURE_TOOL_ERROR: capture=$CaptureId text=$($Response.payload.text)" }
    $images = @($Response.payload.raw.content | Where-Object { $_.type -ceq "image" })
    if ($images.Count -ne 1) { throw "TODO4_CAPTURE_IMAGE_COUNT_INVALID: capture=$CaptureId count=$($images.Count)" }
    if ($images[0].mimeType -cne "image/jpeg") { throw "TODO4_CAPTURE_MIME_INVALID: capture=$CaptureId mime=$($images[0].mimeType)" }
    $bytes = [Convert]::FromBase64String([string]$images[0].data)
    [IO.File]::WriteAllBytes($Path, $bytes)
}

function Test-ImageVisualVariance {
    param([Parameter(Mandatory)][string]$Path)
    $imageBytes = [IO.File]::ReadAllBytes($Path)
    if ($imageBytes.Length -lt 4 -or $imageBytes[0] -ne 255 -or $imageBytes[1] -ne 216 `
        -or $imageBytes[$imageBytes.Length - 2] -ne 255 -or $imageBytes[$imageBytes.Length - 1] -ne 217) {
        throw "TODO4_SCREENSHOT_NOT_JPEG: $Path"
    }
    Add-Type -AssemblyName System.Drawing
    $bitmap = [Drawing.Bitmap]::new($Path)
    try {
        $width = $bitmap.Width
        $height = $bitmap.Height
        if ($width -ne 511 -or $height -ne 1080) {
            throw "TODO4_SCREENSHOT_DIMENSIONS_INVALID: path=$Path dimensions=${width}x${height}"
        }
        $colors = [Collections.Generic.HashSet[int]]::new()
        $minimum = 255.0
        $maximum = 0.0
        $sum = 0.0
        $sumSquares = 0.0
        $samples = 0
        $stepX = [Math]::Max(1, [int]($width / 64))
        $stepY = [Math]::Max(1, [int]($height / 36))
        for ($y = 0; $y -lt $height; $y += $stepY) {
            for ($x = 0; $x -lt $width; $x += $stepX) {
                $pixel = $bitmap.GetPixel($x, $y)
                [void]$colors.Add($pixel.ToArgb())
                $luminance = 0.2126 * $pixel.R + 0.7152 * $pixel.G + 0.0722 * $pixel.B
                $minimum = [Math]::Min($minimum, $luminance)
                $maximum = [Math]::Max($maximum, $luminance)
                $sum += $luminance
                $sumSquares += $luminance * $luminance
                $samples++
            }
        }
        $variance = $sumSquares / $samples - [Math]::Pow($sum / $samples, 2)
        $bytes = (Get-Item -LiteralPath $Path).Length
        if ($bytes -lt 10000 -or $colors.Count -lt 32 -or ($maximum - $minimum) -lt 20 -or $variance -lt 25) {
            throw "TODO4_SCREENSHOT_BLANK_OR_FLAT: path=$Path bytes=$bytes colors=$($colors.Count) range=$($maximum - $minimum) variance=$variance"
        }
        return [ordered]@{
            path = $Path
            width = $width
            height = $height
            bytes = $bytes
            sha256 = Get-FoodChainSha256 -Path $Path
            sampledPixels = $samples
            uniqueSampledColors = $colors.Count
            luminanceRange = [Math]::Round($maximum - $minimum, 3)
            luminanceVariance = [Math]::Round($variance, 3)
        }
    } finally {
        $bitmap.Dispose()
    }
}

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO4_STUDIO_PLACE_OUTSIDE_ROOT"
$output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "TODO4_STUDIO_EVIDENCE_OUTSIDE_ROOT"
$screenshots = Assert-FoodChainDescendant -Root $root -Path $ScreenshotDirectory -FailureName "TODO4_SCREENSHOTS_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO4_STUDIO_PLACE_MISSING: $placePath" }
New-Item -ItemType Directory -Path (Split-Path -Parent $output) -Force | Out-Null
New-Item -ItemType Directory -Path $screenshots -Force | Out-Null

$baselinePids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
if ($baselinePids.Count -ne 0) { throw "TODO4_STUDIO_BASELINE_NOT_EMPTY: pids=$($baselinePids -join ',')" }
$taskOwnedPids = @()
$session = $null
$studioProcess = $null
$studioId = $null
$worldResult = $null
$captureResults = [Collections.Generic.List[object]]::new()
$registrationAttempts = [Collections.Generic.List[object]]::new()
$cleanup = [ordered]@{ requested = @(); remaining = @(); forced = @() }
$status = "FAIL"
$failure = $null

try {
    $session = Start-McpSession
    $studioExecutable = Get-FoodChainStudioExecutable
    $studioProcess = Start-Process -FilePath $studioExecutable -ArgumentList @("--task", "EditFile", "--localPlaceFile", $placePath) -WindowStyle Hidden -PassThru

    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 750
        $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        $taskOwnedPids = @($taskOwnedPids + @($currentPids | Where-Object { $_ -notin $baselinePids }) | Sort-Object -Unique)
        $list = Invoke-McpSession -Session $session -Operation "ListStudios" -TimeoutSeconds 30
        $parsed = Convert-EmbeddedJson -Value $list.payload.parsed
        $studios = @($parsed.studios)
        $matches = @($studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
        $registrationAttempts.Add([ordered]@{
            at = [DateTimeOffset]::Now.ToString("o")
            taskOwnedPids = $taskOwnedPids
            studioCount = $studios.Count
            exactNameCount = $matches.Count
        })
        if ($matches.Count -eq 1) {
            $studioId = [string]$matches[0].id
            break
        }
    } while ([DateTimeOffset]::UtcNow -lt $deadline)
    if (-not $studioId) { throw "TODO4_STUDIO_REGISTRATION_TIMEOUT" }

    $buildCode = @'
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local ServerScriptService = game:GetService("ServerScriptService")
local world = ServerScriptService:WaitForChild("World")
local builder = require(world:WaitForChild("WorldBuilder"))
local validator = require(world:WaitForChild("WorldValidator"))
local first = builder.rebuild()
local firstReport = validator.validate(first)
local second = builder.rebuild()
local secondReport = validator.validate(second)
Lighting.ClockTime = 13.5
Lighting.Brightness = 2
Lighting.Ambient = Color3.fromRGB(95, 100, 112)
Lighting.OutdoorAmbient = Color3.fromRGB(125, 130, 140)
if workspace.CurrentCamera then
    workspace.CurrentCamera.FieldOfView = 55
end
return HttpService:JSONEncode({ first = firstReport, second = secondReport })
'@
    $build = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $buildCode -TimeoutSeconds 60
    if ($build.payload.isError) { throw "TODO4_EDIT_BUILD_TOOL_ERROR: $($build.payload.text)" }
    $worldResult = Convert-EmbeddedJson -Value $build.payload.parsed
    if (-not $worldResult.first.ok -or -not $worldResult.second.ok) { throw "TODO4_EDIT_WORLD_VALIDATION_FAILED" }
    if ($worldResult.first.fingerprint -cne $worldResult.second.fingerprint) { throw "TODO4_EDIT_WORLD_FINGERPRINT_MISMATCH" }

    $captureSpecs = @(
        [ordered]@{ id = "todo4-collection-overhead"; file = "collection-overhead.jpg"; camera = [double[]](0, 440, 0.01); look = [double[]](0, 0, 0) },
        [ordered]@{ id = "todo4-collection-ground"; file = "collection-ground.jpg"; camera = [double[]](238, 75, 238); look = [double[]](0, 7, 0) },
        [ordered]@{ id = "todo4-arena-overhead"; file = "arena-overhead.jpg"; camera = [double[]](680, 255, 0.01); look = [double[]](680, 0, 0) },
        [ordered]@{ id = "todo4-arena-ground"; file = "arena-ground.jpg"; camera = [double[]](790, 42, 102); look = [double[]](680, 6, 0) }
    )
    foreach ($spec in $captureSpecs) {
        $capture = Invoke-McpSession -Session $session -Operation "ScreenCapture" -StudioId $studioId `
            -CaptureId $spec.id -CameraPosition $spec.camera -LookAtPosition $spec.look -TimeoutSeconds 60
        $capturePath = Join-Path $screenshots $spec.file
        Save-ScreenCapture -Response $capture -Path $capturePath -CaptureId $spec.id
        $visual = Test-ImageVisualVariance -Path $capturePath
        $visual["captureId"] = $spec.id
        $visual["cameraPosition"] = $spec.camera
        $visual["lookAtPosition"] = $spec.look
        $captureResults.Add($visual)
    }
    $status = "PASS"
} catch {
    $failure = $_.Exception.Message
} finally {
    if ($session) {
        $mcpSessionProcessId = $session.process.Id
        $mcpProxyProcessId = $session.proxyProcessId
    } else {
        $mcpSessionProcessId = $null
        $mcpProxyProcessId = $null
    }
    Stop-McpSession -Session $session
    $currentPids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $taskOwnedPids = @($taskOwnedPids + @($currentPids | Where-Object { $_ -notin $baselinePids }) | Sort-Object -Unique)
    $cleanup.requested = @($taskOwnedPids)
    foreach ($processId in $taskOwnedPids) {
        $owned = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if ($owned) { try { $owned.CloseMainWindow() | Out-Null } catch {} }
    }
    Start-Sleep -Seconds 3
    foreach ($processId in $taskOwnedPids) {
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            $cleanup.forced += $processId
        }
    }
    Start-Sleep -Seconds 1
    $cleanup.remaining = @($taskOwnedPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
}

$result = [ordered]@{
    schemaVersion = 1
    status = $status
    failure = $failure
    root = $root
    place = $placePath
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    seed = $Seed
    studioId = $studioId
    startProcessId = if ($studioProcess) { $studioProcess.Id } else { $null }
    mcpSessionProcessId = $mcpSessionProcessId
    mcpProxyProcessId = $mcpProxyProcessId
    baselinePids = $baselinePids
    taskOwnedPids = $taskOwnedPids
    registrationAttempts = @($registrationAttempts)
    editWorldResult = $worldResult
    captures = @($captureResults)
    cleanup = $cleanup
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path $output -Depth 60
$result | ConvertTo-Json -Depth 60
if ($result.status -cne "PASS" -or @($cleanup.remaining).Count -ne 0) { exit 1 }
