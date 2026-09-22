Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-ReleaseProperty {
    param([Parameter(Mandatory)]$Value, [Parameter(Mandatory)][string]$Name)
    if ($Value -is [Collections.IDictionary] -and $Value.Contains($Name)) { return $Value[$Name] }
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
        $stream = $null
        $writeAllowed = $false
        try {
            $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
            $writeAllowed = $true
        } catch [UnauthorizedAccessException] {
        } finally {
            if ($null -ne $stream) { $stream.Dispose() }
        }
        if ($writeAllowed) { throw "RELEASE_CANDIDATE_WRITABLE:$Path" }
        return
    }
    $mode = [IO.File]::GetUnixFileMode($Path)
    $writes = [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::GroupWrite -bor [IO.UnixFileMode]::OtherWrite
    if (($mode -band $writes) -ne 0) { throw "RELEASE_CANDIDATE_WRITABLE:$Path" }
}

function Assert-ReadOnlyDirectory {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "RELEASE_CANDIDATE_DIRECTORY_MISSING:$Path" }
    if ($IsWindows) {
        $probe = Join-Path $Path (".release-write-probe-" + [Guid]::NewGuid().ToString("N"))
        $stream = $null
        $createAllowed = $false
        try {
            $stream = [IO.File]::Open($probe, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
            $createAllowed = $true
        } catch [UnauthorizedAccessException] {
        } finally {
            if ($null -ne $stream) { $stream.Dispose() }
        }
        if ($createAllowed) {
            Remove-Item -LiteralPath $probe -Force
            throw "RELEASE_CANDIDATE_DIRECTORY_WRITABLE:$Path"
        }
        return
    }
    $mode = [IO.File]::GetUnixFileMode($Path)
    $writes = [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::GroupWrite -bor [IO.UnixFileMode]::OtherWrite
    if (($mode -band $writes) -ne 0) { throw "RELEASE_CANDIDATE_DIRECTORY_WRITABLE:$Path" }
}

function Get-StudioCatalogRouteDefinitions {
    $root = Get-FoodChainRoot
    $source = Get-Content -LiteralPath (Join-Path $root "src/ReplicatedStorage/Shared/Net/StudioCatalogRouting.luau") -Raw
    $pattern = 'route\(\s*"(?<test>[^"]+)",\s*(?<players>\d+),\s*"(?<prefix>todo\d+)",\s*"(?<suite>[^"]+)",\s*"(?<mode>happy|failure)",\s*(?<profiles>nil|\{[^}]*\})\s*\)'
    $matches = @([regex]::Matches($source, $pattern, [Text.RegularExpressions.RegexOptions]::Singleline))
    if ($matches.Count -eq 0) { throw "STUDIO_QA_CATALOG_ROUTES_MISSING" }
    $routes = [System.Collections.Generic.List[object]]::new()
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($match in $matches) {
        $name = $match.Groups["test"].Value
        $players = [int]$match.Groups["players"].Value
        if (-not $names.Add($name)) { throw "STUDIO_QA_CATALOG_ROUTE_DUPLICATE:$name" }
        if ($players -notin @(1, 2, 4, 6)) { throw "STUDIO_QA_CATALOG_ROUTE_PLAYERS_INVALID:$name/$players" }
        $profiles = @([regex]::Matches($match.Groups["profiles"].Value, '"(0|50|150)"') | ForEach-Object { $_.Groups[1].Value })
        $routes.Add([ordered]@{
            test = $name
            players = $players
            prefix = $match.Groups["prefix"].Value
            suite = $match.Groups["suite"].Value
            mode = $match.Groups["mode"].Value
            profiles = $profiles
        })
    }
    return @($routes)
}

function Assert-StudioCandidateIdentity {
    param(
        [Parameter(Mandatory)][string]$CandidatePath,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha
    )
    $candidate = [IO.Path]::GetFullPath($CandidatePath)
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "RELEASE_STUDIO_CANDIDATE_MISSING:$candidate" }
    $identityPath = Join-Path (Split-Path -Parent $candidate) "identity.json"
    $identity = Get-ReleaseJson $identityPath
    if ([int](Get-ReleaseProperty $identity "schemaVersion") -ne 1) { throw "RELEASE_STUDIO_CANDIDATE_SCHEMA_INVALID" }
    if ((Get-ReleaseProperty $identity "rcSha") -cne $Commit) { throw "RELEASE_STUDIO_CANDIDATE_STALE_RCSHA" }
    if ((Get-ReleaseProperty $identity "treeSha") -cne $TreeSha) { throw "RELEASE_STUDIO_CANDIDATE_STALE_TREE" }
    if ((Get-ReleaseProperty $identity "lane") -cne "task-23") { throw "RELEASE_STUDIO_CANDIDATE_WRONG_LANE" }
    $actualHash = Get-FoodChainSha256 $candidate
    if ((Get-ReleaseProperty $identity "placeSha256") -cne $actualHash) { throw "RELEASE_STUDIO_CANDIDATE_HASH_MISMATCH" }
    if ([long](Get-ReleaseProperty $identity "placeBytes") -ne (Get-Item -LiteralPath $candidate).Length) { throw "RELEASE_STUDIO_CANDIDATE_SIZE_MISMATCH" }
    if ([bool](Get-ReleaseProperty $identity "manifestPresent") -or [bool](Get-ReleaseProperty $identity "isFrozenCandidate")) { throw "RELEASE_STUDIO_CANDIDATE_ORDER_INVALID" }
    if (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $candidate) "release-manifest.json")) { throw "RELEASE_STUDIO_CANDIDATE_MANIFEST_FORBIDDEN" }
    Assert-ReadOnlyFile $candidate
    Assert-ReadOnlyFile $identityPath
    Assert-ReadOnlyDirectory (Split-Path -Parent $candidate)
    return $identity
}

