[CmdletBinding()]
param(
    [ValidateSet("pin", "red", "happy", "failure", "action")][string]$Mode = "happy",
    [int]$Seed = 7302018,
    [string]$ReportPath = ".omo/evidence/todo18-ui-green/ui-$Mode.json",
    [ValidateRange(10, 120)][int]$TimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")

$root = Get-FoodChainRoot
$reportPath = Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO18_UI_REPORT_OUTSIDE_ROOT"
$startedAt = [DateTimeOffset]::UtcNow
$bundlePath = Join-Path $root (".tmp/todo18-ui-" + [Guid]::NewGuid().ToString("N") + ".luau")
$raw = ""
$exitCode = 1
$results = @()

function Get-Todo18UiBody([string]$Path, [hashtable]$Replace) {
    $body = (Get-Content -LiteralPath (Join-Path $root $Path) -Raw).Replace("--!strict`n", "").Replace("export type ", "type ")
    foreach ($entry in $Replace.GetEnumerator()) { $body = $body.Replace([string]$entry.Key, [string]$entry.Value) }
    return $body
}

try {
    if ($Mode -eq "pin") {
        $config = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Config/ExternalIds.luau") -Raw
        $modal = Get-Content -LiteralPath (Join-Path $root "src/StarterGui/App/ModalView.luau") -Raw
        $allDisabled = ([regex]::Matches($config, "(?m)^\s*Enabled = false")).Count -eq 1 -and ([regex]::Matches($config, "(?m)^\s*PromptEnabled = false")).Count -eq 1 -and ([regex]::Matches($config, "(?m)^\s*PurchaseUiEnabled = false")).Count -eq 1 -and ([regex]::Matches($config, 'disabled\("[A-Za-z0-9]+"\)')).Count -eq 4
        $defaultDisabledShop = $modal.Contains('"modal.shop.disabled"') -and $modal.Contains("PurchasePresentation.resolve(ExternalIds.Products, preview.purchase)")
        $pinPassed = $allDisabled -and $defaultDisabledShop
        $results += [ordered]@{ class = "pin"; test = "disabled-commerce-default-renders-zero-prompt-cards"; status = if ($pinPassed) { "PASS" } else { "FAIL" }; observable = "disabledProducts=4 resolverConsumer=$defaultDisabledShop expectedVisibleRows=0" }
        $exitCode = if ($pinPassed) { 0 } else { 1 }
    } elseif ($Mode -eq "action") {
        $tokens = Get-Todo18UiBody "src/StarterGui/App/DesignTokens.luau" @{}
        $primitives = Get-Todo18UiBody "src/StarterGui/App/UiPrimitives.luau" @{
            'local Tokens = require(script.Parent.DesignTokens)' = 'local Tokens = Todo18Tokens'
        }
        $presentation = Get-Todo18UiBody "src/StarterGui/App/PurchasePresentation.luau" @{}
        $modal = Get-Todo18UiBody "src/StarterGui/App/ModalView.luau" @{
            'local Primitives = require(script.Parent.UiPrimitives)' = 'local Primitives = Todo18Primitives'
            'local PurchasePresentation = require(script.Parent.PurchasePresentation)' = 'local PurchasePresentation = Todo18PurchasePresentation'
            'local Tokens = require(script.Parent.DesignTokens)' = 'local Tokens = Todo18Tokens'
            'local Types = require(script.Parent.AppTypes)' = 'local Types = {}'
            'local ReplicatedStorage = game:GetService("ReplicatedStorage")' = 'local ReplicatedStorage = {}'
            'local ExternalIds = require(ReplicatedStorage.Shared.Config.ExternalIds)' = 'local ExternalIds = { Products = {} }'
        }
        $suite = Get-Todo18UiBody "tests/integration/PurchaseUiSuite.luau" @{
            'local StarterGui = game:GetService("StarterGui")' = ''
            'local ModalView = require(StarterGui.App.ModalView)' = 'local ModalView = Todo18ModalView'
            'local PurchasePresentation = require(StarterGui.App.PurchasePresentation)' = 'local PurchasePresentation = Todo18PurchasePresentation'
        }
        $bundle = @"
local function signal()
    local handlers = {}
    local value = {}
    function value:Connect(handler)
        local entry = { handler = handler, connected = true }
        table.insert(handlers, entry)
        return { Disconnect = function() entry.connected = false end }
    end
    function value:Fire(...)
        for _, entry in ipairs(handlers) do if entry.connected then entry.handler(...) end end
    end
    return value
end
local objectMethods = {}
function objectMethods:SetAttribute(key, value) self._attributes[key] = value end
function objectMethods:GetAttribute(key) return self._attributes[key] end
function objectMethods:GetChildren()
    local children = {}
    for _, child in pairs(self._children) do table.insert(children, child) end
    return children
end
function objectMethods:GetDescendants()
    local descendants = {}
    local function visit(parent)
        for _, child in ipairs(parent:GetChildren()) do table.insert(descendants, child); visit(child) end
    end
    visit(self)
    return descendants
end
function objectMethods:FindFirstChild(name) return self._children[name] end
function objectMethods:IsA(className)
    return self._className == className
        or (className == "GuiObject" and (self._className == "Frame" or self._className == "TextButton" or self._className == "TextLabel"))
end
function objectMethods:Destroy()
    local parent = rawget(self, "Parent")
    if parent ~= nil and parent._children ~= nil and self.Name ~= nil then parent._children[self.Name] = nil end
    rawset(self, "Parent", nil)
    self._destroyed = true
end
function objectMethods:Activate()
    if self._className == "TextButton" then self.Activated:Fire() end
end
local function makeObject(className)
    local value = {
        _className = className,
        _children = {},
        _attributes = {},
        MouseEnter = signal(), MouseLeave = signal(), SelectionGained = signal(), SelectionLost = signal(), Activated = signal(),
    }
    return setmetatable(value, {
        __index = objectMethods,
        __newindex = function(self, key, nextValue)
            if key == "Parent" then
                local prior = rawget(self, "Parent")
                if prior ~= nil and prior._children ~= nil and self.Name ~= nil then prior._children[self.Name] = nil end
                rawset(self, key, nextValue)
                if nextValue ~= nil and self.Name ~= nil then nextValue._children[self.Name] = self end
            elseif key == "Name" then
                local parent = rawget(self, "Parent")
                local priorName = rawget(self, "Name")
                if parent ~= nil and priorName ~= nil then parent._children[priorName] = nil end
                rawset(self, key, nextValue)
                if parent ~= nil then parent._children[nextValue] = self end
            else
                rawset(self, key, nextValue)
            end
        end,
    })
end
Instance = { new = makeObject }
Color3 = { fromRGB = function(red, green, blue)
    local color = { red = red, green = green, blue = blue }
    function color:Lerp(_other, _alpha) return self end
    return color
end }
Vector2 = { zero = { X = 0, Y = 0 }, new = function(x, y) return { X = x, Y = y } end }
UDim = { new = function(scale, offset) return { Scale = scale, Offset = offset } end }
UDim2 = {
    fromOffset = function(x, y) return { X = x, Y = y } end,
    fromScale = function(x, y) return { XScale = x, YScale = y } end,
    new = function(xs, xo, ys, yo) return { XS = xs, XO = xo, YS = ys, YO = yo } end,
}
Enum = {
    Font = { Gotham = "Gotham", GothamBold = "GothamBold" },
    ApplyStrokeMode = { Border = "Border" },
    TextXAlignment = { Left = "Left", Right = "Right", Center = "Center" },
    TextYAlignment = { Center = "Center" },
    TextTruncate = { None = "None" },
}
local Todo18Tokens = (function() $tokens end)()
local Todo18Primitives = (function() $primitives end)()
local Todo18PurchasePresentation = (function() $presentation end)()
local Todo18ModalView = (function() $modal end)()
local PurchaseUiSuite = (function() $suite end)()
local target = nil
for _, testCase in ipairs(PurchaseUiSuite.tests) do
    if testCase.name == "rendered-purchase-action-invokes-approved-prompt-once-and-guards-disabled-rows" then target = testCase end
end
if target == nil then error("TODO18_UI_ACTION_CASE_MISSING") end
local ok, observable = xpcall(function() return target.run($Seed) end, debug.traceback)
if not ok then error("TODO18_UI_ACTION_FAILED:" .. tostring(observable)) end
local function serialize(value)
    if type(value) ~= "table" then return tostring(value) end
    local keys, rows = {}, {}
    for key in pairs(value) do table.insert(keys, key) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do table.insert(rows, tostring(key) .. "=" .. serialize(value[key])) end
    return "{" .. table.concat(rows, ",") .. "}"
end
print("TODO18_UI_CASE_OK|action|" .. target.name .. "|" .. serialize(observable))
print("FOOD_CHAIN_TESTS_OK|todo18-ui|action|1")
"@
        [IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
        $process = Invoke-FoodChainProcess -FileName (Get-Command luau -ErrorAction Stop).Source -Arguments @($bundlePath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
        $raw = ($process.stdout + "`n" + $process.stderr).Trim()
        $exitCode = $process.exitCode
        if ($process.timedOut -or $exitCode -ne 0) { throw "TODO18_UI_ACTION_LUAU_FAILED:$raw" }
        if ($raw -notmatch "FOOD_CHAIN_TESTS_OK\|todo18-ui\|action\|1") { throw "TODO18_UI_ACTION_PARSED_SUCCESS_MISSING" }
        $actionLine = @($raw -split "`r?`n" | Where-Object { $_ -like "TODO18_UI_CASE_OK|action|*" })
        if ($actionLine.Count -ne 1) { throw "TODO18_UI_ACTION_RESULT_MISSING" }
        $parts = $actionLine[0].Split('|', 4)
        $results += [ordered]@{ class = $parts[1]; test = $parts[2]; status = "PASS"; observable = $parts[3] }
    } elseif ($Mode -eq "red" -and -not (Test-Path -LiteralPath (Join-Path $root "src/StarterGui/App/PurchasePresentation.luau"))) {
        $results += [ordered]@{ class = "red"; test = "approved-stock-presentation-consumer-is-absent"; status = "EXPECTED_RED"; observable = "UI_IMPLEMENTATION_ABSENT:PurchasePresentation" }
        $raw = "UI_IMPLEMENTATION_ABSENT:PurchasePresentation"
        $exitCode = 1
    } else {
        $presentation = Get-Todo18UiBody "src/StarterGui/App/PurchasePresentation.luau" @{}
        $suite = Get-Todo18UiBody "tests/integration/PurchaseUiSuite.luau" @{
            'local StarterGui = game:GetService("StarterGui")' = ''
            'local ModalView = require(StarterGui.App.ModalView)' = 'local ModalView = {}'
            'local PurchasePresentation = require(StarterGui.App.PurchasePresentation)' = 'local PurchasePresentation = Todo18PurchasePresentation'
        }
        $class = if ($Mode -eq "failure") { "failure" } else { "happy" }
        $bundle = @"
local Todo18PurchasePresentation = (function() $presentation end)()
local PurchaseUiSuite = (function() $suite end)()
local function serialize(value)
    if type(value) ~= "table" then return tostring(value) end
    local keys, rows = {}, {}
    for key in pairs(value) do table.insert(keys, key) end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do table.insert(rows, tostring(key) .. "=" .. serialize(value[key])) end
    return "{" .. table.concat(rows, ",") .. "}"
end
local passed = 0
for _, testCase in ipairs(PurchaseUiSuite.tests) do
    if testCase.class == "$class" and testCase.runtime ~= "studio" then
        local ok, observable = pcall(testCase.run, $Seed)
        if not ok then error("TODO18_UI_TEST_FAILED:" .. testCase.name .. ":" .. tostring(observable)) end
        passed += 1
        print("TODO18_UI_CASE_OK|" .. testCase.class .. "|" .. testCase.name .. "|" .. serialize(observable))
    end
end
print("FOOD_CHAIN_TESTS_OK|todo18-ui|$class|" .. tostring(passed))
"@
        [IO.File]::WriteAllText($bundlePath, $bundle, [Text.UTF8Encoding]::new($false))
        $process = Invoke-FoodChainProcess -FileName (Get-Command luau -ErrorAction Stop).Source -Arguments @($bundlePath) -WorkingDirectory $root -TimeoutSeconds $TimeoutSeconds
        $raw = ($process.stdout + "`n" + $process.stderr).Trim()
        $exitCode = $process.exitCode
        if ($process.timedOut -or $exitCode -ne 0) { throw "TODO18_UI_LUAU_FAILED:$raw" }
        foreach ($line in ($raw -split "`r?`n")) {
            if ($line -like "TODO18_UI_CASE_OK|*") {
                $parts = $line.Split('|', 4)
                $results += [ordered]@{ class = $parts[1]; test = $parts[2]; status = "PASS"; observable = $parts[3] }
            }
        }
        if ($results.Count -eq 0 -or $raw -notmatch "FOOD_CHAIN_TESTS_OK\|todo18-ui\|$class") { throw "TODO18_UI_PARSED_SUCCESS_MISSING" }
    }
} catch {
    $exitCode = 1
    $failure = $_.Exception.Message
    $raw = if ($raw) { "$raw`n$failure" } else { $failure }
} finally {
    if (Test-Path -LiteralPath $bundlePath) { Remove-Item -LiteralPath $bundlePath -Force }
}

$expectedRed = $Mode -eq "red" -and $exitCode -ne 0 -and $raw.Contains("UI_IMPLEMENTATION_ABSENT:PurchasePresentation")
$status = if ($Mode -eq "red") { if ($expectedRed) { "EXPECTED_RED" } else { "INVALID_RED" } } elseif ($exitCode -eq 0) { "PASS" } else { "FAIL" }
$report = [ordered]@{
    schemaVersion = 1
    status = $status
    suite = "todo18-ui"
    mode = $Mode
    seed = $Seed
    command = "./.tools/pwsh/pwsh -NoProfile -File scripts/run-todo18-ui-qa.ps1 -Mode $Mode -Seed $Seed"
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    treeSha = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    runtime = if ($Mode -eq "action") { "luau-cli-fake-gui" } else { "luau-cli" }
    testResult = [ordered]@{ status = if ($status -eq "PASS") { "FOOD_CHAIN_TESTS_OK" } else { $status }; passed = $results.Count; results = $results; raw = $raw }
    cleanup = [ordered]@{ temporaryBundleRemoved = -not (Test-Path -LiteralPath $bundlePath); processesStarted = if ($Mode -in @("happy", "failure", "action")) { 1 } else { 0 }; remaining = @() }
    startedAt = $startedAt.ToString("o")
    capturedAt = [DateTimeOffset]::UtcNow.ToString("o")
}
Write-FoodChainJson -Value $report -Path $reportPath -Depth 40
$report | ConvertTo-Json -Depth 40
if ($status -notin @("PASS", "EXPECTED_RED")) { exit 1 }
