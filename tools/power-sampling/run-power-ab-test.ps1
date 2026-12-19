param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'results')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $Utf8NoBom
[Console]::OutputEncoding = $Utf8NoBom
$OutputEncoding = $Utf8NoBom

$processorSubgroup = '54533251-82be-4824-96c1-47b60b740d00'
$minimumProcessorState = '893dee8e-2bef-41e0-89c6-b55d0929964c'
$minimumUnparkedCores = '0cc5b647-c1df-4637-891a-dec35c318583'
$boostMode = 'be337238-0d82-4146-a960-4f3749d470c7'
$energyPreference = '36687f9e-e3a5-4dbf-b1dc-15eb381c6863'
$sevenZip = '.\7zip\7-Zip\7z.exe'

$statusPath = Join-Path $PSScriptRoot 'status.json'
$statePath = Join-Path $PSScriptRoot 'state.json'
$resultsPath = Join-Path $PSScriptRoot 'results-latest.json'
$progressPath = Join-Path $PSScriptRoot 'progress.log'
$originalScheme = $null
$testScheme = $null

function Write-Status {
    param(
        [string]$Phase,
        [string]$Message,
        [int]$Percent,
        [string]$State = 'running'
    )

    $payload = [ordered]@{
        state = $State
        phase = $Phase
        message = $Message
        percent = $Percent
        updated = (Get-Date).ToString('o')
        originalScheme = $originalScheme
        testScheme = $testScheme
    }
    $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statusPath -Encoding UTF8
    ('{0:o} [{1}] {2}' -f (Get-Date), $Phase, $Message) | Add-Content -LiteralPath $progressPath -Encoding UTF8
}

function Invoke-PowerCfg {
    param([string[]]$Arguments)

    $output = & powercfg @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "powercfg $($Arguments -join ' ') failed: $($output -join ' ')"
    }
    return ($output -join [Environment]::NewLine)
}

function Get-ActiveSchemeGuid {
    $text = Invoke-PowerCfg -Arguments @('/getactivescheme')
    $match = [regex]::Match($text, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if (-not $match.Success) { throw 'Could not parse the active power scheme GUID.' }
    return $match.Value.ToLowerInvariant()
}

function Get-AcValue {
    param([string]$Scheme, [string]$Setting)

    $text = Invoke-PowerCfg -Arguments @('/qh', $Scheme, $processorSubgroup, $Setting)
    $match = [regex]::Match($text, '(?im)(?:Current AC Power Setting Index|\u5f53\u524d\u4ea4\u6d41\u7535\u6e90\u8bbe\u7f6e\u7d22\u5f15)\s*:\s*0x([0-9a-f]+)')
    if (-not $match.Success) { throw "Could not read AC value for $Setting." }
    return [Convert]::ToInt32($match.Groups[1].Value, 16)
}

function Set-TestValues {
    param(
        [int]$MinimumState,
        [int]$UnparkedCores,
        [int]$Boost,
        [int]$Epp
    )

    Invoke-PowerCfg -Arguments @('/setacvalueindex', $testScheme, $processorSubgroup, $minimumProcessorState, "$MinimumState") | Out-Null
    Invoke-PowerCfg -Arguments @('/setacvalueindex', $testScheme, $processorSubgroup, $minimumUnparkedCores, "$UnparkedCores") | Out-Null
    Invoke-PowerCfg -Arguments @('/setacvalueindex', $testScheme, $processorSubgroup, $boostMode, "$Boost") | Out-Null
    Invoke-PowerCfg -Arguments @('/setacvalueindex', $testScheme, $processorSubgroup, $energyPreference, "$Epp") | Out-Null
    Invoke-PowerCfg -Arguments @('/setactive', $testScheme) | Out-Null
}

function Get-ControlCenterTelemetry {
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes -ErrorAction SilentlyContinue
        $process = Get-Process CCUWinUI -ErrorAction Stop | Select-Object -First 1
        if ($process.MainWindowHandle -eq 0) { return $null }
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
        $elements = $root.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition
        )

        $temperatures = @()
        $fans = @()
        for ($index = 0; $index -lt $elements.Count; $index++) {
            $element = $elements.Item($index)
            $name = $element.Current.Name
            if (-not $name) { continue }
            $bounds = $element.Current.BoundingRectangle
            if ($name -match '^\s*(\d+)\s*[\u00ba\u00b0]\s*C\s*$') {
                $temperatures += [pscustomobject]@{ Value = [double]$matches[1]; X = $bounds.X; Y = $bounds.Y }
            }
            elseif ($name -match '^\s*(\d+)\s*RPM\s*$') {
                $fans += [pscustomobject]@{ Value = [double]$matches[1]; X = $bounds.X; Y = $bounds.Y }
            }
        }

        $temperatures = @($temperatures | Sort-Object X, Y)
        $fans = @($fans | Sort-Object Y, X)
        return [pscustomobject]@{
            CpuTemperatureC = if ($temperatures.Count -ge 1) { $temperatures[0].Value } else { $null }
            GpuTemperatureC = if ($temperatures.Count -ge 2) { $temperatures[1].Value } else { $null }
            CpuFanRpm = if ($fans.Count -ge 1) { $fans[0].Value } else { $null }
            GpuFanRpm = if ($fans.Count -ge 2) { $fans[1].Value } else { $null }
        }
    }
    catch {
        return $null
    }
}