function Assert-FrozenCandidateIdentity {
    param(
        [Parameter(Mandatory)][string]$CandidatePath,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha
    )
    $candidate = [IO.Path]::GetFullPath($CandidatePath)
    $directory = Split-Path -Parent $candidate
    $manifestPath = Join-Path $directory "release-manifest.json"
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "RELEASE_FROZEN_CANDIDATE_MISSING:$candidate" }
    $manifest = Get-ReleaseJson $manifestPath
    if ((Get-ReleaseProperty $manifest "rcSha") -cne $Commit) { throw "RELEASE_FROZEN_CANDIDATE_STALE_RCSHA" }
    if ((Get-ReleaseProperty $manifest "treeSha") -cne $TreeSha) { throw "RELEASE_FROZEN_CANDIDATE_STALE_TREE" }
    if ((Get-ReleaseProperty $manifest "lane") -cne "task-23") { throw "RELEASE_FROZEN_CANDIDATE_WRONG_ORIGIN_LANE" }
    Assert-ReleaseManifestAcyclic $manifest
    $actualHash = Get-FoodChainSha256 $candidate
    if ((Get-ReleaseProperty (Get-ReleaseProperty $manifest "hashDomain") "buildSha256") -cne $actualHash) { throw "RELEASE_FROZEN_CANDIDATE_HASH_MISMATCH" }
    Assert-ReadOnlyFile $candidate
    Assert-ReadOnlyFile $manifestPath
    Assert-ReadOnlyDirectory $directory
    return [ordered]@{rcSha=$Commit;treeSha=$TreeSha;lane="F3";originLane="task-23";placeSha256=$actualHash;manifest=$manifestPath}
}

function Assert-FinalLaneContext {
    param([Parameter(Mandatory)][string]$Lane, [Parameter(Mandatory)][string]$OutputDir)
    $root = Get-FoodChainRoot
    $output = [IO.Path]::GetFullPath($OutputDir)
    $cursor = $output
    $registryPath = $null
    while ($cursor) {
        $probe = Join-Path $cursor "lane-registry.json"
        if (Test-Path -LiteralPath $probe -PathType Leaf) { $registryPath = $probe; break }
        $parent = Split-Path -Parent $cursor
        if (-not $parent -or $parent -ceq $cursor) { break }
        $cursor = $parent
    }
    if (-not $registryPath) { throw "FINAL_LANE_REGISTRY_MISSING:$output" }
    $registry = Get-ReleaseJson $registryPath
    $records = @(Get-ReleaseProperty $registry "lanes" | Where-Object { (Get-ReleaseProperty $_ "lane") -ceq $Lane })
    if ($records.Count -ne 1) { throw "FINAL_LANE_REGISTRY_ENTRY_INVALID:$Lane" }
    $record = $records[0]
    if ([IO.Path]::GetFullPath([string](Get-ReleaseProperty $record "worktree")) -cne [IO.Path]::GetFullPath($root)) { throw "FINAL_LANE_WRONG_WORKTREE:$Lane" }
    $allowedOutput = [IO.Path]::GetFullPath([string](Get-ReleaseProperty $record "output"))
    $separator = [IO.Path]::DirectorySeparatorChar
    if ($output -cne $allowedOutput -and -not $output.StartsWith($allowedOutput.TrimEnd($separator) + $separator, [StringComparison]::Ordinal)) { throw "FINAL_LANE_SHARED_WRITE_REFUSED:$output" }
    return [ordered]@{registry=$registry;record=$record;registryPath=$registryPath;output=$output}
}

function Assert-ReleaseEvidenceEnvelope {
    param([Parameter(Mandatory)]$Report)
    if ((Get-ReleaseProperty $Report "status") -cne "PASS") { throw "RELEASE_EVIDENCE_TERMINAL_PASS_REQUIRED" }
    if (-not [bool](Get-ReleaseProperty $Report "terminal")) { throw "RELEASE_EVIDENCE_TERMINAL_REQUIRED" }
    if ([bool](Get-ReleaseProperty $Report "interrupted")) { throw "RELEASE_EVIDENCE_INTERRUPTED" }
    if (-not [bool](Get-ReleaseProperty $Report "cleanupClosed")) { throw "RELEASE_EVIDENCE_CLEANUP_OPEN" }
    $attempts = @(Get-ReleaseProperty $Report "attempts")
    if ($attempts.Count -eq 0) { throw "RELEASE_EVIDENCE_ATTEMPTS_MISSING" }
    if (@($attempts | Where-Object { (Get-ReleaseProperty $_ "status") -cne "PASS" }).Count -gt 0) { throw "RELEASE_EVIDENCE_FAILED_ATTEMPT_RETAINED" }
}

