Set-StrictMode -Version Latest

function Convert-Todo21JsonDocument {
    param([Parameter(Mandatory)]$Value)
    if ($Value -isnot [string]) { return $Value }
    try {
        $parsed = $Value.Trim() | ConvertFrom-Json -Depth 100
    } catch {
        throw "ADVERSARIAL_REPORT_JSON_INVALID"
    }
    if ($null -eq $parsed -or $parsed -is [string] -or $parsed -is [ValueType] -or $parsed -is [System.Collections.IList]) {
        throw "ADVERSARIAL_REPORT_JSON_OBJECT_REQUIRED"
    }
    return $parsed
}

function Get-Todo21TextDigest {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    [int64]$digest = 5381
    foreach ($byte in [Text.Encoding]::UTF8.GetBytes($Text)) {
        $digest = (($digest * 33) + $byte) % 2147483647
    }
    return "djb2-{0:x8}" -f $digest
}

function Assert-Todo21ReportManifest {
    param([Parameter(Mandatory)]$Manifest)
    try {
        $valid =
            [int]$Manifest.schemaVersion -eq 1 -and
            [string]$Manifest.transport -ceq "todo21.chunked-json" -and
            -not [string]::IsNullOrWhiteSpace([string]$Manifest.reportId) -and
            [int]$Manifest.totalChunks -ge 1 -and
            [int]$Manifest.totalChunks -le 4096 -and
            [int64]$Manifest.totalBytes -ge 2 -and
            [string]$Manifest.digest -cmatch '^djb2-[0-9a-f]{8}$'
    } catch {
        throw "ADVERSARIAL_REPORT_MANIFEST_INVALID"
    }
    if (-not $valid) { throw "ADVERSARIAL_REPORT_MANIFEST_INVALID" }
}

function Join-Todo21ChunkedReport {
    param(
        [Parameter(Mandatory)]$Manifest,
        [Parameter(Mandatory)][object[]]$Chunks
    )
    Assert-Todo21ReportManifest -Manifest $Manifest
    $seen = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($chunk in $Chunks) {
        try { $index = [int]$chunk.index } catch { throw "ADVERSARIAL_REPORT_CHUNK_INVALID" }
        if (-not $seen.Add($index)) { throw "ADVERSARIAL_REPORT_CHUNK_DUPLICATE:$index" }
    }
    if ($Chunks.Count -ne [int]$Manifest.totalChunks) {
        throw "ADVERSARIAL_REPORT_CHUNK_COUNT_MISMATCH:expected=$($Manifest.totalChunks):actual=$($Chunks.Count)"
    }
    $builder = [Text.StringBuilder]::new([int]$Manifest.totalBytes)
    for ($expected = 0; $expected -lt $Chunks.Count; $expected++) {
        $chunk = $Chunks[$expected]
        try {
            $validEnvelope =
                [int]$chunk.schemaVersion -eq 1 -and
                [string]$chunk.transport -ceq "todo21.chunk" -and
                [string]$chunk.reportId -ceq [string]$Manifest.reportId -and
                [int]$chunk.totalChunks -eq [int]$Manifest.totalChunks -and
                [int64]$chunk.totalBytes -eq [int64]$Manifest.totalBytes
        } catch {
            throw "ADVERSARIAL_REPORT_CHUNK_INVALID:$expected"
        }
        if (-not $validEnvelope) { throw "ADVERSARIAL_REPORT_CHUNK_INVALID:$expected" }
        if ([int]$chunk.index -ne $expected) {
            throw "ADVERSARIAL_REPORT_CHUNK_INDEX_MISMATCH:expected=${expected}:actual=$($chunk.index)"
        }
        $payload = [string]$chunk.payload
        $actualBytes = [Text.Encoding]::UTF8.GetByteCount($payload)
        if ($actualBytes -ne [int]$chunk.chunkBytes) {
            throw "ADVERSARIAL_REPORT_CHUNK_LENGTH_MISMATCH:$expected"
        }
        $actualDigest = Get-Todo21TextDigest -Text $payload
        if ($actualDigest -cne [string]$chunk.chunkDigest) {
            throw "ADVERSARIAL_REPORT_CHUNK_DIGEST_MISMATCH:$expected"
        }
        [void]$builder.Append($payload)
    }
    $json = $builder.ToString()
    $totalBytes = [Text.Encoding]::UTF8.GetByteCount($json)
    if ($totalBytes -ne [int64]$Manifest.totalBytes) {
        throw "ADVERSARIAL_REPORT_LENGTH_MISMATCH:expected=$($Manifest.totalBytes):actual=$totalBytes"
    }
    $digest = Get-Todo21TextDigest -Text $json
    if ($digest -cne [string]$Manifest.digest) {
        throw "ADVERSARIAL_REPORT_DIGEST_MISMATCH:expected=$($Manifest.digest):actual=$digest"
    }
    return Convert-Todo21JsonDocument -Value $json
}