function Get-OneSample {
    $paths = @(
        '\Energy Meter(RAPL_Package0_PKG)\Power',
        '\Thermal Zone Information(*)\High Precision Temperature',
        '\Processor Information(_Total)\Actual Frequency',
        '\Processor Information(_Total)\% Processor Utility'
    )
    $counter = Get-Counter -Counter $paths -SampleInterval 1 -MaxSamples 1
    $packagePower = $null
    $frequency = $null
    $utility = $null
    $temperatures = @()
    foreach ($sample in $counter.CounterSamples) {
        $path = $sample.Path.ToLowerInvariant()
        if ($path -like '*energy meter*\power') {
            $packagePower = [double]$sample.CookedValue / 1000.0
        }
        elseif ($path -like '*thermal zone information*high precision temperature') {
            $temperature = ([double]$sample.CookedValue / 10.0) - 273.15
            if ($temperature -ge 10 -and $temperature -le 120) { $temperatures += $temperature }
        }
        elseif ($path -like '*processor information*actual frequency') {
            $frequency = [double]$sample.CookedValue
        }
        elseif ($path -like '*processor information*processor utility') {
            $utility = [double]$sample.CookedValue
        }
    }

    $ui = Get-ControlCenterTelemetry
    return [pscustomobject]@{
        Timestamp = (Get-Date).ToString('o')
        PackagePowerW = $packagePower
        AcpiTemperatureC = if ($temperatures.Count) { ($temperatures | Measure-Object -Maximum).Maximum } else { $null }
        FrequencyMhz = $frequency
        CpuUtilityPercent = $utility
        CpuTemperatureC = if ($ui) { $ui.CpuTemperatureC } else { $null }
        GpuTemperatureC = if ($ui) { $ui.GpuTemperatureC } else { $null }
        CpuFanRpm = if ($ui) { $ui.CpuFanRpm } else { $null }
        GpuFanRpm = if ($ui) { $ui.GpuFanRpm } else { $null }
    }
}

function Measure-Samples {
    param([int]$Count)
    $samples = @()
    for ($index = 0; $index -lt $Count; $index++) {
        $samples += Get-OneSample
    }
    return $samples
}

function Get-Average {
    param([object[]]$Samples, [string]$Property)
    $values = @($Samples | ForEach-Object { $_.$Property } | Where-Object { $null -ne $_ })
    if (-not $values.Count) { return $null }
    return [math]::Round([double](($values | Measure-Object -Average).Average), 2)
}

function Get-Maximum {
    param([object[]]$Samples, [string]$Property)
    $values = @($Samples | ForEach-Object { $_.$Property } | Where-Object { $null -ne $_ })
    if (-not $values.Count) { return $null }
    return [math]::Round([double](($values | Measure-Object -Maximum).Maximum), 2)
}

function Summarize-Samples {
    param([object[]]$Samples)
    return [ordered]@{
        sampleCount = $Samples.Count
        packagePowerWAvg = Get-Average $Samples 'PackagePowerW'
        packagePowerWMax = Get-Maximum $Samples 'PackagePowerW'
        acpiTemperatureCAvg = Get-Average $Samples 'AcpiTemperatureC'
        acpiTemperatureCMax = Get-Maximum $Samples 'AcpiTemperatureC'
        cpuTemperatureCAvg = Get-Average $Samples 'CpuTemperatureC'
        cpuTemperatureCMax = Get-Maximum $Samples 'CpuTemperatureC'
        gpuTemperatureCAvg = Get-Average $Samples 'GpuTemperatureC'
        cpuFanRpmAvg = Get-Average $Samples 'CpuFanRpm'
        cpuFanRpmMax = Get-Maximum $Samples 'CpuFanRpm'
        gpuFanRpmAvg = Get-Average $Samples 'GpuFanRpm'
        frequencyMhzAvg = Get-Average $Samples 'FrequencyMhz'
        cpuUtilityPercentAvg = Get-Average $Samples 'CpuUtilityPercent'
    }
}