function Assert-ReleaseRollbackReport {
    param([Parameter(Mandatory)]$Report)
    if ((Get-ReleaseProperty $Report "status") -cne "PASS" -or -not [bool](Get-ReleaseProperty $Report "dryRun")) { throw "RELEASE_ROLLBACK_DRY_RUN_REQUIRED" }
    if ([bool](Get-ReleaseProperty $Report "mutationPerformed") -or [bool](Get-ReleaseProperty $Report "publishAttempted")) { throw "RELEASE_ROLLBACK_MUTATION_FORBIDDEN" }
}

function Assert-ReleaseManifestAcyclic {
    param([Parameter(Mandatory)]$Manifest)
    if (@($Manifest.PSObject.Properties.Name) -contains "manifestSha256") { throw "RELEASE_MANIFEST_SELF_HASH_CYCLE" }
    $exclusions = @(Get-ReleaseProperty (Get-ReleaseProperty $Manifest "hashDomain") "exclusions")
    if ($exclusions -notcontains "release-manifest.json" -or $exclusions -notcontains "verifier-attestation") { throw "RELEASE_MANIFEST_HASH_DOMAIN_CYCLE" }
}

function Assert-ReleaseNegativeReplay {
    param([Parameter(Mandatory)]$Report, [Parameter(Mandatory)][string]$Commit)
    if ((Get-ReleaseProperty $Report "status") -cne "PASS" -or (Get-ReleaseProperty $Report "rcSha") -cne $Commit) { throw "RELEASE_NEGATIVE_REPLAY_IDENTITY_INVALID" }
    $entries = @(Get-ReleaseProperty $Report "entries")
    if ([int](Get-ReleaseProperty $Report "negativeCount") -ne 23 -or $entries.Count -ne 23) { throw "RELEASE_NEGATIVE_REPLAY_COUNT_INVALID" }
    $fixtures = @($entries | ForEach-Object { [string](Get-ReleaseProperty $_ "fixture") })
    if (@($fixtures | Select-Object -Unique).Count -ne 23) { throw "RELEASE_NEGATIVE_REPLAY_DUPLICATE_FIXTURE" }
    foreach ($entry in $entries) {
        if ((Get-ReleaseProperty $entry "status") -cne "EXPECTED_FAILURE" -or -not [bool](Get-ReleaseProperty $entry "rejected")) { throw "RELEASE_NEGATIVE_REPLAY_ENTRY_NOT_REJECTED" }
        $expected = [string](Get-ReleaseProperty $entry "expectedFailure")
        $captured = [string](Get-ReleaseProperty $entry "capturedFailure")
        $invocation = [string](Get-ReleaseProperty $entry "invocation")
        if ([string]::IsNullOrWhiteSpace($expected) -or [string]::IsNullOrWhiteSpace($invocation) -or -not $captured.Contains($expected)) { throw "RELEASE_NEGATIVE_REPLAY_INVOCATION_MISSING:$([string]$entry.fixture)" }
    }
}

function Assert-ReleasePremanifestEvidence {
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$PremanifestPath,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256
    )
    if ((Get-ReleaseProperty $Report "status") -cne "PASS" -or (Get-ReleaseProperty $Report "rcSha") -cne $Commit -or (Get-ReleaseProperty $Report "treeSha") -cne $TreeSha -or (Get-ReleaseProperty $Report "placeSha256") -cne $PlaceSha256) { throw "RELEASE_PREMANIFEST_IDENTITY_INVALID" }
    if ((Get-ReleaseProperty $Report "phase") -cne "premanifest" -or [bool](Get-ReleaseProperty $Report "manifestRead") -or [bool](Get-ReleaseProperty $Report "manifestPresent")) { throw "RELEASE_PREMANIFEST_ORDER_INVALID" }
    if ([int](Get-ReleaseProperty $Report "mappedTaskCount") -ne 23 -or [int](Get-ReleaseProperty $Report "positiveCount") -ne 23 -or @((Get-ReleaseProperty $Report "failures")).Count -ne 0) { throw "RELEASE_PREMANIFEST_TASK_COUNT_INVALID" }
    $entries = @(Get-ReleaseProperty $Report "entries")
    $tasks = @($entries | ForEach-Object { [int](Get-ReleaseProperty $_ "task") } | Sort-Object)
    if ($entries.Count -ne 23 -or @(Compare-Object $tasks @(1..23)).Count -ne 0) { throw "RELEASE_PREMANIFEST_TASK_MAPPING_INVALID" }
    foreach ($entry in $entries) {
        if ((Get-ReleaseProperty $entry "status") -cne "PASS") { throw "RELEASE_PREMANIFEST_TASK_FAILED:$([int](Get-ReleaseProperty $entry 'task'))" }
        foreach ($field in @("criterion", "invocation", "observable", "artifact")) {
            if ([string]::IsNullOrWhiteSpace([string](Get-ReleaseProperty $entry $field))) { throw "RELEASE_PREMANIFEST_ENTRY_FIELD_INVALID:$field" }
        }
    }
    Assert-ReleaseNegativeReplay -Report (Get-ReleaseJson (Join-Path (Split-Path -Parent $PremanifestPath) "premanifest-negative.json")) -Commit $Commit
    Get-ReleaseEvidenceHashRecords -Root $Root -Paths (Get-ReleasePremanifestEvidencePaths -Report $Report -PremanifestPath $PremanifestPath) | Out-Null
}

