<# Assemble versioned Windows/source ZIPs, notices, quick start and SHA-256 hashes. #>
[CmdletBinding()]
param([ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version = '0.8.4')
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'build-common.ps1')
$buildRoot = Join-Path $projectRoot 'builds'
$windowsDir = Join-Path $buildRoot 'windows'
$androidDir = Join-Path $buildRoot 'android'
$exe = Join-Path $windowsDir 'UmaRaceStudio.exe'
$dll = Join-Path $windowsDir 'uma_js_runtime.windows.x86_64.dll'
$apk = Join-Path $androidDir 'UmaRaceStudio.apk'
Assert-SimulationBuildCurrent $projectRoot
foreach ($name in @('uma_js_runtime.windows.x86_64.dll', 'libuma_js_runtime.android.arm64.so', 'libuma_js_runtime.android.arm32.so')) {
    Assert-NativeBuildCurrent $projectRoot $name
}
Assert-ReleaseBuildCurrent $projectRoot 'windows' $Version
Assert-ReleaseBuildCurrent $projectRoot 'android' $Version
foreach ($required in @($exe, $dll, $apk, (Join-Path $projectRoot 'LICENSE'))) {
    if (!(Test-Path -LiteralPath $required)) { throw "Required package file is missing: $required" }
}
foreach ($destination in @($windowsDir, $androidDir)) {
    Copy-Item -LiteralPath (Join-Path $projectRoot 'README.md'), (Join-Path $projectRoot 'LICENSE') -Destination $destination -Force
    if (Test-Path -LiteralPath (Join-Path $projectRoot 'CHANGELOG.md')) {
        Copy-Item -LiteralPath (Join-Path $projectRoot 'CHANGELOG.md') -Destination $destination -Force
    }
    Get-ChildItem -LiteralPath (Join-Path $projectRoot 'third_party') -Filter '*.txt' -File | Copy-Item -Destination $destination -Force
    $noticeDir = Join-Path $destination 'third_party'
    $guideDir = Join-Path $destination 'docs'
    New-Item -ItemType Directory -Force -Path $noticeDir, $guideDir | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $projectRoot 'third_party') -File | Copy-Item -Destination $noticeDir -Force
    Get-ChildItem -LiteralPath (Join-Path $projectRoot 'docs') -File | Copy-Item -Destination $guideDir -Force
    Copy-Item -LiteralPath (Join-Path $projectRoot 'third_party/umalator/LICENSE') -Destination (Join-Path $noticeDir 'UMALATOR-LICENSE.txt') -Force
}
$startHere = @"
UMA RACE STUDIO / v$Version

1. Extract every file in the Windows ZIP to a folder on your computer.
2. Keep UmaRaceStudio.exe and uma_js_runtime.windows.x86_64.dll together.
3. Open UmaRaceStudio.exe. No installation, account or connection is needed.
4. Choose a course and server, edit runner stats/skills, then Start race.
5. Edits save automatically. Check the Saved indicator before closing.
6. Open Scenarios, name the setup and Save copy to keep it as a JSON file.
7. Load a saved scenario, or export/import JSON to move setups between devices.
8. In BUILDS, select a runner and open Saved Uma builds to save/load one Uma.
9. The grade/rating row shows a labelled estimate. Open it to see the breakdown
   or enter the rating shown on your in-game Uma profile. Entered ratings save
   with builds/scenarios and clear automatically when the matching build changes.

Space: start/pause/resume. C: camera. R: replay. Esc: close results/pause.
Select a runner in the standings to follow them. Camera switches broadcast,
chase and overview. Results appear when the race finishes.

Portable 64-bit Windows app; OpenGL 3.3 capable graphics driver required.
The executable is unsigned. Android users should sideload UmaRaceStudio.apk.

Saved setups, scenario JSON files and exported CSV results normally appear under:
%APPDATA%\Godot\app_userdata\Uma Race Studio
Named scenario files are in its scenarios subfolder. Loading saves a recovery
copy of the working setup first. Export JSON lets you choose another folder.
Individual Uma files are in its uma-builds subfolder and can be loaded into a
selected runner slot in any scenario. Each load keeps the replaced build too.

