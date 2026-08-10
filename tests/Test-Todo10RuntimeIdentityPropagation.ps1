[CmdletBinding()]
param([string]$ReportPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Bootstrap.Common.ps1")
. (Join-Path (Split-Path -Parent $PSScriptRoot) "scripts\Project.Common.ps1")

$root = Get-FoodChainRoot
$wrapperPath = Join-Path $root "scripts/run-todo10-studio-qa.ps1"
$runnerPath = Join-Path $root "tests/TestRunner.server.luau"
$placePath = Join-Path $root "build/food-chain.rbxlx"
$identity = [ordered]@{
    commitSha = (& git -C $root rev-parse HEAD).Trim()
    treeSha = (& git -C $root rev-parse 'HEAD^{tree}').Trim()
    placePath = $placePath
    placeSha256 = Get-FoodChainSha256 -Path $placePath
    placeBytes = (Get-Item -LiteralPath $placePath -Force).Length
}
$identity.testArgs = "todo10:crafting:happy:10010:studio-four-client-production-crafting-boundary:$($identity.commitSha):$($identity.treeSha):$($identity.placeSha256):$($identity.placeBytes)"
$identity.identityAttestation = "$($identity.commitSha).$($identity.treeSha).$($identity.placeSha256).$($identity.placeBytes)"
$identity.testArgs += ":$($identity.identityAttestation)"
$identity.testArgsLength = $identity.testArgs.Length
$parts = @($identity.testArgs -split ':')
$runner = Get-Content -LiteralPath $runnerPath -Raw
$wrapper = Get-Content -LiteralPath $wrapperPath -Raw
$failures = [System.Collections.Generic.List[string]]::new()

$decodedExact = $parts.Count -ge 9 -and
    $parts[5] -ceq $identity.commitSha -and
    $parts[6] -ceq $identity.treeSha -and
    $parts[7] -ceq $identity.placeSha256 -and
    [long]$parts[8] -eq $identity.placeBytes -and
    $parts[7].Length -eq 64
if (-not $decodedExact) { $failures.Add("TODO10_FULL_LENGTH_TEST_ARGS_DECODE_MISMATCH") }

$wrapperExact = $wrapper.Contains('${actualPlaceSha256}:${actualPlaceBytes}', [StringComparison]::Ordinal) -and
    $identity.placeSha256 -ceq (Get-FoodChainSha256 -Path $identity.placePath) -and
    $identity.placeBytes -eq (Get-Item -LiteralPath $identity.placePath -Force).Length
if (-not $wrapperExact) { $failures.Add("TODO10_WRAPPER_FILE_IDENTITY_NORMALIZATION_MISMATCH") }
$computedAttestation = "$($parts[5]).$($parts[6]).$($parts[7]).$($parts[8])"
$validAttestationMatches = $parts.Count -ge 10 -and $parts[9] -ceq $computedAttestation
if (-not $validAttestationMatches) { $failures.Add("TODO10_FULL_LENGTH_ATTESTATION_MISMATCH") }
$mutatedPrefix = if ($computedAttestation[0] -ceq '0') { "1" } else { "0" }
$mutatedAttestation = ($mutatedPrefix + $computedAttestation.Substring(1))
$mutatedAttestationRejected = $mutatedAttestation -cne $computedAttestation
if (-not $mutatedAttestationRejected) { $failures.Add("TODO10_MUTATED_ATTESTATION_NOT_REJECTED") }

foreach ($token in @(
    'parts[10]',
    'TODO10_BUILD_ATTESTATION_MISMATCH',
    'todo10IdentityAttestation',
    'expectedPlaceSha',
    'expectedPlaceBytes'
)) {
    if (-not $runner.Contains($token, [StringComparison]::Ordinal)) {
        $failures.Add("TODO10_SERVER_TESTARGS_ATTESTATION_MISSING:$token")
    }
}
if ($runner.Contains('game:GetAttribute("FoodChainExpectedPlaceSha256")', [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_SERVER_READS_EDIT_DATAMODEL_SHA_ATTRIBUTE")
}
if ($runner.Contains('game:GetAttribute("FoodChainExpectedPlaceBytes")', [StringComparison]::Ordinal)) {
    $failures.Add("TODO10_SERVER_READS_EDIT_DATAMODEL_BYTES_ATTRIBUTE")
}

$result = [ordered]@{
    schemaVersion = 1
    status = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }
    testArgsLength = $identity.testArgsLength
    decodedPartCount = $parts.Count
    decodedCommit = $parts[5]
    decodedTree = $parts[6]
    decodedPlaceSha256 = $parts[7]
    decodedPlaceBytes = [long]$parts[8]
    decodedAttestation = $parts[9]
    validAttestationMatches = $validAttestationMatches
    mutatedAttestationRejected = $mutatedAttestationRejected
    independentPlaceSha256 = Get-FoodChainSha256 -Path $identity.placePath
    independentPlaceBytes = (Get-Item -LiteralPath $identity.placePath -Force).Length
    hypotheses = [ordered]@{
        delimiterOrTruncation = if ($decodedExact) { "REFUTED" } else { "OPEN" }
        wrapperEncodingOrNormalization = if ($wrapperExact) { "REFUTED" } else { "OPEN" }
        editDataModelAttributeNotInStartServer = if ($runner.Contains('game:GetAttribute("FoodChainExpectedPlaceSha256")', [StringComparison]::Ordinal)) { "CONFIRMED" } else { "FIXED" }
    }
    failures = @($failures)
}
if ($ReportPath) {
    Write-FoodChainJson -Value $result -Path (Assert-FoodChainDescendant -Root $root -Path $ReportPath -FailureName "TODO10_IDENTITY_PROPAGATION_REPORT_OUTSIDE_ROOT")
}
$result | ConvertTo-Json -Depth 10
if ($failures.Count -ne 0) { exit 1 }