function Get-ReleaseEvidenceHashRecords {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string[]]$Paths)
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($path in $Paths) {
        $absolute = Assert-FoodChainDescendant -Root $Root -Path $path -FailureName "RELEASE_EVIDENCE_OUTSIDE_ROOT"
        if (-not (Test-Path -LiteralPath $absolute -PathType Leaf)) { throw "RELEASE_EVIDENCE_CHILD_MISSING:$absolute" }
        if (@($records | Where-Object { $_.path -ceq $absolute }).Count -ne 0) { throw "RELEASE_EVIDENCE_CHILD_DUPLICATE:$absolute" }
        $records.Add([ordered]@{path=$absolute;sha256=Get-FoodChainSha256 $absolute})
    }
    if ($records.Count -eq 0) { throw "RELEASE_EVIDENCE_CHILDREN_MISSING" }
    return @($records)
}

function Get-ReleasePremanifestEvidencePaths {
    param([Parameter(Mandatory)]$Report, [Parameter(Mandatory)][string]$PremanifestPath)
    $paths = [System.Collections.Generic.List[string]]::new()
    $paths.Add($PremanifestPath)
    $paths.Add((Join-Path (Split-Path -Parent $PremanifestPath) "premanifest-negative.json"))
    foreach ($entry in @(Get-ReleaseProperty $Report "entries")) {
        $artifact = [string](Get-ReleaseProperty $entry "artifact")
        if ($artifact -notin $paths) { $paths.Add($artifact) }
    }
    $negative = Get-ReleaseJson (Join-Path (Split-Path -Parent $PremanifestPath) "premanifest-negative.json")
    foreach ($entry in @(Get-ReleaseProperty $negative "entries")) { $paths.Add([string](Get-ReleaseProperty $entry "artifact")) }
    return @($paths)
}