function Invoke-SevenZipBenchmark {
    param([string]$StageName)

    $safeName = $StageName -replace '[^a-zA-Z0-9_-]', '_'
    $stdoutPath = Join-Path $OutputDirectory "$safeName-7z.txt"
    $stderrPath = Join-Path $OutputDirectory "$safeName-7z.err.txt"
    $process = Start-Process -FilePath $sevenZip -ArgumentList @('b', '1', '-mmt=32', '-md=16m') -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    $samples = @()
    $deadline = (Get-Date).AddSeconds(90)
    while (-not $process.HasExited) {
        if ((Get-Date) -gt $deadline) {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
            throw "7-Zip benchmark timed out in stage $StageName."
        }
        $samples += Get-OneSample
        $process.Refresh()
    }
    $process.WaitForExit()
    $process.Refresh()
    if ($null -ne $process.ExitCode -and $process.ExitCode -ne 0) {
        throw "7-Zip benchmark failed in stage $StageName with exit code $($process.ExitCode)."
    }

    $text = Get-Content -LiteralPath $stdoutPath -Raw -Encoding UTF8
    $match = [regex]::Match($text, '(?m)^Tot:\s+\d+\s+\d+\s+(\d+)\s*$')
    if (-not $match.Success) { throw "Could not parse 7-Zip total score in stage $StageName." }
    return [pscustomobject]@{
        score = [int]$match.Groups[1].Value
        samples = $samples
        outputPath = $stdoutPath
    }
}

function Measure-Stage {
    param(
        [hashtable]$Stage,
        [int]$Index,
        [int]$Total
    )

    $percent = 10 + [int](($Index / [double]$Total) * 75)
    Write-Status -Phase $Stage.name -Message "Applying and cooling for stage $($Stage.name)." -Percent $percent
    Set-TestValues -MinimumState $Stage.minimumState -UnparkedCores $Stage.unparkedCores -Boost $Stage.boostMode -Epp $Stage.epp
    Start-Sleep -Seconds 20

    Write-Status -Phase $Stage.name -Message "Measuring idle telemetry for stage $($Stage.name)." -Percent ($percent + 3)
    $idleSamples = Measure-Samples -Count 12
    Write-Status -Phase $Stage.name -Message "Running 7-Zip load for stage $($Stage.name)." -Percent ($percent + 7)
    $benchmark = Invoke-SevenZipBenchmark -StageName $Stage.name

    return [ordered]@{
        name = $Stage.name
        label = $Stage.label
        settings = [ordered]@{
            minimumProcessorState = $Stage.minimumState
            minimumUnparkedCores = $Stage.unparkedCores
            boostMode = $Stage.boostMode
            epp = $Stage.epp
        }
        idle = Summarize-Samples $idleSamples
        load = Summarize-Samples $benchmark.samples
        sevenZipScore = $benchmark.score
        sevenZipOutput = $benchmark.outputPath
    }
}

function Select-BestStage {
    param([object[]]$Results)

    $baseline = $Results[0]
    $baselineScore = [double]$baseline.sevenZipScore
    $baselineIdlePower = [double]$baseline.idle.packagePowerWAvg
    $baselineFan = [double]$baseline.idle.cpuFanRpmAvg
    $eligible = @($Results | Where-Object { ([double]$_.sevenZipScore / $baselineScore) -ge 0.97 })
    $best = $baseline
    $bestIndex = 0

    for ($index = 1; $index -lt $eligible.Count; $index++) {
        $candidate = $eligible[$index]
        $powerImprovement = 0.0
        $fanImprovement = 0.0
        if ($baselineIdlePower -gt 0 -and $null -ne $candidate.idle.packagePowerWAvg) {
            $powerImprovement = ($baselineIdlePower - [double]$candidate.idle.packagePowerWAvg) / $baselineIdlePower
        }
        if ($baselineFan -gt 0 -and $null -ne $candidate.idle.cpuFanRpmAvg) {
            $fanImprovement = ($baselineFan - [double]$candidate.idle.cpuFanRpmAvg) / $baselineFan
        }
        if ($powerImprovement -ge 0.03 -or $fanImprovement -ge 0.03) {
            $best = $candidate
            $bestIndex = [array]::IndexOf($Results, $candidate)
        }
    }

    return [ordered]@{
        name = $best.name
        index = $bestIndex
        scoreRatio = [math]::Round(([double]$best.sevenZipScore / $baselineScore), 4)
        reason = if ($bestIndex -eq 0) { 'No tested stage met both the >=97% performance threshold and a >=3% idle power/fan improvement.' } else { 'Most conservative tested stage that retained >=97% performance and improved idle package power or CPU fan by >=3%.' }
    }
}

