[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$TargetRoot,
    [switch]$RecoverStale,
    [string]$AttemptDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$workspaceRoot = [IO.Path]::GetFullPath("D:\develop\game\roblox").TrimEnd("\")

function Test-PathWithin {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Container
    )
    $fullPath = [IO.Path]::GetFullPath($Path).TrimEnd("\")
    $fullContainer = [IO.Path]::GetFullPath($Container).TrimEnd("\")
    return $fullPath -ieq $fullContainer -or
        $fullPath.StartsWith("$fullContainer\", [StringComparison]::OrdinalIgnoreCase)
}

function Assert-PathWithin {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Container,
        [Parameter(Mandatory)][string]$FailureName
    )
    $fullPath = [IO.Path]::GetFullPath($Path).TrimEnd("\")
    if (-not (Test-PathWithin -Path $fullPath -Container $Container)) {
        throw "${FailureName}: $fullPath"
    }
    return $fullPath
}

function Assert-NoReparseAncestors {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Container,
        [Parameter(Mandatory)][string]$FailureName
    )
    $cursor = [IO.Path]::GetFullPath($Path).TrimEnd("\")
    while (Test-PathWithin -Path $cursor -Container $Container) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "${FailureName}: $cursor"
            }
        }
        if ($cursor -ieq $Container) { break }
        $parent = [IO.Path]::GetDirectoryName($cursor)
        if ([string]::IsNullOrWhiteSpace($parent) -or $parent -ieq $cursor) { break }
        $cursor = $parent.TrimEnd("\")
    }
}

function Get-Sha256 {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-JsonUtf8 {
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$Path
    )
    $json = $Value | ConvertTo-Json -Depth 12
    [IO.File]::WriteAllText($Path, $json, [Text.UTF8Encoding]::new($false))
}

$target = Assert-PathWithin -Path $TargetRoot -Container $workspaceRoot -FailureName "HANDOFF_TARGET_OUTSIDE_D"
if (-not (Test-Path -LiteralPath $target -PathType Container)) {
    throw "HANDOFF_TARGET_MISSING: $target"
}
Assert-NoReparseAncestors -Path $target -Container $workspaceRoot -FailureName "HANDOFF_REPARSE_POINT"
if (Test-Path -LiteralPath (Join-Path $target ".git") -PathType Container) {
    throw "HANDOFF_ALREADY_INITIALIZED: $target"
}

$mapping = @(
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md"; target = "PLAN_KO.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\plans\roblox-food-chain.md"; target = ".omo\plans\roblox-food-chain.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain.md"; target = ".omo\drafts\roblox-food-chain.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-planning-brief.md"; target = ".omo\drafts\roblox-food-chain-planning-brief.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-gameplay-scenarios.md"; target = ".omo\drafts\roblox-food-chain-gameplay-scenarios.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md"; target = ".omo\drafts\roblox-food-chain-player-economy-contract.ko.md" },
    @{ source = "C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-project-status.md"; target = "PROJECT_STATUS.md" }
)

$attempt = $null
if ($RecoverStale) {
    if ([string]::IsNullOrWhiteSpace($AttemptDirectory)) {
        throw "HANDOFF_ATTEMPT_DIRECTORY_REQUIRED"
    }
    $attempt = Assert-PathWithin -Path $AttemptDirectory -Container $workspaceRoot -FailureName "HANDOFF_ATTEMPT_OUTSIDE_D"
    if ($attempt -ieq $target) {
        throw "HANDOFF_ATTEMPT_OVERLAPS_TARGET: $attempt"
    }
    if ([IO.Path]::GetPathRoot($attempt) -ine [IO.Path]::GetPathRoot($target)) {
        throw "HANDOFF_ATTEMPT_VOLUME_MISMATCH: target=$target attempt=$attempt"
    }
    foreach ($item in $mapping) {
        $mappedTarget = [IO.Path]::GetFullPath((Join-Path $target $item.target))
        if (Test-PathWithin -Path $mappedTarget -Container $attempt) {
            throw "HANDOFF_ATTEMPT_OVERLAPS_MAPPING: attempt=$attempt target=$($item.target)"
        }
    }
    Assert-NoReparseAncestors -Path $attempt -Container $workspaceRoot -FailureName "HANDOFF_REPARSE_POINT"
} elseif (-not [string]::IsNullOrWhiteSpace($AttemptDirectory)) {
    throw "HANDOFF_RECOVERY_MODE_REQUIRED"
}

$allowedFiles = @($mapping | ForEach-Object { $_.target.Replace("/", "\") })
$allowedDirectories = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($relativePath in $allowedFiles) {
    $parent = [IO.Path]::GetDirectoryName($relativePath)
    while (-not [string]::IsNullOrWhiteSpace($parent)) {
        $allowedDirectories.Add($parent) | Out-Null
        $parent = [IO.Path]::GetDirectoryName($parent)
    }
}

$allEntries = @(Get-ChildItem -LiteralPath $target -Recurse -Force)
$reparseEntries = @(
    $allEntries | Where-Object {
        ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
    }
)
if ($reparseEntries.Count -ne 0) {
    throw "HANDOFF_REPARSE_POINT: $($reparseEntries[0].FullName)"
}

$actualFiles = @(
    $allEntries |
        Where-Object { -not $_.PSIsContainer } |
        ForEach-Object { $_.FullName.Substring($target.Length + 1) }
)
$unexpectedFiles = @(
    $actualFiles | Where-Object {
        if ($attempt -and (Test-PathWithin -Path (Join-Path $target $_) -Container $attempt)) {
            return $false
        }
        return $_ -notin $allowedFiles
    }
)
if ($unexpectedFiles.Count -ne 0) {
    throw "HANDOFF_TARGET_DIRTY: unexpected=$($unexpectedFiles -join ',')"
}

$actualDirectories = @(
    $allEntries |
        Where-Object { $_.PSIsContainer } |
        ForEach-Object { $_.FullName.Substring($target.Length + 1) }
)
$unexpectedDirectories = @(
    $actualDirectories | Where-Object {
        $fullDirectory = Join-Path $target $_
        if ($attempt -and (
            (Test-PathWithin -Path $fullDirectory -Container $attempt) -or
            (Test-PathWithin -Path $attempt -Container $fullDirectory)
        )) {
            return $false
        }
        return -not $allowedDirectories.Contains($_)
    }
)
if ($unexpectedDirectories.Count -ne 0) {
    throw "HANDOFF_TARGET_DIRTY: unexpected=$($unexpectedDirectories -join ',')"
}

$results = [System.Collections.Generic.List[object]]::new()
foreach ($item in $mapping) {
    $targetPath = [IO.Path]::GetFullPath((Join-Path $target $item.target))
    if (-not (Test-PathWithin -Path $targetPath -Container $target)) {
        throw "HANDOFF_MAPPING_OUTSIDE_TARGET: $($item.target)"
    }
    if (-not (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
        throw "HANDOFF_TARGET_MISSING: $($item.target)"
    }

    $sourceHash = Get-Sha256 -Path $item.source
    $oldTargetHash = Get-Sha256 -Path $targetPath
    if ($sourceHash -ceq $oldTargetHash) {
        $results.Add([ordered]@{
            target = $item.target
            action = "verified"
            oldTargetSha256 = $oldTargetHash
            sourceSha256 = $sourceHash
            newTargetSha256 = $oldTargetHash
            targetSha256 = $oldTargetHash
            backupPath = $null
            backupSha256 = $null
            sameVolumeTemp = $null
            replacementMethod = $null
        })
        continue
    }

    if (-not $RecoverStale) {
        throw "HANDOFF_HASH_MISMATCH: target=$($item.target) source=$sourceHash targetHash=$oldTargetHash"
    }

    New-Item -ItemType Directory -Path $attempt -Force | Out-Null
    Assert-NoReparseAncestors -Path $attempt -Container $workspaceRoot -FailureName "HANDOFF_REPARSE_POINT"

    $backupPath = [IO.Path]::GetFullPath(
        (Join-Path $attempt (Join-Path "planning-backups\$oldTargetHash" $item.target))
    )
    if (-not (Test-PathWithin -Path $backupPath -Container $attempt)) {
        throw "HANDOFF_BACKUP_OUTSIDE_ATTEMPT: $backupPath"
    }
    $backupParent = [IO.Path]::GetDirectoryName($backupPath)
    New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
    Assert-NoReparseAncestors -Path $backupParent -Container $workspaceRoot -FailureName "HANDOFF_REPARSE_POINT"

    if (Test-Path -LiteralPath $backupPath) {
        $backupItem = Get-Item -LiteralPath $backupPath -Force
        if ($backupItem.PSIsContainer -or
            ($backupItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "HANDOFF_BACKUP_PATH_INVALID: $backupPath"
        }
        $existingBackupHash = Get-Sha256 -Path $backupPath
        if ($existingBackupHash -cne $oldTargetHash) {
            throw "HANDOFF_BACKUP_HASH_MISMATCH: path=$backupPath expected=$oldTargetHash actual=$existingBackupHash"
        }
    } else {
        Copy-Item -LiteralPath $targetPath -Destination $backupPath
    }
    $backupHash = Get-Sha256 -Path $backupPath
    if ($backupHash -cne $oldTargetHash) {
        throw "HANDOFF_BACKUP_VERIFY_FAILED: path=$backupPath expected=$oldTargetHash actual=$backupHash"
    }

    $targetParent = [IO.Path]::GetDirectoryName($targetPath)
    $temporaryPath = Join-Path $targetParent (
        ".$([IO.Path]::GetFileName($targetPath)).food-chain-handoff.$([Guid]::NewGuid().ToString('N')).tmp"
    )
    $atomicBackupPath = "$temporaryPath.replaced"
    $sameVolume = [IO.Path]::GetPathRoot($temporaryPath) -ieq [IO.Path]::GetPathRoot($targetPath)
    if (-not $sameVolume) {
        throw "HANDOFF_TEMP_VOLUME_MISMATCH: target=$targetPath temporary=$temporaryPath"
    }

    $atomicBackupHash = $null
    try {
        Copy-Item -LiteralPath $item.source -Destination $temporaryPath
        $temporaryHash = Get-Sha256 -Path $temporaryPath
        if ($temporaryHash -cne $sourceHash) {
            throw "HANDOFF_TEMP_HASH_MISMATCH: target=$($item.target) expected=$sourceHash actual=$temporaryHash"
        }
        [IO.File]::Replace($temporaryPath, $targetPath, $atomicBackupPath, $true)
        $atomicBackupHash = Get-Sha256 -Path $atomicBackupPath
        if ($atomicBackupHash -cne $oldTargetHash) {
            throw "HANDOFF_ATOMIC_BACKUP_HASH_MISMATCH: expected=$oldTargetHash actual=$atomicBackupHash"
        }
    } finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
        if (Test-Path -LiteralPath $atomicBackupPath -PathType Leaf) {
            Remove-Item -LiteralPath $atomicBackupPath -Force
        }
    }

    $finalTargetHash = Get-Sha256 -Path $targetPath
    if ($finalTargetHash -cne $sourceHash) {
        throw "HANDOFF_REPLACEMENT_VERIFY_FAILED: target=$($item.target) source=$sourceHash targetHash=$finalTargetHash"
    }
    $verifiedBackupHash = Get-Sha256 -Path $backupPath
    if ($verifiedBackupHash -cne $oldTargetHash) {
        throw "HANDOFF_BACKUP_POST_REPLACE_VERIFY_FAILED: path=$backupPath expected=$oldTargetHash actual=$verifiedBackupHash"
    }

    $results.Add([ordered]@{
        target = $item.target
        action = "recovered"
        oldTargetSha256 = $oldTargetHash
        sourceSha256 = $sourceHash
        newTargetSha256 = $finalTargetHash
        targetSha256 = $finalTargetHash
        backupPath = $backupPath
        backupSha256 = $verifiedBackupHash
        sameVolumeTemp = $sameVolume
        replacementMethod = "System.IO.File.Replace"
        atomicReplacementBackupSha256 = $atomicBackupHash
    })
}

$evidencePath = if ($RecoverStale) {
    New-Item -ItemType Directory -Path $attempt -Force | Out-Null
    Join-Path $attempt "planning-handoff.json"
} else {
    $null
}
$report = [ordered]@{
    schemaVersion = 1
    status = "PASS"
    target = $target
    recoveryMode = [bool]$RecoverStale
    attemptDirectory = $attempt
    evidencePath = $evidencePath
    planningFileCount = $results.Count
    recoveredCount = @($results | Where-Object { $_.action -ceq "recovered" }).Count
    mappings = @($results)
}
if ($evidencePath) {
    if (Test-Path -LiteralPath $evidencePath) {
        $evidenceItem = Get-Item -LiteralPath $evidencePath -Force
        if ($evidenceItem.PSIsContainer -or
            ($evidenceItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "HANDOFF_EVIDENCE_PATH_INVALID: $evidencePath"
        }
    }
    Write-JsonUtf8 -Value $report -Path $evidencePath
}
$report | ConvertTo-Json -Depth 12