function Get-ReleaseStudioEvidencePaths {
    param([Parameter(Mandatory)]$Report, [Parameter(Mandatory)][string]$StudioPath, [Parameter(Mandatory)][string]$Root)
    $paths = [System.Collections.Generic.List[string]]::new()
    $paths.Add($StudioPath)
    $children = @(Get-ReleaseProperty $Report "evidenceChildren")
    if ([int](Get-ReleaseProperty $Report "catalogRoutingSchema") -ne 1) { throw "RELEASE_STUDIO_CATALOG_ROUTING_SCHEMA_INVALID" }
    $targetedWitnesses = @(Get-ReleaseProperty $Report "targetedRuntimeWitnesses")
    if ($children.Count -ne (10 + $targetedWitnesses.Count)) { throw "RELEASE_STUDIO_EVIDENCE_CHILD_COUNT_INVALID:$($children.Count)" }
    $rawChildren = @($children | Where-Object { (Get-ReleaseProperty $_ "kind") -ceq "raw-catalog" })
    $caseChildren = @($children | Where-Object { (Get-ReleaseProperty $_ "kind") -ceq "studio-case" })
    $targetedChildren = @($children | Where-Object { (Get-ReleaseProperty $_ "kind") -ceq "targeted-catalog" })
    if ($rawChildren.Count -ne 8 -or $caseChildren.Count -ne 2 -or $targetedChildren.Count -ne $targetedWitnesses.Count) { throw "RELEASE_STUDIO_EVIDENCE_CHILD_KIND_INVALID" }
    $reportCases = @(Get-ReleaseProperty $Report "cases")
    $reportCounts = @($reportCases | ForEach-Object { [int](Get-ReleaseProperty $_ "expectedPlayers") } | Sort-Object)
    if (@(Compare-Object $reportCounts @(6,8)).Count -ne 0) { throw "RELEASE_STUDIO_EVIDENCE_CHILD_CASE_INVALID" }
    foreach ($descriptor in $children) {
        $path = Assert-FoodChainDescendant -Root $Root -Path ([string](Get-ReleaseProperty $descriptor "path")) -FailureName "RELEASE_EVIDENCE_OUTSIDE_ROOT"
        if ($path -in $paths) { throw "RELEASE_STUDIO_EVIDENCE_CHILD_DUPLICATE:$path" }
        $child = Get-ReleaseJson $path
        $kind = [string](Get-ReleaseProperty $descriptor "kind")
        $expectedPath = switch ($kind) {
            "raw-catalog" { Join-Path (Split-Path -Parent $StudioPath) "studio-catalog-raw-$([string](Get-ReleaseProperty $descriptor 'device'))-$([int](Get-ReleaseProperty $descriptor 'latencyMs')).json"; break }
            "studio-case" { Join-Path (Split-Path -Parent $StudioPath) "studio-$([string](Get-ReleaseProperty $descriptor 'case')).json"; break }
            "targeted-catalog" {
                $safeTestName = [regex]::Replace([string](Get-ReleaseProperty $descriptor "test"), '[^a-zA-Z0-9_-]', '-')
                $profile = Get-ReleaseProperty $descriptor "profile"
                $profileLabel = if ($null -eq $profile) { "default" } else { [string]$profile }
                Join-Path (Split-Path -Parent $StudioPath) "studio-catalog-targeted-$safeTestName-$profileLabel.json"
                break
            }
            default { throw "RELEASE_STUDIO_EVIDENCE_CHILD_KIND_INVALID:$kind" }
        }
        if ([IO.Path]::GetFullPath($path) -cne [IO.Path]::GetFullPath($expectedPath)) { throw "RELEASE_STUDIO_EVIDENCE_CHILD_PATH_INVALID:$path" }
        if ((Get-ReleaseProperty $child "status") -cne "PASS" -or (Get-ReleaseProperty $child "kind") -cne $kind -or
            (Get-ReleaseProperty $child "rcSha") -cne (Get-ReleaseProperty $Report "rcSha") -or
            (Get-ReleaseProperty $child "treeSha") -cne (Get-ReleaseProperty $Report "treeSha") -or
            (Get-ReleaseProperty $child "placeSha256") -cne (Get-ReleaseProperty $Report "placeSha256")) {
            throw "RELEASE_STUDIO_EVIDENCE_CHILD_IDENTITY_INVALID:$path"
        }
        if ($kind -ceq "raw-catalog") {
            $device = [string](Get-ReleaseProperty $descriptor "device")
            $latencyMs = [int](Get-ReleaseProperty $descriptor "latencyMs")
            $witnesses = @(Get-ReleaseProperty $Report "runtimeWitnesses")
            $match = @($witnesses | Where-Object { (Get-ReleaseProperty $_ "device") -ceq $device -and [int](Get-ReleaseProperty $_ "latencyMs") -eq $latencyMs })
            if ($match.Count -ne 1 -or (Get-ReleaseProperty $child "device") -cne $device -or [int](Get-ReleaseProperty $child "latencyMs") -ne $latencyMs -or
                (Get-ReleaseProperty $child "rawCatalog" | ConvertTo-Json -Depth 100 -Compress) -cne (Get-ReleaseProperty $match[0] "result" | ConvertTo-Json -Depth 100 -Compress)) {
                throw "RELEASE_STUDIO_EVIDENCE_CHILD_RAW_INVALID:$path"
            }
        } elseif ($kind -ceq "studio-case") {
            $caseName = [string](Get-ReleaseProperty $descriptor "case")
            $players = [int](Get-ReleaseProperty $descriptor "expectedPlayers")
            $matches = @($reportCases | Where-Object { (Get-ReleaseProperty $_ "case") -ceq $caseName -and [int](Get-ReleaseProperty $_ "expectedPlayers") -eq $players })
            if ($matches.Count -ne 1 -or (Get-ReleaseProperty $child "case") -cne $caseName -or [int](Get-ReleaseProperty $child "expectedPlayers") -ne $players) {
                throw "RELEASE_STUDIO_EVIDENCE_CHILD_CASE_INVALID:$path"
            }
            if (($child | ConvertTo-Json -Depth 100 -Compress) -cne ($matches[0] | ConvertTo-Json -Depth 100 -Compress)) {
                throw "RELEASE_STUDIO_EVIDENCE_CHILD_CASE_PAYLOAD_INVALID:$path"
            }
        } else {
            $test = [string](Get-ReleaseProperty $descriptor "test")
            $players = [int](Get-ReleaseProperty $descriptor "expectedPlayers")
            $profile = Get-ReleaseProperty $descriptor "profile"
            $matches = @($targetedWitnesses | Where-Object {
                (Get-ReleaseProperty $_ "test") -ceq $test -and
                [int](Get-ReleaseProperty $_ "expectedPlayers") -eq $players -and
                [string](Get-ReleaseProperty $_ "profile") -ceq [string]$profile
            })
            if ($matches.Count -ne 1 -or (Get-ReleaseProperty $child "test") -cne $test -or [int](Get-ReleaseProperty $child "expectedPlayers") -ne $players -or
                (Get-ReleaseProperty $child "rawCatalog" | ConvertTo-Json -Depth 100 -Compress) -cne (Get-ReleaseProperty $matches[0] "result" | ConvertTo-Json -Depth 100 -Compress) -or
                (Get-ReleaseProperty $child "capture" | ConvertTo-Json -Depth 100 -Compress) -cne (Get-ReleaseProperty $matches[0] "capture" | ConvertTo-Json -Depth 100 -Compress)) {
                throw "RELEASE_STUDIO_EVIDENCE_CHILD_TARGETED_INVALID:$path"
            }
        }
        $paths.Add($path)
    }
    return @($paths)
}

