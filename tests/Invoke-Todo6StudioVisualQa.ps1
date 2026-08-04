[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Place,
    [Parameter(Mandatory)][string]$OutputPath,
    [Parameter(Mandatory)][string]$ScreenshotDirectory,
    [Parameter(Mandatory)][string]$FailureImagePath,
    [ValidateRange(10, 120)][int]$RegistrationTimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")

function Convert-EmbeddedJson {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    $text = $Value.Trim()
    try { return $text | ConvertFrom-Json -Depth 80 } catch {}
    for ($start = 0; $start -lt $text.Length; $start++) {
        if ($text[$start] -ne '{' -and $text[$start] -ne '[') { continue }
        for ($end = $text.Length; $end -gt $start; $end--) {
            try { return $text.Substring($start, $end - $start) | ConvertFrom-Json -Depth 80 } catch {}
        }
    }
    throw "TODO6_VISUAL_JSON_MISSING: $text"
}

function ConvertTo-LuauString {
    param([Parameter(Mandatory)][string]$Value)
    return ($Value | ConvertTo-Json -Compress)
}

function ConvertTo-LuauUtf8Expression {
    param([Parameter(Mandatory)][string]$Value)
    $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
    $chunks = [Collections.Generic.List[string]]::new()
    for ($start = 0; $start -lt $bytes.Length; $start += 32) {
        $length = [Math]::Min(32, $bytes.Length - $start)
        $numbers = [Collections.Generic.List[string]]::new()
        for ($index = 0; $index -lt $length; $index++) {
            $numbers.Add(([int]$bytes[$start + $index]).ToString([Globalization.CultureInfo]::InvariantCulture))
        }
        $chunks.Add("string.char($([string]::Join(',', $numbers)))")
    }
    return "table.concat({$([string]::Join(',', $chunks))})"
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
    if (-not $process.Start()) { throw "TODO6_VISUAL_MCP_START_FAILED" }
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
        [ValidateRange(5, 120)][int]$TimeoutSeconds = 30
    )
    $Session.nextRequestId++
    $requestId = $Session.nextRequestId
    $request = [ordered]@{
        sessionRequestId = $requestId
        operation = $Operation
        timeoutSeconds = $TimeoutSeconds
    }
    if ($StudioId) { $request.studioId = $StudioId }
    if ($Code) { $request.code = $Code }
    if ($CaptureId) { $request.captureId = $CaptureId }
    if ($CameraPosition) { $request.cameraPosition = @($CameraPosition) }
    if ($LookAtPosition) { $request.lookAtPosition = @($LookAtPosition) }
    $Session.process.StandardInput.WriteLine(($request | ConvertTo-Json -Compress -Depth 30))
    $Session.process.StandardInput.Flush()
    $readTask = $Session.process.StandardOutput.ReadLineAsync()
    if (-not $readTask.Wait(($TimeoutSeconds + 5) * 1000)) {
        throw "TODO6_VISUAL_MCP_TIMEOUT: operation=$Operation"
    }
    $line = $readTask.Result
    if ($null -eq $line) { throw "TODO6_VISUAL_MCP_CLOSED: operation=$Operation" }
    $response = $line | ConvertFrom-Json -Depth 80
    if ($response.sessionRequestId -ne $requestId) {
        throw "TODO6_VISUAL_MCP_MISMATCH: expected=$requestId actual=$($response.sessionRequestId)"
    }
    if ($response.status -cne "PASS") {
        throw "TODO6_VISUAL_MCP_FAILURE: operation=$Operation error=$($response.error)"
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
    if ($Response.payload.isError) {
        throw "TODO6_VISUAL_CAPTURE_TOOL_ERROR: capture=$CaptureId text=$($Response.payload.text)"
    }
    $images = @($Response.payload.raw.content | Where-Object { $_.type -ceq "image" })
    if ($images.Count -ne 1) {
        throw "TODO6_VISUAL_CAPTURE_COUNT_INVALID: capture=$CaptureId count=$($images.Count)"
    }
    if ($images[0].mimeType -cne "image/jpeg") {
        throw "TODO6_VISUAL_CAPTURE_MIME_INVALID: capture=$CaptureId mime=$($images[0].mimeType)"
    }
    [IO.File]::WriteAllBytes($Path, [Convert]::FromBase64String([string]$images[0].data))
}

function Get-ImageObservables {
    param(
        [Parameter(Mandatory)][Drawing.Bitmap]$Bitmap,
        [Parameter(Mandatory)][string]$Path
    )
    $colors = [Collections.Generic.HashSet[int]]::new()
    $minimum = 255.0
    $maximum = 0.0
    $sum = 0.0
    $sumSquares = 0.0
    $samples = 0
    $stepX = [Math]::Max(1, [int]($Bitmap.Width / 72))
    $stepY = [Math]::Max(1, [int]($Bitmap.Height / 40))
    for ($y = 0; $y -lt $Bitmap.Height; $y += $stepY) {
        for ($x = 0; $x -lt $Bitmap.Width; $x += $stepX) {
            $pixel = $Bitmap.GetPixel($x, $y)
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
        throw "TODO6_VISUAL_CAPTURE_BLANK_OR_FLAT: path=$Path bytes=$bytes colors=$($colors.Count) range=$($maximum - $minimum) variance=$variance"
    }
    return [ordered]@{
        path = $Path
        width = $Bitmap.Width
        height = $Bitmap.Height
        bytes = $bytes
        sha256 = Get-FoodChainSha256 -Path $Path
        sampledPixels = $samples
        uniqueSampledColors = $colors.Count
        luminanceRange = [Math]::Round($maximum - $minimum, 3)
        luminanceVariance = [Math]::Round($variance, 3)
        nonblank = $true
    }
}

function Convert-RawCapture {
    param(
        [Parameter(Mandatory)][string]$RawPath,
        [Parameter(Mandatory)][string]$OutputPng,
        [Parameter(Mandatory)][int]$ExpectedWidth,
        [Parameter(Mandatory)][int]$ExpectedHeight
    )
    Add-Type -AssemblyName System.Drawing
    $raw = [Drawing.Bitmap]::new($RawPath)
    try {
        $scaleX = $raw.Width / [double]$ExpectedWidth
        $scaleY = $raw.Height / [double]$ExpectedHeight
        if ([Math]::Abs($scaleX - $scaleY) -gt 0.002 -or $scaleX -lt 1 -or $scaleX -gt 3) {
            throw "TODO6_VISUAL_CAPTURE_SCALE_INVALID: raw=$($raw.Width)x$($raw.Height) expected=${ExpectedWidth}x${ExpectedHeight} scaleX=$scaleX scaleY=$scaleY"
        }
        $rawMetrics = Get-ImageObservables -Bitmap $raw -Path $RawPath
        $logical = [Drawing.Bitmap]::new($ExpectedWidth, $ExpectedHeight, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $graphics = [Drawing.Graphics]::FromImage($logical)
            try {
                $graphics.CompositingMode = [Drawing.Drawing2D.CompositingMode]::SourceCopy
                $graphics.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
                $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $graphics.DrawImage($raw, 0, 0, $ExpectedWidth, $ExpectedHeight)
            } finally { $graphics.Dispose() }
            $logical.Save($OutputPng, [Drawing.Imaging.ImageFormat]::Png)
        } finally { $logical.Dispose() }
    } finally { $raw.Dispose() }

    $verified = [Drawing.Bitmap]::new($OutputPng)
    try {
        if ($verified.Width -ne $ExpectedWidth -or $verified.Height -ne $ExpectedHeight) {
            throw "TODO6_VISUAL_LOGICAL_DIMENSIONS_INVALID: path=$OutputPng actual=$($verified.Width)x$($verified.Height) expected=${ExpectedWidth}x${ExpectedHeight}"
        }
        $logicalMetrics = Get-ImageObservables -Bitmap $verified -Path $OutputPng
    } finally { $verified.Dispose() }
    return [ordered]@{
        raw = $rawMetrics
        logical = $logicalMetrics
        displayPixelScale = [Math]::Round($scaleX, 6)
        transform = "uniform-display-DPI-normalization"
        cropApplied = $false
        syntheticContent = $false
    }
}

function New-DeviceCode {
    param([Parameter(Mandatory)]$Device)
    $name = ConvertTo-LuauString -Value ([string]$Device.name)
    $orientationSetup = ""
    $orientationRead = '"FixedLandscape"'
    if ($Device.form -in @("Phone", "Tablet")) {
        $orientationSetup = "simulator:SetOrientationAsync(Enum.ScreenOrientation.LandscapeLeft)"
        $orientationRead = "simulator:GetOrientationAsync().Name"
    }
    return @"
local HttpService = game:GetService("HttpService")
local simulator = game:GetService("StudioDeviceSimulatorService")
pcall(function() simulator:StopSimulationAsync() end)
pcall(function() simulator:RemoveDeviceAsync($name) end)
local id = simulator:CreateDeviceAsync({
    Name = $name,
    Width = $($Device.width),
    Height = $($Device.height),
    PixelDensity = $($Device.density),
    DeviceForm = Enum.DeviceForm.$($Device.form),
})
simulator:SetDeviceAsync(id)
$orientationSetup
simulator:SetScalingModeAsync(Enum.DeviceSimulatorScalingMode.ActualResolution)
local resolution = simulator:GetResolutionAsync()
return HttpService:JSONEncode({
    id = id,
    active = simulator:GetDeviceAsync(),
    width = resolution.X,
    height = resolution.Y,
    scaling = simulator:GetScalingModeAsync().Name,
    orientation = $orientationRead,
})
"@
}

function New-MountCode {
    param(
        [Parameter(Mandatory)]$Device,
        [Parameter(Mandatory)]$Capture
    )
    $locale = ConvertTo-LuauString -Value ([string]$Capture.locale)
    $modal = if ($Capture.modal) { ConvertTo-LuauString -Value ([string]$Capture.modal) } else { "nil" }
    $overrideCode = "nil"
    if ($Capture.failure) {
        $longCopy = ConvertTo-LuauUtf8Expression -Value ([string]$Capture.longCopy)
        $overrideCode = '{ ["notification.longTest"] = ' + $longCopy + ' }'
    }
    $reducedMotion = ([string]([bool]$Capture.reducedMotion)).ToLowerInvariant()
    $colorAssist = ([string]([bool]$Capture.colorAssist)).ToLowerInvariant()
    $failureCase = ([string]([bool]$Capture.failure)).ToLowerInvariant()
	$inputMode = ConvertTo-LuauString -Value ([string]$Capture.inputMode)
	$phase = ConvertTo-LuauString -Value ([string]$Capture.phase)
    return @"
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local controller = require(StarterGui.App.AppController)
local previews = require(StarterGui.App.PreviewState)
controller.unmount()
local handle = controller.mount({
    parent = StarterGui,
    locale = $locale,
    viewport = Vector2.new($($Device.width), $($Device.height)),
    safeInsets = { left = $($Device.left), top = $($Device.top), right = $($Device.right), bottom = $($Device.bottom) },
    preview = previews.$($Capture.preview),
    localizationOverrides = $overrideCode,
})
handle.setSettings({
    reducedMotion = $reducedMotion,
    colorAssist = $colorAssist,
    textScale = $($Capture.textScale),
})
handle.showModal($modal)
if $failureCase then
    handle.notify("todo6-long-korean", "notification.longTest", "warning")
end
task.wait(0.35)
local evidence = controller.currentEvidence()
local screen = handle.root
local root = screen:FindFirstChild("app.root")
local visibleTexts = {}
local clippedText = {}
local nonAsciiCodepoints = 0
local instructionTextCount = 0
for _, metric in evidence.textMetrics do
    if metric.text ~= "" then
        table.insert(visibleTexts, metric)
        if not metric.fits or metric.textWidth > metric.width + 1 or metric.textHeight > metric.height + 1 then
            table.insert(clippedText, metric.id)
        end
        for _, codepoint in utf8.codes(metric.text) do
            if codepoint > 127 then nonAsciiCodepoints += 1 end
        end
		local lower = string.lower(metric.text)
		if string.find(lower, "press ", 1, true) or string.find(lower, "tap ", 1, true) or string.find(lower, "click ", 1, true) then
			instructionTextCount += 1
		end
    end
end
local controls = {}
for _, descendant in screen:GetDescendants() do
    if descendant:IsA("TextButton") then
        local id = descendant:GetAttribute("StableId")
        if type(id) == "string" then
            local accessibilityName = descendant:GetAttribute("AccessibilityName")
            table.insert(controls, {
                id = id,
                x = descendant.AbsolutePosition.X,
                y = descendant.AbsolutePosition.Y,
                width = descendant.AbsoluteSize.X,
                height = descendant.AbsoluteSize.Y,
                active = descendant.Active,
                hasAccessibilityName = type(accessibilityName) == "string" and accessibilityName ~= "",
                accessibilityNameBytes = if type(accessibilityName) == "string" then #accessibilityName else 0,
            })
        end
    end
end
table.sort(controls, function(first, second) return first.id < second.id end)
local toastMetric = nil
for _, metric in visibleTexts do
    if metric.id == "toast.text" then
        toastMetric = {
            id = metric.id,
            width = metric.width,
            height = metric.height,
            textWidth = metric.textWidth,
            textHeight = metric.textHeight,
            fits = metric.fits,
            utf8Bytes = #metric.text,
            codepoints = utf8.len(metric.text),
        }
    end
end
local simulator = game:GetService("StudioDeviceSimulatorService")
local resolution = simulator:GetResolutionAsync()
return HttpService:JSONEncode({
	inputMode = $inputMode,
	phase = $phase,
    locale = evidence.locale,
    layout = evidence.layout,
    settings = evidence.settings,
    debug = evidence.debug,
    activeModal = evidence.activeModal,
    toastCount = evidence.toastCount,
    fingerprintBytes = #evidence.fingerprint,
    root = if root then { width = root.AbsoluteSize.X, height = root.AbsoluteSize.Y } else nil,
    simulator = { device = simulator:GetDeviceAsync(), width = resolution.X, height = resolution.Y },
    visibleTextCount = #visibleTexts,
    clippedText = clippedText,
    nonAsciiCodepoints = nonAsciiCodepoints,
	instructionTextCount = instructionTextCount,
	jumpControlCount = if screen:FindFirstChild("hud.control.jump", true) then 1 else 0,
	camera = { fieldOfView = if workspace.CurrentCamera then workspace.CurrentCamera.FieldOfView else 0 },
    controls = controls,
    toastMetric = toastMetric,
})
"@
}

$root = Get-FoodChainRoot
$placePath = Assert-FoodChainDescendant -Root $root -Path $Place -FailureName "TODO6_VISUAL_PLACE_OUTSIDE_ROOT"
$output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "TODO6_VISUAL_EVIDENCE_OUTSIDE_ROOT"
$screenshots = Assert-FoodChainDescendant -Root $root -Path $ScreenshotDirectory -FailureName "TODO6_VISUAL_SCREENSHOTS_OUTSIDE_ROOT"
$failureImage = Assert-FoodChainDescendant -Root $root -Path $FailureImagePath -FailureName "TODO6_VISUAL_FAILURE_IMAGE_OUTSIDE_ROOT"
if (-not (Test-Path -LiteralPath $placePath -PathType Leaf)) { throw "TODO6_VISUAL_PLACE_MISSING: $placePath" }
New-Item -ItemType Directory -Path (Split-Path -Parent $output) -Force | Out-Null
New-Item -ItemType Directory -Path $screenshots -Force | Out-Null
$rawDirectory = Join-Path (Split-Path -Parent $output) "raw-captures"
New-Item -ItemType Directory -Path $rawDirectory -Force | Out-Null

$devices = @(
    [ordered]@{
        name = "Todo 6 Desktop Keyboard Mouse 1920x1080"; form = "Desktop"; width = 1920; height = 1080; density = 96
        left = 24; top = 24; right = 24; bottom = 24
        captures = @(
            [ordered]@{ id = "desktop-keyboard-mouse-phase1"; file = "desktop-keyboard-mouse-phase1.png"; locale = "en"; preview = "phaseOne()"; phase = "Phase1"; inputMode = "KeyboardMouse"; modal = $null; reducedMotion = $false; colorAssist = $false; textScale = 1.0; failure = $false; primary = $true; jumpHidden = $false; camera = [double[]](238,75,238); look = [double[]](0,7,0) }
        )
    },
    [ordered]@{
        name = "Todo 6 Emulated Gamepad 1366x768"; form = "Desktop"; width = 1366; height = 768; density = 96
        left = 20; top = 20; right = 20; bottom = 20
        captures = @(
            [ordered]@{ id = "desktop-emulated-gamepad-phase2"; file = "desktop-emulated-gamepad-phase2.png"; locale = "en"; preview = "phaseTwo(false)"; phase = "Phase2"; inputMode = "EmulatedGamepad"; modal = $null; reducedMotion = $false; colorAssist = $false; textScale = 1.0; failure = $false; primary = $true; jumpHidden = $true; camera = [double[]](790,42,102); look = [double[]](680,6,0) }
        )
    },
    [ordered]@{
        name = "Todo 6 Apple iPhone 14 Pro Max Landscape Touch"; form = "Phone"; width = 932; height = 430; density = 460
        left = 59; top = 12; right = 59; bottom = 21
        captures = @(
            [ordered]@{ id = "phone-touch-phase1"; file = "phone-touch-phase1.png"; locale = "en"; preview = "phaseOne()"; phase = "Phase1"; inputMode = "Touch"; modal = $null; reducedMotion = $false; colorAssist = $false; textScale = 1.0; failure = $false; primary = $true; jumpHidden = $false; camera = [double[]](238,75,238); look = [double[]](0,7,0) },
            [ordered]@{ id = "phone-touch-phase2-jump-hidden"; file = "phone-touch-phase2-jump-hidden.png"; locale = "ko"; preview = "phaseTwo(true)"; phase = "Phase2"; inputMode = "Touch"; modal = $null; reducedMotion = $false; colorAssist = $true; textScale = 1.0; failure = $false; primary = $true; jumpHidden = $true; camera = [double[]](238,75,238); look = [double[]](0,7,0) }
        )
    },
    [ordered]@{
        name = "Todo 6 Apple iPad Pro 11 Landscape Touch"; form = "Tablet"; width = 1194; height = 834; density = 264
        left = 24; top = 24; right = 24; bottom = 24
        captures = @(
            [ordered]@{ id = "tablet-touch-phase1-ko"; file = "tablet-touch-phase1-ko.png"; locale = "ko"; preview = "phaseOne()"; phase = "Phase1"; inputMode = "Touch"; modal = $null; reducedMotion = $false; colorAssist = $true; textScale = 1.0; failure = $false; primary = $true; jumpHidden = $false; camera = [double[]](790,42,102); look = [double[]](680,6,0) }
        )
    }
)

$baselinePids = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$session = $null
$studioProcess = $null
$studioId = $null
$mcpSessionProcessId = $null
$mcpProxyProcessId = $null
$worldResult = $null
$deviceResults = [Collections.Generic.List[object]]::new()
$captureResults = [Collections.Generic.List[object]]::new()
$registrationAttempts = [Collections.Generic.List[object]]::new()
$cleanup = [ordered]@{
    deviceNamesRequested = @($devices | ForEach-Object { $_.name })
    deviceRemoval = @()
    studioRequested = @()
    studioForced = @()
    studioRemaining = @()
    mcpRequested = @()
    mcpForced = @()
    mcpRemaining = @()
    userOwnedClosed = 0
}
$failure = $null
$status = "FAIL"

try {
    $session = Start-McpSession
    $mcpSessionProcessId = $session.process.Id
    $studioProcess = Start-Process -FilePath (Get-FoodChainStudioExecutable) -ArgumentList @("--task", "EditFile", "--localPlaceFile", $placePath) -WindowStyle Normal -PassThru
    $cleanup.studioRequested = @($studioProcess.Id)
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($RegistrationTimeoutSeconds)
    do {
        Start-Sleep -Milliseconds 750
        $list = Invoke-McpSession -Session $session -Operation "ListStudios" -TimeoutSeconds 30
        $parsed = Convert-EmbeddedJson -Value $list.payload.parsed
        $matches = @($parsed.studios | Where-Object { $_.name -ceq [IO.Path]::GetFileName($placePath) })
        $registrationAttempts.Add([ordered]@{
            at = [DateTimeOffset]::Now.ToString("o")
            exactNameCount = $matches.Count
            launchedStudioPid = $studioProcess.Id
        })
        if ($matches.Count -eq 1) { $studioId = [string]$matches[0].id; break }
    } while ([DateTimeOffset]::UtcNow -lt $deadline)
    if (-not $studioId) { throw "TODO6_VISUAL_STUDIO_REGISTRATION_TIMEOUT" }

    $worldCode = @'
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local world = game:GetService("ServerScriptService"):WaitForChild("World")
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
if workspace.CurrentCamera then workspace.CurrentCamera.FieldOfView = 70 end
return HttpService:JSONEncode({ first = firstReport, second = secondReport })
'@
    $worldRun = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $worldCode -TimeoutSeconds 60
    if ($worldRun.payload.isError) { throw "TODO6_VISUAL_WORLD_TOOL_ERROR: $($worldRun.payload.text)" }
    $worldResult = Convert-EmbeddedJson -Value $worldRun.payload.parsed
    if (-not $worldResult.first.ok -or -not $worldResult.second.ok) { throw "TODO6_VISUAL_WORLD_INVALID" }
    if ($worldResult.first.fingerprint -cne $worldResult.second.fingerprint) { throw "TODO6_VISUAL_WORLD_NONDETERMINISTIC" }

    foreach ($device in $devices) {
        $deviceRun = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code (New-DeviceCode -Device $device) -TimeoutSeconds 30
        if ($deviceRun.payload.isError) { throw "TODO6_VISUAL_DEVICE_TOOL_ERROR: device=$($device.name) text=$($deviceRun.payload.text)" }
        $deviceResult = Convert-EmbeddedJson -Value $deviceRun.payload.parsed
        if ($deviceResult.active -cne $device.name -or $deviceResult.width -ne $device.width -or $deviceResult.height -ne $device.height) {
            throw "TODO6_VISUAL_DEVICE_MISMATCH: device=$($device.name) actual=$($deviceResult.active):$($deviceResult.width)x$($deviceResult.height)"
        }
        $deviceResults.Add([ordered]@{ requested = $device; observed = $deviceResult })

        foreach ($captureSpec in $device.captures) {
            $mountRun = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code (New-MountCode -Device $device -Capture $captureSpec) -TimeoutSeconds 30
            if ($mountRun.payload.isError) { throw "TODO6_VISUAL_MOUNT_TOOL_ERROR: capture=$($captureSpec.id) text=$($mountRun.payload.text)" }
            $layoutEvidence = Convert-EmbeddedJson -Value $mountRun.payload.parsed
            if (-not $layoutEvidence.layout.ok -or @($layoutEvidence.layout.issues).Count -ne 0) { throw "TODO6_VISUAL_LAYOUT_INVALID: capture=$($captureSpec.id)" }
            if ($layoutEvidence.root.width -ne $device.width -or $layoutEvidence.root.height -ne $device.height) { throw "TODO6_VISUAL_ROOT_DIMENSIONS_INVALID: capture=$($captureSpec.id)" }
            if ($layoutEvidence.simulator.width -ne $device.width -or $layoutEvidence.simulator.height -ne $device.height) { throw "TODO6_VISUAL_SIMULATOR_DIMENSIONS_INVALID: capture=$($captureSpec.id)" }
            if (@($layoutEvidence.clippedText).Count -ne 0) { throw "TODO6_VISUAL_TEXT_CLIPPED: capture=$($captureSpec.id) ids=$($layoutEvidence.clippedText -join ',')" }
			if ($layoutEvidence.instructionTextCount -ne 0) { throw "TODO6_VISUAL_INSTRUCTION_TEXT: capture=$($captureSpec.id) count=$($layoutEvidence.instructionTextCount)" }
			if ($layoutEvidence.camera.fieldOfView -ne 70) { throw "TODO6_VISUAL_CAMERA_FOV: capture=$($captureSpec.id) actual=$($layoutEvidence.camera.fieldOfView)" }
			if ($captureSpec.jumpHidden -and $layoutEvidence.jumpControlCount -ne 0) { throw "TODO6_VISUAL_PHASE2_JUMP_VISIBLE: capture=$($captureSpec.id)" }
			$expectedControlSizes = @{ "hud.control.attack" = 72; "hud.control.interact" = 64; "hud.control.dash" = 56; "hud.control.activeOne" = 56; "hud.control.activeTwo" = 56; "hud.control.context" = 56; "hud.control.compass" = 56 }
			foreach ($control in @($layoutEvidence.controls)) {
				if ($expectedControlSizes.ContainsKey([string]$control.id)) {
					$expectedSize = $expectedControlSizes[[string]$control.id]
					if ($control.width -ne $expectedSize -or $control.height -ne $expectedSize) { throw "TODO6_VISUAL_CONTROL_SIZE: capture=$($captureSpec.id) id=$($control.id) actual=$($control.width)x$($control.height) expected=$expectedSize" }
				}
			}
			if ($captureSpec.inputMode -ceq "Touch") {
				$requiredTouchControls = @("hud.control.attack", "hud.control.dash", "hud.control.activeOne", "hud.control.activeTwo", "hud.control.interact", "hud.control.context", "hud.control.compass", "hud.control.inventory")
				foreach ($stableId in $requiredTouchControls) {
					$mounted = @($layoutEvidence.controls | Where-Object { $_.id -ceq $stableId })
					if ($mounted.Count -ne 1) { throw "TODO6_VISUAL_TOUCH_CONTROL_MISSING: capture=$($captureSpec.id) id=$stableId count=$($mounted.Count)" }
					if ($stableId -ceq "hud.control.compass" -and -not $mounted[0].active) { throw "TODO6_VISUAL_COMPASS_INACTIVE: capture=$($captureSpec.id)" }
				}
			}
            if ($layoutEvidence.debug.ownedScreenGuis -ne 1 -or $layoutEvidence.debug.ownedRoots -ne 1 -or @($layoutEvidence.debug.duplicateStableIds).Count -ne 0) { throw "TODO6_VISUAL_LIFECYCLE_INVALID: capture=$($captureSpec.id)" }
            if ($captureSpec.locale -ceq "ko" -and $layoutEvidence.nonAsciiCodepoints -le 0) { throw "TODO6_VISUAL_KOREAN_MISSING: capture=$($captureSpec.id)" }
            if ($captureSpec.failure -and ($null -eq $layoutEvidence.toastMetric -or -not $layoutEvidence.toastMetric.fits)) { throw "TODO6_VISUAL_LONG_TRANSLATION_INVALID" }

            $capture = Invoke-McpSession -Session $session -Operation "ScreenCapture" -StudioId $studioId -CaptureId $captureSpec.id -CameraPosition $captureSpec.camera -LookAtPosition $captureSpec.look -TimeoutSeconds 90
            $rawPath = Join-Path $rawDirectory "$($captureSpec.id).jpg"
            Save-ScreenCapture -Response $capture -Path $rawPath -CaptureId $captureSpec.id
            $logicalPath = if ($captureSpec.failure) { $failureImage } else { Join-Path $screenshots $captureSpec.file }
            $pixels = Convert-RawCapture -RawPath $rawPath -OutputPng $logicalPath -ExpectedWidth $device.width -ExpectedHeight $device.height
            $captureResults.Add([ordered]@{
                id = $captureSpec.id
                primary = [bool]$captureSpec.primary
                failureCase = [bool]$captureSpec.failure
                locale = $captureSpec.locale
                namedDevicePreset = $device.name
                expectedViewport = [ordered]@{ width = $device.width; height = $device.height; safeInsets = [ordered]@{ left = $device.left; top = $device.top; right = $device.right; bottom = $device.bottom } }
                visibleStudioRequired = $true
                visibleReason = "Roblox Studio device emulator and rendered viewport pixel capture"
                layout = $layoutEvidence
                pixels = $pixels
            })
        }

        $deviceName = ConvertTo-LuauString -Value ([string]$device.name)
        $removeCode = "local h=game:GetService(``HttpService``); local s=game:GetService(``StudioDeviceSimulatorService``); local stopOk,stopError=pcall(function() s:StopSimulationAsync() end); local removeOk,removeError=pcall(function() s:RemoveDeviceAsync($deviceName) end); return h:JSONEncode({stopOk=stopOk,stopError=tostring(stopError),removeOk=removeOk,removeError=tostring(removeError)})"
        $removeRun = Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $removeCode -TimeoutSeconds 30
        $removeResult = Convert-EmbeddedJson -Value $removeRun.payload.parsed
        $cleanup.deviceRemoval += [ordered]@{ name = $device.name; result = $removeResult }
        if (-not $removeResult.stopOk -or -not $removeResult.removeOk) { throw "TODO6_VISUAL_DEVICE_CLEANUP_FAILED: $($device.name)" }
    }
    $status = "PASS"
} catch {
    $failure = $_.Exception.Message
} finally {
    if ($session -and $studioId) {
        foreach ($device in $devices) {
            try {
                $deviceName = ConvertTo-LuauString -Value ([string]$device.name)
                $cleanupCode = "local h=game:GetService(``HttpService``); local s=game:GetService(``StudioDeviceSimulatorService``); local stopOk=pcall(function() s:StopSimulationAsync() end); local removeOk=pcall(function() s:RemoveDeviceAsync($deviceName) end); return h:JSONEncode({stopOk=stopOk,removeOk=removeOk})"
                [void](Invoke-McpSession -Session $session -Operation "RunCode" -StudioId $studioId -Code $cleanupCode -TimeoutSeconds 20)
            } catch {}
        }
    }
    if ($session) { $mcpProxyProcessId = $session.proxyProcessId }
    Stop-McpSession -Session $session
    $cleanup.mcpRequested = @($mcpSessionProcessId, $mcpProxyProcessId | Where-Object { $null -ne $_ })
    foreach ($processId in $cleanup.mcpRequested) {
        if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            $cleanup.mcpForced += $processId
        }
    }
    if ($studioProcess -and (Get-Process -Id $studioProcess.Id -ErrorAction SilentlyContinue)) {
        try { $studioProcess.CloseMainWindow() | Out-Null } catch {}
        if (-not $studioProcess.WaitForExit(3000)) {
            Stop-Process -Id $studioProcess.Id -Force -ErrorAction SilentlyContinue
            $cleanup.studioForced += $studioProcess.Id
        }
    }
    Start-Sleep -Seconds 1
    $cleanup.studioRemaining = @($cleanup.studioRequested | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
    $cleanup.mcpRemaining = @($cleanup.mcpRequested | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
}

$primaryCaptures = @($captureResults | Where-Object { $_.primary })
$failureCaptures = @($captureResults | Where-Object { $_.failureCase })
$result = [ordered]@{
    schemaVersion = 1
    status = if (
        $status -ceq "PASS" -and
        $primaryCaptures.Count -eq 5 -and
        $failureCaptures.Count -eq 0 -and
        @($cleanup.studioRemaining).Count -eq 0 -and
        @($cleanup.mcpRemaining).Count -eq 0
    ) { "PASS" } else { "FAIL" }
    failure = $failure
    root = $root
    place = $placePath
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    studioId = $studioId
    launch = [ordered]@{
        visible = $true
        reason = "Device emulator and real rendered viewport capture require a visible task-owned Studio window"
        studioProcessId = if ($studioProcess) { $studioProcess.Id } else { $null }
        mcpSessionProcessId = $mcpSessionProcessId
        mcpProxyProcessId = $mcpProxyProcessId
        baselinePids = $baselinePids
    }
    registrationAttempts = @($registrationAttempts)
    world = $worldResult
    devices = @($deviceResults)
    captures = @($captureResults)
    counts = [ordered]@{ total = @($captureResults).Count; primaryViewports = $primaryCaptures.Count; failure = $failureCaptures.Count }
    cleanup = $cleanup
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}
Write-FoodChainJson -Value $result -Path $output -Depth 100
$result | ConvertTo-Json -Depth 100
if ($result.status -cne "PASS") { exit 1 }
