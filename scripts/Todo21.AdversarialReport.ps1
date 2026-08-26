Set-StrictMode -Version Latest

function Assert-Todo21StudioReport {
    param([Parameter(Mandatory)]$Report)

    if ($Report.schemaVersion -lt 3) { throw "ADVERSARIAL_REPORT_SCHEMA_STALE" }
    if ($Report.configuration.players -ne 12 -or $Report.configuration.warmupSeconds -ne 60 -or $Report.configuration.minutes -ne 30) {
        throw "ADVERSARIAL_STUDIO_CONFIGURATION_MISMATCH"
    }
    if ($Report.configuration.launchedClients -ne 1) { throw "ADVERSARIAL_UNSUPPORTED_CLIENT_COUNT:$($Report.configuration.launchedClients)" }
    if (@($Report.configuration.latencyMs) -join ',' -cne "50,150") { throw "ADVERSARIAL_STUDIO_LATENCY_MISMATCH" }
    foreach ($name in @("handlerCalls", "backendReads", "backendUpdates", "receiptCalls", "receiptGranted")) {
        if ([double]$Report.witnesses.$name -le 0) { throw "ADVERSARIAL_PRODUCTION_WITNESS_MISSING:$name" }
    }
    if ([int]$Report.productionCallbacks.callbackCount -ne 12 -or $Report.productionCallbacks.allCallbacksObserved -ne $true) {
        throw "ADVERSARIAL_PRODUCTION_CALLBACK_SET_INCOMPLETE"
    }
    $principalIds = @($Report.syntheticPrincipals.ids)
    if ($principalIds.Count -ne 12 -or @($principalIds | Sort-Object -Unique).Count -ne 12 -or $Report.syntheticPrincipals.distinctIds -ne 12) {
        throw "ADVERSARIAL_SYNTHETIC_PRINCIPALS_INVALID"
    }
    $transactionKeys = @($Report.syntheticPrincipals.transactionKeys)
    if ($transactionKeys.Count -ne 12 -or @($transactionKeys | Sort-Object -Unique).Count -ne 12) {
        throw "ADVERSARIAL_TRANSACTION_KEYS_INVALID"
    }
    foreach ($principalId in $principalIds) {
        $key = [string]$principalId
        $rateMap = $Report.syntheticPrincipals.rateKeys
        $sequenceMap = $Report.syntheticPrincipals.sequenceKeys
        $rate = if ($rateMap -is [Collections.IDictionary]) { $rateMap[$key] } else { $rateMap.PSObject.Properties[$key].Value }
        $sequence = if ($sequenceMap -is [Collections.IDictionary]) { $sequenceMap[$key] } else { $sequenceMap.PSObject.Properties[$key].Value }
        if ($null -eq $rate -or [double]$rate -le 0 -or $null -eq $sequence -or [double]$sequence -le 0) {
            throw "ADVERSARIAL_PRINCIPAL_STATE_MISSING:$key"
        }
    }
    foreach ($remoteName in @(
        "FoodChainInputIntent", "FoodChainRoundIntent", "FoodChainCompassRequest",
        "FoodChainTodo9InventoryIntent", "FoodChainCraftChoice", "FoodChainCraftRequest",
        "FoodChainCraftCancel", "FoodChainGadgetClientReady", "FoodChainGadgetRequest",
        "FoodChainCombatClientReady", "FoodChainCombatScenarioControl", "FoodChainCombatMetrics"
    )) {
        if ([double]$Report.productionCallbacks.remoteCalls.$remoteName -le 0) {
            throw "ADVERSARIAL_PRODUCTION_CALLBACK_MISSING:$remoteName"
        }
    }
    $metrics = @($Report.metrics)
    if ($metrics.Count -ne 12) { throw "ADVERSARIAL_METRIC_SET_INCOMPLETE:$($metrics.Count)" }
    $reportFailures = @($Report.failures | ForEach-Object { [string]$_ })
    $phaseDeadlock = $reportFailures -contains "phase_deadlock:PHASE_DEADLOCK"
    foreach ($metric in $metrics) {
        if (@($metric.raw).Count -ne 1800 -or [int]$metric.samples -ne 1800 -or [int]$metric.minimumSamples -lt 1000) {
            $diagnosticProperty = $metric.PSObject.Properties["diagnostic"]
            $metricDiagnostic = if ($metric -is [Collections.IDictionary]) {
                [string]$metric["diagnostic"]
            } elseif ($null -eq $diagnosticProperty) { "" } else { [string]$diagnosticProperty.Value }
            $namedZeroDenominator = @($metric.raw).Count -eq 0 -and $metricDiagnostic -ceq "$($metric.name):ZERO_DENOMINATOR"
            $namedMissingSample = $metricDiagnostic -like "$($metric.name):MISSING_SAMPLE expected=1800 actual=*"
            if ($phaseDeadlock -or $namedZeroDenominator -or $namedMissingSample) { continue }
            throw "ADVERSARIAL_SAMPLE_COUNT_INVALID:$($metric.name)"
        }
    }
}
