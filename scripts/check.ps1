param(
    [ValidateSet('Test', 'Web')]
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
# Windows PowerShell treats redirected native stderr as an ErrorRecord.
$ErrorActionPreference = 'Continue'
$importOutput = & $godot --headless --path $root --import 2>&1
$importExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$importLines = $importOutput | ForEach-Object { "$_" }
$importLines | Tee-Object -FilePath (Join-Path $build 'import.log')
if ($importExit -ne 0) { exit $importExit }
if ($importLines -match '^(SCRIPT )?ERROR:') { exit 1 }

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
    exit 0
}

$web = Join-Path $build 'web'
New-Item -ItemType Directory -Force -Path $web | Out-Null
& $godot --headless --path $root --export-release Web (Join-Path $web 'index.html')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Copy-Item -LiteralPath (Join-Path $root 'assets/fonts/OFL-NotoSansJP.txt') -Destination $web
Copy-Item -LiteralPath (Join-Path $root 'assets/save/indexed_db.js') -Destination $web
foreach ($artifact in 'index.html', 'index.js', 'index.pck', 'index.wasm', 'indexed_db.js') {
    if ((Get-Item -LiteralPath (Join-Path $web $artifact)).Length -eq 0) {
        throw "Web artifact is empty: $artifact"
    }
}
