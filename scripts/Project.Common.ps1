Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Bootstrap.Common.ps1")

function Get-FoodChainToolPath {
    param(
        [Parameter(Mandatory)][ValidateSet("rokit", "rojo", "stylua", "selene")][string]$Name
    )

    $root = Get-FoodChainRoot
    $relativePath = if ($IsWindows) {
        switch ($Name) {
            "rokit" { ".tools\rokit\rokit.exe" }
            "rojo" { ".tools\bin\rojo.exe" }
            "stylua" { ".tools\bin\stylua.exe" }
            "selene" { ".tools\bin\selene.exe" }
        }
    } else {
        switch ($Name) {
            "rokit" { ".tools/rokit/rokit" }
            "rojo" { ".tools/bin/rojo" }
            "stylua" { ".tools/bin/stylua" }
            "selene" { ".tools/bin/selene" }
        }
    }
    $path = Assert-FoodChainDescendant -Root $root -Path (Join-Path $root $relativePath) -FailureName "FOOD_CHAIN_TOOL_OUTSIDE_ROOT"
    if (-not $IsWindows -and $Name -ne "rokit" -and -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $rokitPath = Join-Path ([Environment]::GetFolderPath("UserProfile")) ".rokit/bin/$Name"
        if (Test-Path -LiteralPath $rokitPath -PathType Leaf) { return [IO.Path]::GetFullPath($rokitPath) }
    }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "FOOD_CHAIN_TOOL_MISSING: $Name expected at $path; run scripts/bootstrap.ps1 first"
    }
    return $path
}

function Get-FoodChainPowerShellPath {
    $local = Join-Path (Get-FoodChainRoot) $(if ($IsWindows) { ".tools/pwsh/pwsh.exe" } else { ".tools/pwsh/pwsh" })
    if (Test-Path -LiteralPath $local -PathType Leaf) { return [IO.Path]::GetFullPath($local) }
    $path = Join-Path $PSHOME $(if ($IsWindows) { "pwsh.exe" } else { "pwsh" })
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "FOOD_CHAIN_POWERSHELL_MISSING: $path"
    }
    return [IO.Path]::GetFullPath($path)
}

function Invoke-FoodChainProcess {
    param(
        [Parameter(Mandatory)][string]$FileName,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Arguments,
        [string]$WorkingDirectory = (Get-FoodChainRoot),
        [ValidateRange(1, 900)][int]$TimeoutSeconds = 60
    )

    $workingPath = [IO.Path]::GetFullPath($WorkingDirectory)
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $FileName
    foreach ($argument in $Arguments) { $psi.ArgumentList.Add($argument) }
    $psi.WorkingDirectory = $workingPath
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $process = [Diagnostics.Process]::Start($psi)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $completed = $process.WaitForExit($TimeoutSeconds * 1000)
    if (-not $completed) {
        try { $process.Kill($true) } catch { }
        $process.WaitForExit(3000) | Out-Null
    }

    [ordered]@{
        command = $FileName
        arguments = @($Arguments)
        exitCode = if ($completed) { $process.ExitCode } else { 124 }
        timedOut = -not $completed
        stdout = $stdoutTask.Result
        stderr = $stderrTask.Result
    }
}

function Get-FoodChainLuauFiles {
    $root = Get-FoodChainRoot
    $files = [System.Collections.Generic.List[string]]::new()
    foreach ($relativeDirectory in @("src", "tests")) {
        $directory = Join-Path $root $relativeDirectory
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $directory -Recurse -File -Filter "*.luau" | Sort-Object FullName)) {
            $files.Add($file.FullName)
        }
    }
    return @($files)
}

function Get-FoodChainSourcemapInspection {
    param([Parameter(Mandatory)][string]$Path)

    $root = Get-FoodChainRoot
    $mapPath = Assert-FoodChainDescendant -Root $root -Path $Path -FailureName "FOOD_CHAIN_SOURCEMAP_OUTSIDE_ROOT"
    if (-not (Test-Path -LiteralPath $mapPath -PathType Leaf)) {
        throw "FOOD_CHAIN_SOURCEMAP_MISSING: $mapPath"
    }

    $map = Get-Content -LiteralPath $mapPath -Raw | ConvertFrom-Json
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $duplicates = [System.Collections.Generic.List[string]]::new()
    $nodes = [System.Collections.Generic.List[object]]::new()

    function Visit-SourcemapNode {
        param($Node, [string]$ParentPath)

        $nameProperty = $Node.PSObject.Properties | Where-Object { $_.Name -ceq "name" }
        if (-not $nameProperty) { throw "FOOD_CHAIN_SOURCEMAP_NODE_NAME_MISSING" }
        $instancePath = if ($ParentPath) { "$ParentPath/$($nameProperty.Value)" } else { [string]$nameProperty.Value }
        if (-not $seen.Add($instancePath)) { $duplicates.Add($instancePath) }

        $filePaths = @()
        $filePathsProperty = $Node.PSObject.Properties | Where-Object { $_.Name -ceq "filePaths" }
        if ($filePathsProperty) { $filePaths = @($filePathsProperty.Value | ForEach-Object { [string]$_ }) }
        $nodes.Add([ordered]@{ instancePath = $instancePath; filePaths = $filePaths })

        $childrenProperty = $Node.PSObject.Properties | Where-Object { $_.Name -ceq "children" }
        if ($childrenProperty) {
            foreach ($child in @($childrenProperty.Value)) { Visit-SourcemapNode -Node $child -ParentPath $instancePath }
        }
    }

    Visit-SourcemapNode -Node $map -ParentPath ""
    $serverMain = @($nodes | Where-Object {
        $_.instancePath.EndsWith("/ServerScriptService/ServerMain", [StringComparison]::Ordinal) -and
        @($_.filePaths | Where-Object { $_.EndsWith("ServerMain.server.luau", [StringComparison]::Ordinal) }).Count -eq 1
    })
    $clientMain = @($nodes | Where-Object {
        $_.instancePath.EndsWith("/StarterPlayer/StarterPlayerScripts/ClientMain", [StringComparison]::Ordinal) -and
        @($_.filePaths | Where-Object { $_.EndsWith("ClientMain.client.luau", [StringComparison]::Ordinal) }).Count -eq 1
    })

    [ordered]@{
        schemaVersion = 1
        path = $mapPath
        rootName = [string]$map.name
        nodeCount = $nodes.Count
        instancePaths = @($nodes | ForEach-Object { $_.instancePath })
        duplicateInstancePaths = @($duplicates | Sort-Object -Unique)
        serverMainPaths = @($serverMain | ForEach-Object { $_.instancePath })
        clientMainPaths = @($clientMain | ForEach-Object { $_.instancePath })
        status = if ($duplicates.Count -eq 0 -and $serverMain.Count -eq 1 -and $clientMain.Count -eq 1) { "PASS" } else { "FAIL" }
    }
}