The app runs pinned open-source Umalator simulator code with an original 3D
visualization. Read README.md and docs/ACCURACY.md for controls and scope.
This is an unofficial fan project and contains no official character assets.

The app is GPL-3.0-or-later. Keep LICENSE, all third-party notices and the
matching UmaRaceStudio-Source-v$Version.zip with redistributed binaries.
"@
Set-Content -LiteralPath (Join-Path $windowsDir 'START-HERE.txt') -Encoding UTF8 -Value $startHere
$zipPath = Join-Path $buildRoot "UmaRaceStudio-Windows-v$Version.zip"
# Use an explicit release allowlist; crash dumps or leftover debug files in the
# export folder must never become accidental downloadable package contents.
$windowsFiles = @($exe, $dll, (Join-Path $windowsDir 'README.md'), (Join-Path $windowsDir 'LICENSE'),
    (Join-Path $windowsDir 'START-HERE.txt'), (Join-Path $windowsDir 'docs'), (Join-Path $windowsDir 'third_party'))
if (Test-Path -LiteralPath (Join-Path $windowsDir 'CHANGELOG.md')) { $windowsFiles += Join-Path $windowsDir 'CHANGELOG.md' }
Compress-Archive -LiteralPath $windowsFiles -DestinationPath $zipPath -CompressionLevel Optimal -Force

# A direct allowlisted ZIP retains hidden ignore files and excludes tool settings/keys.
$sourceZip = Join-Path $buildRoot "UmaRaceStudio-Source-v$Version.zip"
$roots = @('project.godot', 'main.tscn', 'export_presets.cfg', 'README.md', 'LICENSE', '.gitignore',
    'addons', 'assets', 'scripts', 'tests', 'tools', 'docs', 'third_party', 'data', 'simulation', 'native')
if ($Version -in @('0.8.3','0.8.4')) {
    $roots += @('builds/build-reports/traffic-global-v0.8.2.json','builds/build-reports/traffic-global-v0.8.3.json')
}
if (Test-Path -LiteralPath (Join-Path $projectRoot 'CHANGELOG.md')) { $roots += 'CHANGELOG.md' }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$fileStream = [IO.File]::Open($sourceZip, [IO.FileMode]::Create)
$zip = [IO.Compression.ZipArchive]::new($fileStream, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rootName in $roots) {
        $path = Join-Path $projectRoot $rootName
        if (!(Test-Path -LiteralPath $path)) { throw "Source package input missing: $path" }
        $files = if ((Get-Item -LiteralPath $path -Force).PSIsContainer) {
            Get-ChildItem -LiteralPath $path -File -Recurse -Force
        } else { Get-Item -LiteralPath $path -Force }
        foreach ($file in $files) {
            $relative = $file.FullName.Substring($projectRoot.Length + 1).Replace('\', '/')
            if ($relative -match '(^|/)(node_modules|\.git|\.godot|\.tools)/' -or $relative -match '\.(log|tmp)$') { continue }
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $relative, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
        }
    }
} finally { $zip.Dispose(); $fileStream.Dispose() }
$versionedApk = Join-Path $buildRoot "UmaRaceStudio-Android-v$Version.apk"
Copy-Item -LiteralPath $apk -Destination $versionedApk -Force
$items = foreach ($file in @($exe, $dll, $apk, $zipPath, $sourceZip, $versionedApk)) {
    $info = Get-Item -LiteralPath $file
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    [PSCustomObject]@{ File = $info.FullName; Bytes = $info.Length; MiB = [math]::Round($info.Length / 1MB, 2); SHA256 = $hash }
}
$sums = $items | ForEach-Object { $_.SHA256 + '  ' + $_.File.Substring($buildRoot.Length + 1).Replace('\', '/') }
[IO.File]::WriteAllLines((Join-Path $buildRoot 'SHA256SUMS.txt'), $sums, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllLines((Join-Path $buildRoot "SHA256SUMS-v$Version.txt"), $sums, [Text.UTF8Encoding]::new($false))
$items | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $buildRoot 'package-summary.json') -Encoding UTF8
$items | Format-List