function Assert-StudioCatalogEvidence {
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256,
        [switch]$AllowPremanifestBootstrap
    )
    if (@($Report.PSObject.Properties.Name) -notcontains "rawCatalog") { throw "RELEASE_STUDIO_CATALOG_RAW_MISSING" }
    if ((Get-ReleaseProperty $Report "evidenceRole") -ceq "premanifest-bootstrap" -and -not $AllowPremanifestBootstrap) { throw "RELEASE_STUDIO_BOOTSTRAP_NOT_FINAL_CATALOG" }
    if ((Get-ReleaseProperty $Report "status") -cne "PASS" -or (Get-ReleaseProperty $Report "rcSha") -cne $Commit -or (Get-ReleaseProperty $Report "treeSha") -cne $TreeSha -or (Get-ReleaseProperty $Report "placeSha256") -cne $PlaceSha256) { throw "RELEASE_STUDIO_CATALOG_IDENTITY_INVALID" }
    if (@($Report.PSObject.Properties.Name) -notcontains "catalogRoutingSchema" -or [int](Get-ReleaseProperty $Report "catalogRoutingSchema") -ne 1) { throw "RELEASE_STUDIO_CATALOG_ROUTING_SCHEMA_INVALID" }
    $cases = @(Get-ReleaseProperty $Report "cases")
    $counts = @($cases | ForEach-Object { [int](Get-ReleaseProperty $_ "expectedPlayers") } | Sort-Object)
    if (@(Compare-Object $counts @(6,8)).Count -ne 0) { throw "RELEASE_STUDIO_CATALOG_TASK22_CASE_MISSING" }
    foreach ($case in $cases) {
        if ([double](Get-ReleaseProperty $case "processSeconds") -gt 615) { throw "RELEASE_STUDIO_PROCESS_BUDGET_EXCEEDED" }
        if ([int](Get-ReleaseProperty (Get-ReleaseProperty $case "result") "projectErrors") -ne 0) { throw "RELEASE_STUDIO_PROJECT_ERROR" }
    }
    $raw = Get-ReleaseProperty $Report "rawCatalog"
    if ($null -eq $raw -or (Get-ReleaseProperty $raw "status") -cne "FOOD_CHAIN_TESTS_OK") { throw "RELEASE_STUDIO_CATALOG_RAW_MISSING" }
    if ([int](Get-ReleaseProperty $raw "failed") -ne 0 -or [int](Get-ReleaseProperty $raw "testCount") -le 0) { throw "RELEASE_STUDIO_CATALOG_RAW_FAILED" }
    $rawResults = @(Get-ReleaseProperty $raw "results")
    $witnesses = @(Get-ReleaseProperty $Report "runtimeWitnesses")
    if ($witnesses.Count -ne 8) { throw "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_COUNT_INVALID:$($witnesses.Count)" }
    $coordinates = [System.Collections.Generic.List[string]]::new()
    foreach ($witness in $witnesses) {
        $device = [string](Get-ReleaseProperty $witness "device")
        $latencyMs = [int](Get-ReleaseProperty $witness "latencyMs")
        $coordinate = "$device/$latencyMs"
        if ($device -notin @("desktop","gamepad","phone","tablet") -or $latencyMs -notin @(50,150) -or $coordinate -in $coordinates) { throw "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_INVALID:$coordinate" }
        $coordinates.Add($coordinate)
        $result = Get-ReleaseProperty $witness "result"
        if ((Get-ReleaseProperty $witness "status") -cne "PASS" -or -not [bool](Get-ReleaseProperty $witness "runtimeWitnessed") -or
            (Get-ReleaseProperty $result "status") -cne "FOOD_CHAIN_TESTS_OK" -or [int](Get-ReleaseProperty $result "failed") -ne 0 -or [int](Get-ReleaseProperty $result "testCount") -le 0 -or
            (Get-ReleaseProperty $result "device") -cne $device -or [int](Get-ReleaseProperty $result "latencyMs") -ne $latencyMs -or -not [bool](Get-ReleaseProperty $result "runtimeWitnessed")) {
            throw "RELEASE_STUDIO_CATALOG_RUNTIME_WITNESS_INVALID:$coordinate"
        }
    }
    $expectedCoordinates = @("desktop/50","desktop/150","gamepad/50","gamepad/150","phone/50","phone/150","tablet/50","tablet/150")
    if (@(Compare-Object @($coordinates | Sort-Object) @($expectedCoordinates | Sort-Object)).Count -ne 0) { throw "RELEASE_STUDIO_CATALOG_RUNTIME_MATRIX_INVALID" }
    $targetedWitnesses = @(Get-ReleaseProperty $Report "targetedRuntimeWitnesses")
        $expectedTargetedCount = 0
        foreach ($route in @(Get-StudioCatalogRouteDefinitions)) {
            $profiles = @($route.profiles)
            if ($profiles.Count -eq 0) { $profiles = @([string]::Empty) }
            foreach ($profileValue in $profiles) {
                $expectedTargetedCount++
                $profile = [string]$profileValue
                $matches = @($targetedWitnesses | Where-Object {
                    (Get-ReleaseProperty $_ "test") -ceq $route.test -and
                    [int](Get-ReleaseProperty $_ "expectedPlayers") -eq [int]$route.players -and
                    [string](Get-ReleaseProperty $_ "profile") -ceq $profile
                })
                if ($matches.Count -ne 1) { throw "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_MISSING:$($route.test)/$profile" }
                $witness = $matches[0]
                $result = Get-ReleaseProperty $witness "result"
                $results = @(Get-ReleaseProperty $result "results")
                $networkProfile = Get-ReleaseProperty $witness "networkProfile"
                $capture = Get-ReleaseProperty $witness "capture"
                $argumentParts = @(([string](Get-ReleaseProperty $capture "testArgument")).Split(':'))
                $cleanupSeconds = [double](Get-ReleaseProperty $capture "cleanupSeconds")
                $processSeconds = [double](Get-ReleaseProperty $capture "processSeconds")
                $timingsValid = -not [double]::IsNaN($cleanupSeconds) -and -not [double]::IsInfinity($cleanupSeconds) -and
                    -not [double]::IsNaN($processSeconds) -and -not [double]::IsInfinity($processSeconds) -and
                    $cleanupSeconds -ge 0 -and $cleanupSeconds -le 15 -and $processSeconds -ge 0 -and $processSeconds -le 600
                $argumentValid = $argumentParts.Count -ge 10 -and $argumentParts[0] -ceq $route.prefix -and
                    $argumentParts[1] -ceq $route.suite -and $argumentParts[2] -ceq $route.mode -and
                    $argumentParts[4] -ceq $route.test -and $argumentParts[5] -ceq $Commit -and
                    $argumentParts[6] -ceq $TreeSha -and $argumentParts[7] -ceq $PlaceSha256 -and
                    [long]$argumentParts[8] -gt 0 -and $argumentParts[9] -ceq "$Commit.$TreeSha.$PlaceSha256.$($argumentParts[8])" -and
                    (($profile.Length -eq 0 -and $argumentParts.Count -eq 10) -or ($argumentParts.Count -eq 11 -and $argumentParts[10] -ceq $profile))
                if ((Get-ReleaseProperty $witness "status") -cne "PASS" -or -not [bool](Get-ReleaseProperty $witness "runtimeWitnessed") -or
                    (Get-ReleaseProperty $witness "suite") -cne $route.suite -or (Get-ReleaseProperty $witness "mode") -cne $route.mode -or
                    (Get-ReleaseProperty $result "status") -cne "FOOD_CHAIN_TESTS_OK" -or [int](Get-ReleaseProperty $result "failed") -ne 0 -or
                    [int](Get-ReleaseProperty $result "testCount") -ne 1 -or -not [bool](Get-ReleaseProperty $result "runtimeWitnessed") -or
                    $results.Count -ne 1 -or (Get-ReleaseProperty $results[0] "test") -cne $route.test -or
                    (Get-ReleaseProperty $results[0] "suite") -cne $route.suite -or (Get-ReleaseProperty $results[0] "class") -cne $route.mode -or
                    (Get-ReleaseProperty $results[0] "status") -cne "PASS" -or
                    ($profile.Length -gt 0 -and ((Get-ReleaseProperty $result "device") -cne $profile -or -not [bool](Get-ReleaseProperty $networkProfile "readbackMatched"))) -or
                    -not $argumentValid -or [int](Get-ReleaseProperty $capture "launchedPlayers") -ne [int]$route.players -or
                    -not $timingsValid -or -not [bool](Get-ReleaseProperty $capture "editModeActive") -or
                    [int](Get-ReleaseProperty $capture "childProcessCount") -ne 0 -or (Get-ReleaseProperty $capture "terminalStatus") -cne "FOOD_CHAIN_TESTS_OK" -or
                    [int](Get-ReleaseProperty $capture "terminalResultCount") -ne 1 -or
                    ((Get-ReleaseProperty $capture "result" | ConvertTo-Json -Depth 100 -Compress) -cne ($result | ConvertTo-Json -Depth 100 -Compress))) {
                    throw "RELEASE_STUDIO_CATALOG_TARGETED_ROUTE_INVALID:$($route.test)/$profile"
                }
            }
        }
    if ($targetedWitnesses.Count -ne $expectedTargetedCount) { throw "RELEASE_STUDIO_CATALOG_TARGETED_COUNT_INVALID:$($targetedWitnesses.Count)/$expectedTargetedCount" }
    $required = @("gadgets","recipes","abilities","utilities","combat_trade_rewind","transition_atomic","ability_pipeline","spawn_fallback","score_ledger","persistence","receipts","reconnect","late-join","localization","accessibility","console","performance","critical-injections")
    $entries = @(Get-ReleaseProperty $Report "catalogEntries")
    if ($entries.Count -ne $required.Count) { throw "RELEASE_STUDIO_CATALOG_ENTRY_COUNT_INVALID" }
    foreach ($name in $required) {
        $match = @($entries | Where-Object { (Get-ReleaseProperty $_ "name") -ceq $name })
        if ($match.Count -ne 1 -or (Get-ReleaseProperty $match[0] "status") -cne "PASS") { throw "RELEASE_STUDIO_CATALOG_CATEGORY_MISSING:$name" }
        $indexes = @(Get-ReleaseProperty $match[0] "rawResultIndexes")
        if ($name -eq "console") {
            if ($indexes.Count -ne 0) { throw "RELEASE_STUDIO_CATALOG_SOURCE_INVALID:$name" }
            continue
        }
        if ($indexes.Count -eq 0) { throw "RELEASE_STUDIO_CATALOG_SOURCE_INVALID:$name" }
        foreach ($index in $indexes) {
            if ([int]$index -lt 0 -or [int]$index -ge $rawResults.Count -or (Get-ReleaseProperty $rawResults[[int]$index] "status") -cne "PASS") { throw "RELEASE_STUDIO_CATALOG_SOURCE_FAILED:$name" }
            if (-not (Test-StudioCatalogRawResultEligibility -Category $name -Result $rawResults[[int]$index])) { throw "RELEASE_STUDIO_CATALOG_SOURCE_INELIGIBLE:${name}:$index" }
        }
    }
}

