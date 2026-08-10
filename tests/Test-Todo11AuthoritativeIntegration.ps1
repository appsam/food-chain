param([string]$Root = (Split-Path -Parent $PSScriptRoot))

$ErrorActionPreference = "Stop"

function Assert-Contains([string]$Text, [string]$Pattern, [string]$Code) {
    if ($Text -notmatch $Pattern) { throw $Code }
}

function Assert-NotContains([string]$Text, [string]$Pattern, [string]$Code) {
    if ($Text -match $Pattern) { throw $Code }
}

$service = Get-Content -LiteralPath (Join-Path $Root "src/ServerScriptService/Services/GadgetService.luau") -Raw
$inventory = Get-Content -LiteralPath (Join-Path $Root "src/ServerScriptService/Services/InventoryService.luau") -Raw
$model = Get-Content -LiteralPath (Join-Path $Root "src/ReplicatedStorage/Shared/Gadgets/GadgetModel.luau") -Raw
$store = Get-Content -LiteralPath (Join-Path $Root "src/ReplicatedStorage/Shared/Ports/ProfileStore.luau") -Raw
$suite = Get-Content -LiteralPath (Join-Path $Root "tests/gadgets/GadgetSuite.luau") -Raw

Assert-NotContains $service 'local function memoryStore\(' 'TODO11_PRIVATE_MEMORY_STORE_PRESENT'
Assert-Contains $service 'profileStore' 'TODO11_PROFILE_STORE_NOT_INJECTED'
Assert-Contains $service 'profileBinding' 'TODO11_PROFILE_BINDING_NOT_INJECTED'
Assert-Contains $model 'abortOperation' 'TODO11_FAILED_EFFECT_HAS_NO_COMPENSATION'
Assert-Contains $store 'kind: "abortOperation"' 'TODO11_PROFILE_PORT_ABORT_CONTRACT_MISSING'
Assert-Contains $inventory 'itemVersion' 'TODO11_AUTHORITATIVE_ITEM_VERSION_MISSING'
Assert-Contains $inventory 'slotVersion' 'TODO11_AUTHORITATIVE_SLOT_VERSION_MISSING'
Assert-Contains $suite 'authoritative-inventory-rejection-refunds-once' 'TODO11_INVENTORY_REJECTION_REGRESSION_MISSING'
Assert-Contains $suite 'authoritativeSealBefore' 'TODO11_HAPPY_SEAL_IDENTITY_ORACLE_MISSING'
Assert-Contains $suite 'authoritativeTheftBefore' 'TODO11_HAPPY_THEFT_IDENTITY_ORACLE_MISSING'
Assert-Contains $suite 'authoritativeCraftResult' 'TODO11_HAPPY_CRAFT_ORACLE_MISSING'
Assert-Contains $service 'if result\.replay ~= true then\s+if gadgetId == "SealCharm"' 'TODO11_REPLAY_OVERWRITES_AUTHORITATIVE_IDENTITY'

[pscustomobject]@{
    ok = $true
    profileStoreInjected = $true
    authoritativeVersions = $true
    rejectionCompensated = $true
    studioIdentityOracle = $true
    replayPreservesIdentityTransition = $true
} | ConvertTo-Json -Compress
