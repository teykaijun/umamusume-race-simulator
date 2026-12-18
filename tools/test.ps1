<# Runs simulation, setup persistence, and application integration tests. #>
[CmdletBinding()]
param(
    [ValidatePattern('^[0-9]+x[0-9]+$')][string]$TestSize = '',
    [ValidateSet('all', 'native', 'simulation', 'field', 'store', 'app', 'visual', 'updates')][string]$Suite = 'all',
    [switch]$TouchUI,
    [switch]$SkipImport
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$godot = Join-Path $projectRoot '.tools/godot/Godot_v4.5.2-stable_win64_console.exe'
if (!(Test-Path -LiteralPath $godot)) { throw 'Run tools/setup.ps1 before testing.' }
$logDir = Join-Path $projectRoot 'builds/test-reports'
$testUserData = Join-Path $projectRoot '.tools/test-user-data'
New-Item -ItemType Directory -Force -Path $logDir, $testUserData | Out-Null
$previousAppData = $env:APPDATA
try {
    $env:APPDATA = $testUserData
    if (!$SkipImport) {
        & $godot --headless --path $projectRoot --editor --import --log-file (Join-Path $logDir 'import.log')
        if ($LASTEXITCODE -ne 0) { throw 'Resource import failed before testing.' }
    }
    $suiteNames = @{ native = 'test_runtime'; simulation = 'test_reference'; store = 'test_setup_store'; app = 'test_reference_app' }
    $tests = if ($Suite -eq 'all') {
        @('test_runtime', 'test_reference', 'test_field_reference', 'test_setup_store', 'test_setup_autosave', 'test_scenarios', 'test_uma_builds', 'test_build_rating', 'test_reference_app', 'test_field_app', 'test_skill_review', 'test_runner_visual', 'test_vrm_runner', 'test_race_world', 'test_course_geometry', 'test_skill_update_service', 'test_skill_data_store')
    } elseif ($Suite -eq 'field') {
        @('test_field_reference', 'test_field_app')
    } elseif ($Suite -eq 'store') {
        @('test_setup_store', 'test_setup_autosave', 'test_scenarios', 'test_uma_builds', 'test_build_rating')
    } elseif ($Suite -eq 'app') {
        @('test_reference_app', 'test_field_app', 'test_skill_review')
    } elseif ($Suite -eq 'updates') {
        @('test_skill_update_service', 'test_skill_data_store')
    } elseif ($Suite -eq 'visual') {
        @('test_runner_visual', 'test_vrm_runner', 'test_race_world', 'test_course_geometry')
    } else { @($suiteNames[$Suite]) }
    foreach ($test in $tests) {
        $logFile = Join-Path $logDir "$test.log"
        $scriptPath = if ($test -eq 'test_runtime') { 'res://native/tests/test_runtime.gd' } else { "res://tests/$test.gd" }
        $arguments = @('--headless', '--path', $projectRoot, '--script', $scriptPath, '--log-file', $logFile)
        if ($test -in @('test_reference_app', 'test_field_app', 'test_scenarios', 'test_uma_builds', 'test_build_rating') -and ($TestSize -or $TouchUI)) {
            $arguments += '--'
            if ($TestSize) { $arguments += "--test-size=$TestSize" }
            if ($TouchUI) { $arguments += '--touch-ui' }
        }
        & $godot @arguments
        if ($LASTEXITCODE -ne 0) { throw "$test failed. See $logFile" }
        $log = Get-Content -LiteralPath $logFile -Raw
        if ($log -notmatch '(?m)^PASS:' -or $log -match '(?m)^(SCRIPT ERROR:|FAIL:)') {
            throw "$test did not pass cleanly. See $logFile"
        }
    }
} finally { $env:APPDATA = $previousAppData }
Write-Host "Requested test suites passed. Logs: $logDir"
