param(
    [ValidateSet('Test', 'VslTest', 'Web', 'VslWeb')]
    [string]$Mode = 'Test'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { 'godot' }
$expectedVersion = '4.8.stable.official.6b1d9928d'
$version = & $godot --version
if ($LASTEXITCODE -ne 0 -or $version -ne $expectedVersion) {
    throw "Expected Godot $expectedVersion, found $version"
}

$build = Join-Path $root 'build'
New-Item -ItemType Directory -Force -Path $build | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $build '.gdignore') | Out-Null
if ($Mode -in 'Test', 'Web') {
    # Windows PowerShell treats redirected native stderr as an ErrorRecord.
    $ErrorActionPreference = 'Continue'
    $importOutput = & $godot --headless --path $root --import 2>&1
    $importExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $importLines = $importOutput | ForEach-Object { "$_" }
    $importLines | Tee-Object -FilePath (Join-Path $build 'import.log')
    if ($importExit -ne 0) { exit $importExit }
    if ($importLines -match '^(SCRIPT )?ERROR:') { exit 1 }
}

function Invoke-VslSuite {
    param([string]$Suite, [string]$Label, [string[]]$UserArgs = @(), [string]$ProjectPath = $vslProject)

    $profile = Join-Path $build ("vsl-test-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $profile | Out-Null
    $previousAppData = $env:APPDATA
    $previousDataHome = $env:XDG_DATA_HOME
    $previousProfile = $env:VSL_TEST_PROFILE
    $previousErrorPreference = $ErrorActionPreference
    try {
        $env:APPDATA = $profile
        $env:XDG_DATA_HOME = $profile
        $env:VSL_TEST_PROFILE = $profile
        $ErrorActionPreference = 'Continue'
        $output = & $godot --headless --path $ProjectPath --script "res://tests/vsl/$Suite.gd" -- @UserArgs 2>&1
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorPreference
        $env:APPDATA = $previousAppData
        $env:XDG_DATA_HOME = $previousDataHome
        $env:VSL_TEST_PROFILE = $previousProfile
    }
    $lines = $output | ForEach-Object { "$_" }
    $lines | Tee-Object -FilePath (Join-Path $build "tests-vsl-$Label.log")
    $errors = $lines -cmatch '^(SCRIPT )?ERROR:'
    if ($Suite -eq 'presentation/run') {
        $errors = $errors -cnotmatch "^ERROR: (res://build/vsl-presentation-corrupt-[0-9]+\.tres:[0-9]+ - Parse Error:|Failed loading resource: res://build/vsl-presentation-corrupt-[0-9]+\.tres\.$|Error loading resource: 'res://build/vsl-presentation-corrupt-[0-9]+\.tres'\.$)"
    }
    if ($Suite -eq 'contracts/boot') {
        $errors = $errors -cnotmatch '^ERROR: \[invalid_launch_options\] mode$'
    }
    $summary = if ($Suite -eq 'ui/common/run') {
        $lines -ccontains 'UI-IMP-01: 91 checks, 0 failures'
    } elseif ($Suite -eq 'ui/start_save/run') {
        $lines -cmatch '^UI-IMP-02: [1-9][0-9]* checks, 0 failures$'
    } elseif ($Suite -eq 'ui/exploration/run') {
        $lines -cmatch '^UI-IMP-03: [1-9][0-9]* checks, 0 failures$'
    } elseif ($Suite -eq 'ui/battle/run') {
        $lines -cmatch '^HORIZON BATTLE UI: [1-9][0-9]* passed, 0 failed, [1-9][0-9]* total$'
    } elseif ($Suite -eq 'astera/run') {
        $lines -cmatch '^ASTERA G1: [1-9][0-9]* passed, 0 failed$'
    } elseif ($Suite -eq 'astera/controls') {
        $lines -cmatch '^ASTERA CONTROLS: [1-9][0-9]* passed, 0 failed$'
    } else {
        $lines -cmatch '^(VSL .*: [1-9][0-9]* passed, 0 failed(, [0-9]+ total)?|PASS: native boot [a-z0-9-]+)$'
    }
    if ($code -ne 0 -or $errors -or -not $summary) {
        throw "VSL suite failed: $Label"
    }
}

if ($Mode -eq 'Test') {
    $suites = @(
        'tests/run.gd'
        'tests/battle/domain/run.gd'
        'tests/battle/ui/run.gd'
        'tests/lynx/domain/run.gd'
        'tests/battle/lynx_domain/run.gd'
        'tests/lynx/ui/run.gd'
        'tests/lynx/integration/run.gd'
        'tests/equipment/domain/run.gd'
        'tests/equipment/ui/run.gd'
        'tests/equipment/integration/run.gd'
        'tests/save/spike/run.gd'
        'tests/save/runtime/run.gd'
        'tests/story/run.gd'
        'tests/story/integration/run.gd'
        'tests/design/run.gd'
    )
    foreach ($suite in $suites) {
        $log = Join-Path $build (($suite -replace '/', '-') + '.log')
        $ErrorActionPreference = 'Continue'
        $testOutput = & $godot --headless --path $root --script "res://$suite" 2>&1
        $testExit = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        $testLines = $testOutput | ForEach-Object { "$_" }
        $testLines | Tee-Object -FilePath $log
        if ($testExit -ne 0) { exit $testExit }
        if ($testLines -match '^(SCRIPT )?ERROR:') { exit 1 }
    }
}

if ($Mode -in 'Test', 'VslTest') {
    $vslProject = Join-Path $build ("vsl-native-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $vslProject | Out-Null
    & $godot --headless --path $root --script res://tests/vsl/integration/stage_native.gd -- $vslProject
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $ErrorActionPreference = 'Continue'
    $fixtureImport = & $godot --headless --path $vslProject --import 2>&1
    $fixtureImportExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $fixtureImportLines = $fixtureImport | ForEach-Object { "$_" }
    $fixtureImportLines | Tee-Object -FilePath (Join-Path $build 'tests-vsl-import.log')
    if ($fixtureImportExit -ne 0) { exit $fixtureImportExit }
    if ($fixtureImportLines -match '^(SCRIPT )?ERROR:') { exit 1 }

    Invoke-VslSuite 'ui/common/run' 'ui-common'
    Invoke-VslSuite 'ui/exploration/run' 'ui-exploration'
    Invoke-VslSuite 'ui/dialogue/run' 'ui-dialogue'
    Invoke-VslSuite 'ui/battle/run' 'ui-battle'
    Invoke-VslSuite 'ui/start_save/run' 'ui-start-save'
    Invoke-VslSuite 'contracts/run' 'contracts'
    Invoke-VslSuite 'publisher/run' 'publisher'
    Invoke-VslSuite 'events/run' 'events'
    Invoke-VslSuite 'battle/run' 'battle'
    Invoke-VslSuite 'battle/runner_contract' 'battle-runner'
    Invoke-VslSuite 'presentation/run' 'presentation'
    # The existing save/run runner explicitly requires a Unix Godot data path.
    if ($env:OS -ne 'Windows_NT') { Invoke-VslSuite 'save/run' 'save' }
    foreach ($variant in 'base', 'random', 'defeat', 'fixed-defeat', 'reinforcement', 'input') {
        Invoke-VslSuite 'contracts/launch_integration' "launch-$variant" @("--variant=$variant")
    }
    Invoke-VslSuite 'contracts/boot' 'boot-vsl' @('--probe=vsl', '--mode=vsl')
    Invoke-VslSuite 'contracts/boot' 'boot-mixed' @('--probe=invalid', '--mode=vsl', '--prototype=006')
    Invoke-VslSuite 'contracts/boot' 'boot-duplicate' @('--probe=invalid', '--mode=vsl', '--mode=vsl')
    Invoke-VslSuite 'contracts/boot' 'boot-001-direct' @('--probe=001-direct')
    Invoke-VslSuite 'contracts/boot' 'boot-001' @('--probe=001', '--prototype=001')
    Invoke-VslSuite 'contracts/boot' 'boot-default' @('--probe=default')
    Invoke-VslSuite 'contracts/boot' 'boot-004' @('--probe=004', '--prototype=004')
    Invoke-VslSuite 'contracts/boot' 'boot-005' @('--probe=005', '--prototype=005', '--demo')
    Invoke-VslSuite 'contracts/boot' 'boot-006' @('--probe=006', '--prototype=006', '--exploration-art', '--battle-fx')
    Invoke-VslSuite 'integration/native_isolation' 'native-isolation'
    if ($Mode -eq 'Test' -and (Test-Path (Join-Path $root 'data/vsl/manifest.json'))) {
        $officialArgs = @('--g1')
        if ($env:VSL_TRIAL_EVIDENCE_DIR) {
            $officialArgs += "--trial-dir=$env:VSL_TRIAL_EVIDENCE_DIR"
        }
        Invoke-VslSuite 'astera/run' 'astera-g1' $officialArgs -ProjectPath $root
        Invoke-VslSuite 'astera/controls' 'astera-controls' @('--mode=vsl') -ProjectPath $root
    }
    exit 0
}
if ($Mode -eq 'VslWeb') {
    & $godot --headless --path $root --script res://tests/vsl/integration/build_web.gd
    exit $LASTEXITCODE
}

$web = Join-Path $build 'web'
New-Item -ItemType Directory -Force -Path $web | Out-Null
& $godot --headless --path $root --export-release Web (Join-Path $web 'index.html')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Copy-Item -LiteralPath (Join-Path $root 'assets/fonts/OFL-NotoSansJP.txt') -Destination $web
Copy-Item -LiteralPath (Join-Path $root 'assets/save/indexed_db.js') -Destination $web
Copy-Item -LiteralPath (Join-Path $root 'assets/save/indexed_db_vsl.js') -Destination $web
foreach ($artifact in 'index.html', 'index.js', 'index.pck', 'index.wasm', 'indexed_db.js', 'indexed_db_vsl.js') {
    if ((Get-Item -LiteralPath (Join-Path $web $artifact)).Length -eq 0) {
        throw "Web artifact is empty: $artifact"
    }
}
