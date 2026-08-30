Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-ReleaseProperty {
    param([Parameter(Mandatory)]$Value, [Parameter(Mandatory)][string]$Name)
    $property = $Value.PSObject.Properties[$Name]
    if ($null -eq $property) { throw "RELEASE_REQUIRED_FIELD_MISSING:$Name" }
    return $property.Value
}

function Assert-ReleaseSha {
    param([Parameter(Mandatory)][string]$Commit)
    if ($Commit -cnotmatch '^[0-9a-f]{40}$') { throw "RELEASE_INVALID_COMMIT_SHA:$Commit" }
}

function Assert-DisabledReleaseConfig {
    param([Parameter(Mandatory)]$Config)
    if ([int](Get-ReleaseProperty $Config "schemaVersion") -ne 1) { throw "RELEASE_CONFIG_SCHEMA_INVALID" }
    if ((Get-ReleaseProperty $Config "lane") -cne "task-23") { throw "RELEASE_CONFIG_LANE_INVALID" }
    if ((Get-ReleaseProperty $Config "publicationMode") -cne "unpublished-local-candidate") { throw "RELEASE_PUBLICATION_MODE_INVALID" }
    foreach ($field in @("placeId", "placeVersion")) {
        if ($null -ne (Get-ReleaseProperty $Config $field)) { throw "RELEASE_NON_NULL_EXTERNAL_ID:$field" }
    }
    if ([bool](Get-ReleaseProperty $Config "commerceEnabled")) { throw "RELEASE_COMMERCE_MUST_REMAIN_DISABLED" }
    $external = Get-ReleaseProperty $Config "external"
    if ([bool](Get-ReleaseProperty $external "enabled")) { throw "RELEASE_EXTERNAL_ENABLEMENT_FORBIDDEN" }
    foreach ($field in @("universeId", "developerProductId", "gamePassId")) {
        if ($null -ne (Get-ReleaseProperty $external $field)) { throw "RELEASE_NON_NULL_EXTERNAL_ID:$field" }
    }
    $cloud = Get-ReleaseProperty $Config "cloud"
    foreach ($field in @("dataStore", "marketplace")) {
        if ((Get-ReleaseProperty $cloud $field) -cne "PendingExternal") { throw "RELEASE_CLOUD_STATUS_INVALID:$field" }
    }
}

function Assert-ReleaseChecklist {
    param([Parameter(Mandatory)]$Checklist)
    if ([int](Get-ReleaseProperty $Checklist "schemaVersion") -ne 1) { throw "RELEASE_CHECKLIST_SCHEMA_INVALID" }
    $allowed = @(Get-ReleaseProperty $Checklist "allowedStatus")
    if ($allowed.Count -ne 1 -or $allowed[0] -cne "PendingExternal") { throw "RELEASE_CHECKLIST_ALLOWED_STATUS_INVALID" }
    $required = @(
        "real-device-desktop", "real-device-gamepad", "real-device-phone", "real-device-tablet",
        "authenticated-purchase", "twelve-player-closed-beta", "feel-and-balance",
        "cloud-datastore", "cloud-marketplace", "test-place-publication", "production-publication"
    )
    $items = @(Get-ReleaseProperty $Checklist "items")
    $ids = @($items | ForEach-Object { [string](Get-ReleaseProperty $_ "id") })
    if (@($ids | Select-Object -Unique).Count -ne $ids.Count) { throw "RELEASE_CHECKLIST_DUPLICATE_ID" }
    foreach ($id in $required) {
        if ($id -notin $ids) { throw "RELEASE_CHECKLIST_ITEM_MISSING:$id" }
    }
    if ($items.Count -ne $required.Count) { throw "RELEASE_CHECKLIST_UNEXPECTED_ITEM_COUNT:$($items.Count)" }
    foreach ($item in $items) {
        if ((Get-ReleaseProperty $item "status") -cne "PendingExternal") {
            throw "RELEASE_CHECKLIST_STATUS_MUST_BE_PENDING:$([string](Get-ReleaseProperty $item 'id'))"
        }
        if ([string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $item "category"))) { throw "RELEASE_CHECKLIST_CATEGORY_INVALID" }
    }
}

function Get-ReleaseTrackedHashes {
    param([Parameter(Mandatory)][string]$Root)
    $paths = @(& git -C $Root ls-files -- src tests scripts docs config default.project.json rokit.toml selene.toml stylua.toml .stylua.toml)
    if ($LASTEXITCODE -ne 0 -or $paths.Count -eq 0) { throw "RELEASE_SOURCE_ENUMERATION_FAILED" }
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($relative in @($paths | Sort-Object -Unique)) {
        $absolute = Join-Path $Root $relative
        if (-not (Test-Path -LiteralPath $absolute -PathType Leaf)) { throw "RELEASE_TRACKED_SOURCE_MISSING:$relative" }
        $records.Add([ordered]@{ path = $relative.Replace('\', '/'); sha256 = Get-FoodChainSha256 -Path $absolute })
    }
    return @($records)
}

function Assert-ReadOnlyFile {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "RELEASE_CANDIDATE_FILE_MISSING:$Path" }
    if ($IsWindows) {
        if (-not (Get-Item -LiteralPath $Path -Force).IsReadOnly) { throw "RELEASE_CANDIDATE_WRITABLE:$Path" }
        return
    }
    $mode = [IO.File]::GetUnixFileMode($Path)
    $writes = [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::GroupWrite -bor [IO.UnixFileMode]::OtherWrite
    if (($mode -band $writes) -ne 0) { throw "RELEASE_CANDIDATE_WRITABLE:$Path" }
}

function Set-ReleaseReadOnly {
    param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
    if ($IsWindows) {
        if (-not $Directory) { (Get-Item -LiteralPath $Path -Force).IsReadOnly = $true }
        return
    }
    $mode = if ($Directory) { "555" } else { "444" }
    & chmod $mode $Path
    if ($LASTEXITCODE -ne 0) { throw "RELEASE_CHMOD_FAILED:$Path" }
}

function Get-ReleaseJson {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "RELEASE_JSON_MISSING:$Path" }
    try { return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -Depth 100 } catch { throw "RELEASE_JSON_INVALID:${Path}:$($_.Exception.Message)" }
}
