[CmdletBinding()]
param(
    [string]$Project = (Join-Path (Split-Path -Parent $PSScriptRoot) "default.project.json"),
    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

$root = Get-FoodChainRoot
$errors = [System.Collections.Generic.List[string]]::new()
$duplicateInstancePaths = [System.Collections.Generic.List[string]]::new()
$duplicateSourcePaths = [System.Collections.Generic.List[string]]::new()
$declaredPaths = [System.Collections.Generic.List[object]]::new()
$instancePaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$sourcePaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$requiredSourceRoots = @(
    "src/ReplicatedStorage/Shared",
    "src/ServerScriptService/Services",
    "src/ServerScriptService/World",
    "src/StarterPlayer/StarterPlayerScripts/Controllers",
    "src/StarterGui/App",
    "tests/shared",
    "tests/server",
    "tests/integration",
    "assets"
)

function Add-TopologyError {
    param([Parameter(Mandatory)][string]$Message)
    $errors.Add($Message)
}

function Assert-TopologySourcePath {
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string]$InstancePath
    )

    if ([IO.Path]::IsPathRooted($RelativePath)) {
        Add-TopologyError "TOPOLOGY_PATH_NOT_RELATIVE: $RelativePath"
        return
    }
    $normalized = $RelativePath.Replace("\", "/")
    $candidate = [IO.Path]::GetFullPath((Join-Path $root $normalized))
    try {
        $candidate = Assert-FoodChainDescendant -Root $root -Path $candidate -FailureName "TOPOLOGY_PATH_ESCAPE"
    } catch {
        Add-TopologyError $_.Exception.Message
        return
    }
    if (-not (Test-Path -LiteralPath $candidate)) {
        Add-TopologyError "TOPOLOGY_SOURCE_MISSING: $normalized"
        return
    }
    $item = Get-Item -LiteralPath $candidate -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        Add-TopologyError "TOPOLOGY_REPARSE_PATH: $normalized"
    }
    if (Test-Path -LiteralPath $candidate -PathType Container) {
        foreach ($child in @(Get-ChildItem -LiteralPath $candidate -Recurse -Force -ErrorAction Stop)) {
            if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                Add-TopologyError "TOPOLOGY_REPARSE_PATH: $($child.FullName)"
            }
        }
    }
    if (-not $sourcePaths.Add($normalized)) {
        $duplicateSourcePaths.Add($normalized)
    }
    $declaredPaths.Add([ordered]@{ instancePath = $InstancePath; sourcePath = $normalized })
}

function Visit-TopologyObject {
    param(
        [Parameter(Mandatory)][System.Text.Json.JsonElement]$Element,
        [Parameter()][AllowEmptyString()][string]$ParentInstancePath = ""
    )

    if ($Element.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
        Add-TopologyError "TOPOLOGY_NODE_NOT_OBJECT: $ParentInstancePath"
        return
    }
    foreach ($property in $Element.EnumerateObject()) {
        if ($property.Name.StartsWith("$", [StringComparison]::Ordinal)) { continue }
        $instancePath = if ($ParentInstancePath) { "$ParentInstancePath/$($property.Name)" } else { $property.Name }
        if (-not $instancePaths.Add($instancePath)) {
            $duplicateInstancePaths.Add($instancePath)
            Add-TopologyError "TOPOLOGY_DUPLICATE_INSTANCE_PATH: $instancePath"
        }

        $node = $property.Value
        if ($node.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
            Add-TopologyError "TOPOLOGY_NODE_NOT_OBJECT: $instancePath"
            continue
        }
        foreach ($nodeProperty in $node.EnumerateObject()) {
            if ($nodeProperty.Name -ceq '$path') {
                if ($nodeProperty.Value.ValueKind -ne [System.Text.Json.JsonValueKind]::String) {
                    Add-TopologyError "TOPOLOGY_PATH_NOT_STRING: $instancePath"
                    continue
                }
                Assert-TopologySourcePath -RelativePath $nodeProperty.Value.GetString() -InstancePath $instancePath
            }
        }
        Visit-TopologyObject -Element $node -ParentInstancePath $instancePath
    }
}

$projectPath = $null
try {
    $projectPath = if ([IO.Path]::IsPathRooted($Project)) { [IO.Path]::GetFullPath($Project) } else { [IO.Path]::GetFullPath((Join-Path $root $Project)) }
    $projectPath = Assert-FoodChainDescendant -Root $root -Path $projectPath -FailureName "TOPOLOGY_PROJECT_OUTSIDE_ROOT"
    $projectItem = Get-Item -LiteralPath $projectPath -Force
    if (($projectItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        Add-TopologyError "TOPOLOGY_REPARSE_PATH: $projectPath"
    }
    $json = Get-Content -LiteralPath $projectPath -Raw
    $document = [System.Text.Json.JsonDocument]::Parse($json)
    try {
        $rootElement = $document.RootElement
        if ($rootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
            Add-TopologyError "TOPOLOGY_PROJECT_NOT_OBJECT"
        } else {
            $treeProperties = @($rootElement.EnumerateObject() | Where-Object { $_.Name -ceq "tree" })
            if ($treeProperties.Count -ne 1) {
                Add-TopologyError "TOPOLOGY_TREE_PROPERTY_COUNT: $($treeProperties.Count)"
            } else {
                Visit-TopologyObject -Element $treeProperties[0].Value -ParentInstancePath ""
            }
        }
    } finally {
        $document.Dispose()
    }
} catch {
    Add-TopologyError "TOPOLOGY_PARSE_OR_IO_ERROR: $($_.Exception.Message)"
}

$declaredRootSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($entry in $declaredPaths) { $declaredRootSet.Add(([string]$entry.sourcePath).Replace("\", "/")) | Out-Null }
$missingRoots = @($requiredSourceRoots | Where-Object { -not $declaredRootSet.Contains($_) })
foreach ($missingRoot in $missingRoots) { Add-TopologyError "TOPOLOGY_REQUIRED_ROOT_MISSING: $missingRoot" }

$result = [ordered]@{
    schemaVersion = 1
    status = if ($errors.Count -eq 0) { "PASS" } else { "FAIL" }
    root = $root
    project = $projectPath
    requiredSourceRoots = @($requiredSourceRoots)
    declaredPaths = @($declaredPaths)
    duplicateInstancePaths = @($duplicateInstancePaths | Sort-Object -Unique)
    duplicateSourcePaths = @($duplicateSourcePaths | Sort-Object -Unique)
    missingSourceRoots = @($missingRoots)
    errors = @($errors)
    parser = "System.Text.Json.JsonDocument"
    capturedAt = [DateTimeOffset]::Now.ToString("o")
}

if ($OutputPath) {
    $output = Assert-FoodChainDescendant -Root $root -Path $OutputPath -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
    Write-FoodChainJson -Value $result -Path $output -Depth 20
}
$result | ConvertTo-Json -Depth 20
if ($result.status -cne "PASS") { exit 1 }