function Get-ValidatedStudioProducedEvidencePaths {
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$StudioPath,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256,
        [switch]$AllowPremanifestBootstrap
    )
    $properties = @($Report.PSObject.Properties.Name)
    if ($properties -notcontains "producer" -or $properties -notcontains "studioProduced" -or (Get-ReleaseProperty $Report "producer") -cne "scripts/run-studio-multiplayer.ps1" -or -not [bool](Get-ReleaseProperty $Report "studioProduced")) { throw "RELEASE_STUDIO_PROVENANCE_INVALID" }
    if ((Get-ReleaseProperty $Report "evidenceRole") -ceq "premanifest-bootstrap" -and -not $AllowPremanifestBootstrap) { throw "RELEASE_STUDIO_BOOTSTRAP_NOT_FINAL_CATALOG" }
    Assert-StudioCatalogEvidence -Report $Report -Commit $Commit -TreeSha $TreeSha -PlaceSha256 $PlaceSha256 -AllowPremanifestBootstrap:$AllowPremanifestBootstrap
    foreach ($witness in @(Get-ReleaseProperty $Report "runtimeWitnesses")) {
        $device = Get-ReleaseProperty $witness "deviceProfile"
        $network = Get-ReleaseProperty $witness "networkProfile"
        if ((Get-ReleaseProperty $device "source") -cne "StudioDeviceSimulatorService" -or -not [bool](Get-ReleaseProperty $device "readbackMatched")) { throw "RELEASE_STUDIO_DEVICE_PROFILE_NOT_OBSERVED" }
        if ((Get-ReleaseProperty $network "source") -cne "StudioNetworkSettings" -or -not [bool](Get-ReleaseProperty $network "readbackMatched")) { throw "RELEASE_STUDIO_NETWORK_PROFILE_NOT_OBSERVED" }
    }
    return @(Get-ReleaseStudioEvidencePaths -Report $Report -StudioPath $StudioPath -Root (Split-Path -Parent $StudioPath))
}