try {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
    if (-not $isAdmin) { throw 'This script must run as administrator.' }
    if (-not (Test-Path -LiteralPath $sevenZip)) { throw "7-Zip not found at $sevenZip." }
    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
    }

    Set-Content -LiteralPath $progressPath -Value '' -Encoding UTF8
    Write-Status -Phase 'prepare' -Message 'Reading and backing up the active power scheme.' -Percent 2
    $originalScheme = Get-ActiveSchemeGuid
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupPath = Join-Path $OutputDirectory "power-scheme-$originalScheme-$timestamp.pow"
    Invoke-PowerCfg -Arguments @('/export', $backupPath, $originalScheme) | Out-Null

    $originalValues = [ordered]@{
        minimumProcessorState = Get-AcValue $originalScheme $minimumProcessorState
        minimumUnparkedCores = Get-AcValue $originalScheme $minimumUnparkedCores
        boostMode = Get-AcValue $originalScheme $boostMode
        epp = Get-AcValue $originalScheme $energyPreference
    }

    Write-Status -Phase 'prepare' -Message 'Duplicating the active scheme into an isolated test scheme.' -Percent 5
    $duplicateText = Invoke-PowerCfg -Arguments @('/duplicatescheme', $originalScheme)
    $guidMatch = [regex]::Match($duplicateText, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if (-not $guidMatch.Success) { throw 'Could not parse duplicated power scheme GUID.' }
    $testScheme = $guidMatch.Value.ToLowerInvariant()
    Invoke-PowerCfg -Arguments @('/changename', $testScheme, 'Codex Quiet Balanced (Tested)', 'Measured low-noise plan. The original Balanced plan is unchanged.') | Out-Null

    [ordered]@{
        created = (Get-Date).ToString('o')
        originalScheme = $originalScheme
        testScheme = $testScheme
        backupPath = $backupPath
        originalValues = $originalValues
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statePath -Encoding UTF8

    $stages = @(
        @{ name = 'baseline'; label = 'Original Balanced copy'; minimumState = $originalValues.minimumProcessorState; unparkedCores = $originalValues.minimumUnparkedCores; boostMode = $originalValues.boostMode; epp = $originalValues.epp },
        @{ name = 'min5'; label = 'Minimum processor state 5 percent'; minimumState = 5; unparkedCores = $originalValues.minimumUnparkedCores; boostMode = $originalValues.boostMode; epp = $originalValues.epp },
        @{ name = 'park25'; label = 'Minimum state 5 percent and 25 percent minimum unparked cores'; minimumState = 5; unparkedCores = 25; boostMode = $originalValues.boostMode; epp = $originalValues.epp },
        @{ name = 'boost4'; label = 'Add efficient aggressive boost'; minimumState = 5; unparkedCores = 25; boostMode = 4; epp = $originalValues.epp },
        @{ name = 'epp60'; label = 'Add EPP 60'; minimumState = 5; unparkedCores = 25; boostMode = 4; epp = 60 }
    )

    Write-Status -Phase 'cooldown' -Message 'Initial cooldown before the baseline measurement.' -Percent 7
    Start-Sleep -Seconds 25
    $results = @()
    for ($index = 0; $index -lt $stages.Count; $index++) {
        $results += Measure-Stage -Stage $stages[$index] -Index $index -Total $stages.Count
        [ordered]@{ originalScheme = $originalScheme; testScheme = $testScheme; results = $results } |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $resultsPath -Encoding UTF8
    }

    Write-Status -Phase 'select' -Message 'Selecting the quietest eligible stage and applying it.' -Percent 90
    $selection = Select-BestStage -Results $results
    $selectedStage = $stages[$selection.index]
    Set-TestValues -MinimumState $selectedStage.minimumState -UnparkedCores $selectedStage.unparkedCores -Boost $selectedStage.boostMode -Epp $selectedStage.epp
    Start-Sleep -Seconds 5

    $verifiedValues = [ordered]@{
        activeScheme = Get-ActiveSchemeGuid
        minimumProcessorState = Get-AcValue $testScheme $minimumProcessorState
        minimumUnparkedCores = Get-AcValue $testScheme $minimumUnparkedCores
        boostMode = Get-AcValue $testScheme $boostMode
        epp = Get-AcValue $testScheme $energyPreference
    }
    $final = [ordered]@{
        completed = (Get-Date).ToString('o')
        originalScheme = $originalScheme
        testScheme = $testScheme
        backupPath = $backupPath
        originalValues = $originalValues
        results = $results
        selection = $selection
        verifiedValues = $verifiedValues
    }
    $final | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $resultsPath -Encoding UTF8
    Write-Status -Phase 'complete' -Message "Completed. Selected stage: $($selection.name)." -Percent 100 -State 'complete'
}
catch {
    $errorMessage = $_.Exception.Message
    if ($originalScheme) {
        try { Invoke-PowerCfg -Arguments @('/setactive', $originalScheme) | Out-Null } catch { }
    }
    Write-Status -Phase 'failed' -Message $errorMessage -Percent 100 -State 'failed'
    exit 1
}
