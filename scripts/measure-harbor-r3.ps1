[CmdletBinding(DefaultParameterSetName = 'Portable')]
param(
    [Parameter(ParameterSetName = 'Portable')]
    [string] $Executable = (Join-Path $PSScriptRoot 'HarborTrial.exe'),

    [Parameter(Mandatory, ParameterSetName = 'Source')]
    [string] $ProjectPath,

    [Parameter(ParameterSetName = 'Source')]
    [string] $Godot = $env:GODOT_BIN,

    [ValidateSet('Quick', 'Full')]
    [string] $Profile = 'Quick',

    [string] $OutputRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Start-Process accepts a single Windows command line. Keep every path argument whole.
function Start-HarborProcess {
    param([string[]] $Arguments, [int] $TimeoutSeconds)
    $commandLine = ($Arguments | ForEach-Object {
        if ($_.Contains('"') -or $_.EndsWith('\')) {
            throw "Unsupported command argument: $_"
        }
        '"' + $_ + '"'
    }) -join ' '
    $process = Start-Process -FilePath $runner -ArgumentList $commandLine -PassThru -WorkingDirectory $workingDirectory
    try {
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            Stop-Process -Id $process.Id -ErrorAction SilentlyContinue
            throw "Godot did not finish within $TimeoutSeconds seconds. See $runDirectory."
        }
        if ($process.ExitCode -ne 0) {
            throw "Godot exited with code $($process.ExitCode). See $runDirectory."
        }
    } finally {
        $process.Dispose()
    }
}

$sceneArgs = @()
if ($PSCmdlet.ParameterSetName -eq 'Source') {
    if (-not $Godot) { throw 'Set GODOT_BIN to the Godot 4.8 console executable.' }
    $project = (Resolve-Path -LiteralPath $ProjectPath).ProviderPath
    $runner = (Resolve-Path -LiteralPath $Godot).ProviderPath
    $workingDirectory = $project
    $sceneArgs = @('--path', $project, 'res://tests/vsl/harbor-illustration/prototype.tscn')
    if (-not $OutputRoot) { $OutputRoot = Join-Path $project 'build/harbor-r3-measurements' }
} else {
    $runner = (Resolve-Path -LiteralPath $Executable).ProviderPath
    $workingDirectory = Split-Path -Parent $runner
    if (-not (Test-Path -LiteralPath ([IO.Path]::ChangeExtension($runner, '.pck')) -PathType Leaf)) {
        throw 'Extract HarborTrial.exe and HarborTrial.pck into the same folder.'
    }
    if (-not $OutputRoot) { $OutputRoot = Join-Path $workingDirectory 'measurements' }
}
$stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fff')
$runDirectory = (New-Item -ItemType Directory -Path (Join-Path $OutputRoot $stamp)).FullName
Write-Host "Output: $runDirectory"

if ($PSCmdlet.ParameterSetName -eq 'Source') {
    $importLog = Join-Path $runDirectory 'import.log'
    Start-HarborProcess -Arguments @('--headless', '--path', $project, '--log-file', $importLog, '--import') -TimeoutSeconds 600
    if (Select-String -LiteralPath $importLog -Pattern '^(SCRIPT )?ERROR:' -Quiet) {
        throw "Godot import reported an error. See $importLog."
    }
}

$adapterInventory = @()
$inventoryStatus = 'unavailable'
$inventoryNote = $null
try {
    $adapterInventory = @(Get-CimInstance -ClassName Win32_VideoController |
        Select-Object -Property Name, DriverVersion, VideoProcessor)
    if ($adapterInventory.Count -gt 0) { $inventoryStatus = 'recorded' }
} catch {
    $inventoryNote = 'Windows adapter and driver inventory could not be queried.'
}
[ordered]@{
    recorded_utc = (Get-Date).ToUniversalTime().ToString('o')
    os_version = [Environment]::OSVersion.VersionString
    profile = $Profile
    adapter_inventory_status = $inventoryStatus
    adapter_inventory_note = $inventoryNote
    adapters = $adapterInventory
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $runDirectory 'system.json') -Encoding UTF8

$resolutions = @('1120x704')
if ($Profile -eq 'Full') { $resolutions = @('1120x704', '1920x1080', '1024x768') }
$results = @(
    foreach ($resolution in $resolutions) {
        foreach ($mode in @('direct', 'legacy')) {
            $name = "$resolution-$mode"
            $output = Join-Path $runDirectory $name
            $log = $output + '.log'
            $userArgs = @('--map-verify', "--map-output=$output")
            if ($mode -eq 'legacy') { $userArgs += '--map-legacy' }
            $runArgs = @('--resolution', $resolution, '--audio-driver', 'Dummy', '--log-file', $log) +
                $sceneArgs + @('--') + $userArgs
            Write-Host "Measuring $name"
            Start-HarborProcess -Arguments $runArgs -TimeoutSeconds 120
            $verified = Select-String -LiteralPath $log -Pattern '^MAP_VERIFY (\[.+\])$' | Select-Object -Last 1
            $result = Select-String -LiteralPath $log -Pattern '^MAP_RESULT (\{.+\})$' | Select-Object -Last 1
            if (-not $verified -or -not $result) { throw "Missing verification or measurement in $log." }
            $checks = @($verified.Matches[0].Groups[1].Value | ConvertFrom-Json)
            if ($checks.Count -eq 0 -or $checks -contains $false) { throw "Harbor verification failed. See $log." }
            $measurement = $result.Matches[0].Groups[1].Value | ConvertFrom-Json
            $actualSize = $measurement.capture -join 'x'
            if ($measurement.mode -ne $mode -or $actualSize -ne $resolution -or
                $measurement.frames -lt 1 -or $measurement.candidate.assets_registered -ne 101) {
                throw "Unexpected mode, capture size, frame count or texture count. See $log."
            }
            if (-not (Test-Path -LiteralPath ($output + '.frames.csv') -PathType Leaf)) {
                throw "Missing per-frame measurements. See $log."
            }
            $measurement
            Write-Host ('{0} FPS average, p95 {1} ms, {2}' -f $measurement.fps_mean,
                $measurement.frame_p95_ms, $measurement.video_adapter)
        }
    }
)
ConvertTo-Json -InputObject $results -Depth 12 | Set-Content -LiteralPath (Join-Path $runDirectory 'results.json') -Encoding UTF8
$results | Select-Object @{Name='resolution';Expression={$_.capture -join 'x'}}, mode, shot, frames, fps_mean, fps,
    frame_median_ms, frame_p95_ms, frame_p99_ms, process_median_ms, video_adapter, video_adapter_vendor,
    video_api_version, video_rendering_method, texture_monitor_bytes |
    Export-Csv -LiteralPath (Join-Path $runDirectory 'results.csv') -Encoding UTF8 -NoTypeInformation
Write-Host "Done: $(Join-Path $runDirectory 'results.csv')"