function Test-StudioCatalogRawResultEligibility {
    param([Parameter(Mandatory)][string]$Category, [Parameter(Mandatory)]$Result)
    $rules = [ordered]@{
        gadgets = @{ suites=@("gadget-transactions"); tests=@(); classes=@() }
        recipes = @{ suites=@("crafting"); tests=@(); classes=@() }
        abilities = @{ suites=@("ability_pipeline"); tests=@(); classes=@() }
        utilities = @{ suites=@("match"); tests=@("*utilities*"); classes=@() }
        combat_trade_rewind = @{ suites=@("combat"); tests=@("combat-trade-rewind-current-veto-and-ledger-expiry"); classes=@() }
        transition_atomic = @{ suites=@(); tests=@("*transition*"); classes=@() }
        ability_pipeline = @{ suites=@("ability_pipeline"); tests=@(); classes=@() }
        spawn_fallback = @{ suites=@("match"); tests=@("spawn_fallback"); classes=@() }
        score_ledger = @{ suites=@("match"); tests=@("score_ledger"); classes=@() }
        persistence = @{ suites=@("persistence"); tests=@(); classes=@() }
        receipts = @{ suites=@("receipts"); tests=@(); classes=@() }
        reconnect = @{ suites=@(); tests=@("*reconnect*"); classes=@() }
        "late-join" = @{ suites=@(); tests=@("*late-join*"); classes=@() }
        localization = @{ suites=@(); tests=@("*localization*"); classes=@() }
        accessibility = @{ suites=@(); tests=@("*accessibility*"); classes=@() }
        performance = @{ suites=@(); tests=@("*performance*"); classes=@() }
        "critical-injections" = @{ suites=@("adversarial"); tests=@(); classes=@("failure") }
    }
    if (-not $rules.Contains($Category)) { return $false }
    $rule = $rules[$Category]
    $suite = [string](Get-ReleaseProperty $Result "suite")
    $test = [string](Get-ReleaseProperty $Result "test")
    $class = [string](Get-ReleaseProperty $Result "class")
    $suiteMatch = $rule.suites.Count -eq 0 -or $suite -in $rule.suites
    $testMatch = $rule.tests.Count -eq 0
    foreach ($pattern in $rule.tests) { if ($test -like $pattern) { $testMatch = $true; break } }
    $classMatch = $rule.classes.Count -eq 0 -or $class -in $rule.classes
    return $suiteMatch -and $testMatch -and $classMatch
}

function Set-ReleaseReadOnly {
    param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
    if ($IsWindows) {
        Set-ReleaseWindowsReadOnlyAcl -Path $Path -Directory:$Directory
        return
    }
    $mode = if ($Directory) { "555" } else { "444" }
    & chmod $mode $Path
    if ($LASTEXITCODE -ne 0) { throw "RELEASE_CHMOD_FAILED:$Path" }
}

function Set-ReleaseWindowsReadOnlyAcl {
    param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
    if (-not $IsWindows) { throw "RELEASE_WINDOWS_IMMUTABILITY_UNSUPPORTED" }
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $grant = if ($Directory) { "*$($sid):(OI)(CI)(RX)" } else { "*$($sid):(R)" }
    if ($null -eq (Get-Command icacls.exe -ErrorAction SilentlyContinue)) { throw "RELEASE_WINDOWS_IMMUTABILITY_UNSUPPORTED" }
    & icacls.exe $Path /inheritance:r /grant:r $grant | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "RELEASE_WINDOWS_ACL_FREEZE_FAILED:$Path" }
}

function Get-ReleaseJson {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "RELEASE_JSON_MISSING:$Path" }
    try { return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -Depth 100 } catch { throw "RELEASE_JSON_INVALID:${Path}:$($_.Exception.Message)" }
}
