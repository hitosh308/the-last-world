param(
    [Parameter(Mandatory = $true)][string]$Pack,
    [Parameter(Mandatory = $true)][string]$EvidenceDir
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$packPath = (Resolve-Path -LiteralPath $Pack).Path
$evidencePath = (Resolve-Path -LiteralPath $EvidenceDir).Path
$probe = Join-Path $root 'tests/vsl/astera/portable_trial.gd'
$godot = (Resolve-Path -LiteralPath $env:GODOT_BIN).Path
$stage = Join-Path ([IO.Path]::GetTempPath()) ("tlw-portable-" + [Guid]::NewGuid())
$emptyProject = Join-Path $stage 'empty'
$previousAppData = $env:APPDATA
$previousDataHome = $env:XDG_DATA_HOME
$previousProfile = $env:VSL_TEST_PROFILE
$previousRoute = $env:VSL_TRIAL_ROUTE
$previousSeed = $env:VSL_TRIAL_SEED
try {
    New-Item -ItemType Directory -Path $emptyProject -Force | Out-Null
    foreach ($route in @('dawn', 'm01', 'b01', 'ending')) {
        $profile = Join-Path $stage $route
        New-Item -ItemType Directory -Path $profile | Out-Null
        $env:APPDATA = $profile
        $env:XDG_DATA_HOME = $profile
        $env:VSL_TEST_PROFILE = $profile
        $env:VSL_TRIAL_ROUTE = $route
        $env:VSL_TRIAL_SEED = (Resolve-Path -LiteralPath (Join-Path $evidencePath "$route.json")).Path
        $ErrorActionPreference = 'Continue'
        $output = & $godot --headless --path $emptyProject --main-pack $packPath --script $probe -- --mode=vsl 2>&1
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        $lines = $output | ForEach-Object { "$_" }
        $lines | Tee-Object -FilePath (Join-Path $root "build/tests-vsl-portable-$route.log")
        if ($code -ne 0 -or $lines -cmatch '^(SCRIPT )?ERROR:' -or
            $lines -cnotcontains "PASS portable trial: $route") {
            throw "Windows portable trial failed: $route"
        }
    }
}
finally {
    $env:APPDATA = $previousAppData
    $env:XDG_DATA_HOME = $previousDataHome
    $env:VSL_TEST_PROFILE = $previousProfile
    $env:VSL_TRIAL_ROUTE = $previousRoute
    $env:VSL_TRIAL_SEED = $previousSeed
    if (Test-Path -LiteralPath $stage) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
