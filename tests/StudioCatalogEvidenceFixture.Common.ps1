Set-StrictMode -Version Latest

function Add-StudioCatalogTargetedFixture {
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)]$Children,
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$TreeSha,
        [Parameter(Mandatory)][string]$PlaceSha256
    )
    $witnesses = [System.Collections.Generic.List[object]]::new()
    foreach ($route in @(Get-StudioCatalogRouteDefinitions)) {
        $profiles = @($route.profiles)
        if ($profiles.Count -eq 0) { $profiles = @([string]::Empty) }
        foreach ($profileValue in $profiles) {
            $profile = [string]$profileValue
            $profileSuffix = if ($profile.Length -gt 0) { ":$profile" } else { "" }
            $argument = "$($route.prefix):$($route.suite):$($route.mode):7302026:$($route.test):$Commit`:$TreeSha`:$PlaceSha256`:123:$Commit.$TreeSha.$PlaceSha256.123$profileSuffix"
            $result = [ordered]@{
                status = "FOOD_CHAIN_TESTS_OK"; failed = 0; passed = 1; testCount = 1
                runtimeWitnessed = $true; device = if ($profile.Length -gt 0) { $profile } else { $null }
                results = @([ordered]@{test=$route.test;suite=$route.suite;class=$route.mode;status="PASS"})
            }
            $capture = [ordered]@{
                testArgument = $argument; launchedPlayers = $route.players; processSeconds = 1; cleanupSeconds = 1
                editModeActive = $true; childProcessCount = 0; terminalStatus = "FOOD_CHAIN_TESTS_OK"
                terminalResultCount = 1; result = $result
            }
            $networkProfile = if ($profile.Length -gt 0) { [ordered]@{readbackMatched=$true} } else { $null }
            $profileLabel = if ($profile.Length -gt 0) { $profile } else { "default" }
            $safeTestName = [regex]::Replace([string]$route.test, '[^a-zA-Z0-9_-]', '-')
            $path = Join-Path $Directory "studio-catalog-targeted-$safeTestName-$profileLabel.json"
            $child = [ordered]@{
                schemaVersion=1;status="PASS";kind="targeted-catalog";rcSha=$Commit;treeSha=$TreeSha;placeSha256=$PlaceSha256
                test=$route.test;suite=$route.suite;mode=$route.mode;expectedPlayers=$route.players
                profile=if($profile.Length -gt 0){$profile}else{$null};networkProfile=$networkProfile;runtimeWitnessed=$true
                rawCatalog=$result;capture=$capture
            }
            Write-FoodChainJson $child $path 100
            $witnesses.Add([ordered]@{
                test=$route.test;suite=$route.suite;mode=$route.mode;expectedPlayers=$route.players
                profile=if($profile.Length -gt 0){$profile}else{$null};status="PASS";runtimeWitnessed=$true
                networkProfile=$networkProfile;artifact=$path;capture=$capture;result=$result
            })
            $Children.Add([ordered]@{kind="targeted-catalog";test=$route.test;expectedPlayers=$route.players;profile=if($profile.Length -gt 0){$profile}else{$null};path=$path})
        }
    }
    $Report["catalogRoutingSchema"] = 1
    $Report["targetedRuntimeWitnesses"] = @($witnesses)
}
