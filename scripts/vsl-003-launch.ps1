param(
    [ValidateSet('Import', 'Play', 'PrepareDebug')]
    [string]$Mode = 'Play'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

function Get-GodotExecutable {
    param([string]$VariableName)

    $path = [Environment]::GetEnvironmentVariable($VariableName)
    if ([string]::IsNullOrWhiteSpace($path)) {
        throw "$VariableName is not set. Set it to the full path of the existing Godot executable."
    }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "$VariableName points to a missing Godot executable: $path"
    }
    return (Get-Item -LiteralPath $path).FullName
}

function Invoke-GodotWithLog {
    param(
        [string]$Stage,
        [string[]]$Arguments,
        [string]$LogPath
    )

    Write-Host "Godot ${Stage}. Log: $LogPath"
    Set-Content -LiteralPath $LogPath -Value ''
    $foundError = $false
    $global:LASTEXITCODE = $null
    try {
        # Windows PowerShell represents redirected native stderr as error records.
        $ErrorActionPreference = 'Continue'
        & $godot @Arguments 2>&1 | ForEach-Object { "$_" } |
            Tee-Object -FilePath $LogPath -ErrorAction Stop | ForEach-Object {
                if ($_ -match '^(SCRIPT )?ERROR:') {
                    $foundError = $true
                }
                Write-Host $_
            }
    } catch {
        Add-Content -LiteralPath $LogPath -Value $_.Exception.Message -ErrorAction Stop
        throw "Godot $Stage failed to run: $($_.Exception.Message) See $LogPath."
    } finally {
        $ErrorActionPreference = 'Stop'
    }

    $exitCode = $global:LASTEXITCODE
    if ($null -eq $exitCode) {
        throw "Godot $Stage failed to start: $godot. See $LogPath."
    }
    if ($exitCode -ne 0 -or $foundError) {
        throw "Godot $Stage failed (exit code $exitCode). See $LogPath."
    }
}

try {
    if ($Mode -eq 'PrepareDebug') {
        $null = Get-GodotExecutable 'GODOT_EDITOR'
    }
    $godot = Get-GodotExecutable 'GODOT_BIN'
    $buildDir = Join-Path $projectRoot 'build'
    $logDir = Join-Path $buildDir 'vsl-003'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    New-Item -ItemType File -Force -Path (Join-Path $buildDir '.gdignore') | Out-Null

    if ($Mode -eq 'Play') {
        Invoke-GodotWithLog -Stage 'launch' -LogPath (Join-Path $logDir 'launch.log') -Arguments @(
            '--path', $projectRoot, '--', '--prototype=006', '--exploration-art', '--battle-fx'
        )
    } else {
        Invoke-GodotWithLog -Stage 'import' -LogPath (Join-Path $logDir 'import.log') -Arguments @(
            '--headless', '--path', $projectRoot, '--import'
        )
        if ($Mode -eq 'PrepareDebug') {
            # A fresh file distinguishes this attempt from an earlier debug run.
            $debugLog = Join-Path $logDir 'debug.log'
            Set-Content -LiteralPath $debugLog -Value 'Waiting for Godot Tools to launch the game.'
            Write-Host "Godot debug log: $debugLog"
        }
    }
} catch {
    [Console]::Error.WriteLine("VSL-003: $($_.Exception.Message)")
    exit 1
}
