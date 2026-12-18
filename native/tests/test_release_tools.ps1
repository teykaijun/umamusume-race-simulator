[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $projectRoot 'tools/build-common.ps1')
$fixture = Join-Path $projectRoot ('.tools/release-tests-' + [guid]::NewGuid().ToString('N'))
$checks = 0
function Expect-Failure([scriptblock]$Action, [string]$Message) {
    $failed = $false
    try { & $Action } catch { $failed = $true }
    if (!$failed) { throw $Message }
    $script:checks++
}
try {
    New-Item -ItemType Directory -Force -Path $fixture | Out-Null
    $log = Join-Path $fixture 'build.log'
    Set-Content -LiteralPath $log -Value 'Godot build completed.'
    Assert-GodotBuildLog $log
    $checks++
    Set-Content -LiteralPath $log -Value 'ERROR: Failed to read the root certificate store.'
    Assert-GodotBuildLog $log
    $checks++
    Set-Content -LiteralPath $log -Value 'SCRIPT ERROR: Parse Error: Identifier missing.'
    Expect-Failure { Assert-GodotBuildLog $log } 'Parse errors must fail even when Godot exits zero.'
    Set-Content -LiteralPath $log -Value 'ERROR: Could not load the native runtime.'
    Expect-Failure { Assert-GodotBuildLog $log } 'Native loading errors must fail.'
    Expect-Failure { Assert-GodotBuildLog (Join-Path $fixture 'missing.log') } 'Missing build log must fail.'
    foreach ($path in (Get-NativeSourceHashes $projectRoot).Keys) {
        $destination = Join-Path $fixture $path
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
        Copy-Item -LiteralPath (Join-Path $projectRoot $path) -Destination $destination
    }
    $name = 'fixture.dll'
    $binary = Join-Path $fixture "native/bin/$name"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $binary) | Out-Null
    Set-Content -LiteralPath $binary -Value 'fixture binary A'
    Expect-Failure { Assert-NativeBuildCurrent $fixture $name } 'A manifest must be required.'
    Write-NativeBuildManifest $fixture $name
    Assert-NativeBuildCurrent $fixture $name
    $checks++
    Add-Content -LiteralPath (Join-Path $fixture 'native/src/uma_js_runtime.c') -Value '// changed after build'
    Expect-Failure { Assert-NativeBuildCurrent $fixture $name } 'Changed native source must invalidate the binary.'
    Write-NativeBuildManifest $fixture $name
    Add-Content -LiteralPath $binary -Value 'modified after build'
    Expect-Failure { Assert-NativeBuildCurrent $fixture $name } 'Modified native binaries must fail hash validation.'
    foreach ($path in @((Get-SimulationInputFiles $projectRoot)) + @('simulation/build-manifest.json', 'simulation/umalator_global.js', 'simulation/umalator_jp.js')) {
        $destination = Join-Path $fixture $path
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
        Copy-Item -LiteralPath (Join-Path $projectRoot $path) -Destination $destination -Force
    }
    Assert-SimulationBuildCurrent $fixture
    $checks++
    $bridge = Join-Path $fixture 'simulation/bridge.ts'
    Add-Content -LiteralPath $bridge -Value '// changed after bundling'
    Expect-Failure { Assert-SimulationBuildCurrent $fixture } 'Changed simulator source must require a rebundle.'
    Copy-Item -LiteralPath (Join-Path $projectRoot 'simulation/bridge.ts') -Destination $bridge -Force
    $bundle = Join-Path $fixture 'simulation/umalator_global.js'
    Add-Content -LiteralPath $bundle -Value '// changed after bundling'
    Expect-Failure { Assert-SimulationBuildCurrent $fixture } 'Changed simulator output must fail integrity validation.'
    Copy-Item -LiteralPath (Join-Path $projectRoot 'simulation/umalator_global.js') -Destination $bundle -Force
    $extraSource = Join-Path $fixture 'simulation/new_runtime_module.ts'
    Set-Content -LiteralPath $extraSource -Value 'export const changed = true;'
    Expect-Failure { Assert-SimulationBuildCurrent $fixture } 'A new simulator source file must invalidate the manifest.'
    Remove-Item -LiteralPath $extraSource
    $bundleManifest = Join-Path $fixture 'simulation/build-manifest.json'
    Remove-Item -LiteralPath $bundleManifest
    Expect-Failure { Assert-SimulationBuildCurrent $fixture } 'Simulator exports must require their build manifest.'
    Copy-Item -LiteralPath (Join-Path $projectRoot 'simulation/build-manifest.json') -Destination $bundleManifest
    # Export receipts bind a package version to its actual runtime inputs and
    # generated binaries. Fixtures are local copies, never real release outputs.
    foreach ($path in (Get-ReleaseInputFiles $projectRoot 'windows')) {
        $destination = Join-Path $fixture $path
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
        Copy-Item -LiteralPath (Join-Path $projectRoot $path) -Destination $destination -Force
    }
    $releaseVersion = Get-ReleaseVersion $fixture
    $exportDir = Join-Path $fixture 'builds/windows'
    New-Item -ItemType Directory -Force -Path $exportDir | Out-Null
    Set-Content -LiteralPath (Join-Path $exportDir 'UmaRaceStudio.exe') -Value 'fixture executable'
    Copy-Item -LiteralPath (Join-Path $fixture 'native/bin/uma_js_runtime.windows.x86_64.dll') -Destination $exportDir
    Expect-Failure { Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion } 'Packaging must require a successful export receipt.'
    $fingerprint = Get-ReleaseInputFingerprint $fixture 'windows'
    Write-ReleaseBuildReceipt $fixture 'windows' $fingerprint
    Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion
    $checks++
    Expect-Failure { Assert-ReleaseBuildCurrent $fixture 'windows' '0.0.0' } 'Old exports must not be relabeled as another release.'
    $runtimeFile = Join-Path $fixture 'simulation/umalator_global.js'
    Add-Content -LiteralPath $runtimeFile -Value '// changed since export'
    Expect-Failure { Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion } 'Changed runtime source must invalidate an export.'
    Expect-Failure { Write-ReleaseBuildReceipt $fixture 'windows' $fingerprint } 'Runtime changes during export must reject the receipt.'
    $fingerprint = Get-ReleaseInputFingerprint $fixture 'windows'
    Write-ReleaseBuildReceipt $fixture 'windows' $fingerprint
    Add-Content -LiteralPath (Join-Path $exportDir 'UmaRaceStudio.exe') -Value 'modified after export'
    Expect-Failure { Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion } 'Modified output must invalidate its export receipt.'
    Write-ReleaseBuildReceipt $fixture 'windows' $fingerprint
    Set-Content -LiteralPath (Join-Path $fixture 'scripts/new_resource.gd') -Value 'extends RefCounted'
    Expect-Failure { Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion } 'New runtime files require an export.'
    $fingerprint = Get-ReleaseInputFingerprint $fixture 'windows'
    Write-ReleaseBuildReceipt $fixture 'windows' $fingerprint
    New-Item -ItemType Directory -Force -Path (Join-Path $fixture 'docs') | Out-Null
    Set-Content -LiteralPath (Join-Path $fixture 'docs/ACCURACY.md') -Value 'Documentation correction'
    Assert-ReleaseBuildCurrent $fixture 'windows' $releaseVersion
    $checks++
    Write-Output "PASS: $checks release-tool validation checks"
} finally {
    # Delete only this freshly generated fixture within the project-local tools folder.
    $resolvedFixture = [IO.Path]::GetFullPath($fixture)
    $toolsRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot '.tools')) + [IO.Path]::DirectorySeparatorChar
    if (!$resolvedFixture.StartsWith($toolsRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe test cleanup path.' }
    if (Test-Path -LiteralPath $resolvedFixture) { Remove-Item -LiteralPath $resolvedFixture -Recurse -Force }
}
