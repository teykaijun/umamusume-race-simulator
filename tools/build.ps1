<#
Examples:
  .\tools\build.ps1 -Target windows
  .\tools\build.ps1 -Target all -JavaSdkPath 'C:\Program Files\Android\openjdk\jdk-21.0.8'

Android uses the installed Android SDK and creates a local development signing
key. The APK is for sideloading; Play Store publication needs a release key/AAB.
No global Godot, Java, or Android settings are changed.
#>
[CmdletBinding()]
param(
    [ValidateSet('all', 'windows', 'android')][string]$Target = 'all',
    [string]$AndroidSdkPath = '',
    [string]$JavaSdkPath = '',
    [switch]$Setup
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'build-common.ps1')
$godotDir = Join-Path $projectRoot '.tools/godot'
$godotExe = Join-Path $godotDir 'Godot_v4.5.2-stable_win64_console.exe'
if ($Setup) { & (Join-Path $PSScriptRoot 'setup.ps1') }
if (!(Test-Path -LiteralPath $godotExe)) {
    throw 'Godot is missing. Run .\tools\setup.ps1 first, or pass -Setup.'
}
# The Windows editor loads the host DLL even during an Android-only export.
Assert-SimulationBuildCurrent $projectRoot
Assert-NativeBuildCurrent $projectRoot 'uma_js_runtime.windows.x86_64.dll'
if ($Target -in @('all', 'android')) {
    Assert-NativeBuildCurrent $projectRoot 'libuma_js_runtime.android.arm64.so'
    Assert-NativeBuildCurrent $projectRoot 'libuma_js_runtime.android.arm32.so'
}
New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot 'builds/windows'), (Join-Path $projectRoot 'builds/android'), (Join-Path $projectRoot '.tools/keys') | Out-Null

if ($Target -in @('all', 'android')) {
    if (!$AndroidSdkPath) {
        if (Test-Path -LiteralPath (Join-Path $projectRoot '.tools/android-sdk/platform-tools/adb.exe')) { $AndroidSdkPath = Join-Path $projectRoot '.tools/android-sdk' }
        elseif ($env:ANDROID_HOME) { $AndroidSdkPath = $env:ANDROID_HOME }
        elseif ($env:ANDROID_SDK_ROOT) { $AndroidSdkPath = $env:ANDROID_SDK_ROOT }
        else { $AndroidSdkPath = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
    }
    if (!$JavaSdkPath) {
        if ($env:JAVA_HOME) { $JavaSdkPath = $env:JAVA_HOME }
        elseif (Test-Path -LiteralPath 'C:\Program Files\Android\openjdk\jdk-21.0.8') { $JavaSdkPath = 'C:\Program Files\Android\openjdk\jdk-21.0.8' }
        elseif (Test-Path -LiteralPath 'C:\Program Files\Android\Android Studio\jbr') { $JavaSdkPath = 'C:\Program Files\Android\Android Studio\jbr' }
        else { throw 'Pass -JavaSdkPath with the path to a JDK 17 or newer.' }
    }
    if (!(Test-Path -LiteralPath (Join-Path $AndroidSdkPath 'platform-tools/adb.exe'))) {
        throw 'Android platform-tools were not found. Pass -AndroidSdkPath with your SDK path.'
    }
    $keytool = Join-Path $JavaSdkPath 'bin/keytool.exe'
    if (!(Test-Path -LiteralPath $keytool)) { throw "JDK keytool was not found at $keytool" }
    $keyFile = Join-Path $projectRoot '.tools/keys/debug.keystore'
    if (!(Test-Path -LiteralPath $keyFile)) {
        & $keytool -genkeypair -keystore $keyFile -storepass android -alias androiddebugkey -keypass android -dname 'CN=Android Debug,O=Uma Race Studio,C=US' -keyalg RSA -keysize 2048 -validity 10000
        if ($LASTEXITCODE -ne 0) { throw 'Android development key generation failed.' }
    }
    # Keep configuration in the portable editor, preserving its other settings.
    $editorData = Join-Path $godotDir 'editor_data'
    New-Item -ItemType Directory -Force -Path $editorData | Out-Null
    $settingsFile = Join-Path $editorData 'editor_settings-4.5.tres'
    if (Test-Path -LiteralPath $settingsFile) { $settings = Get-Content -LiteralPath $settingsFile -Raw }
    else { $settings = "[gd_resource type=`"EditorSettings`" format=3]`n`n[resource]`n" }
    $settingsMap = @{
        'export/android/java_sdk_path' = $JavaSdkPath.Replace('\','/')
        'export/android/android_sdk_path' = $AndroidSdkPath.Replace('\','/')
        'export/android/debug_keystore' = $keyFile.Replace('\','/')
        'export/android/debug_keystore_user' = 'androiddebugkey'
        'export/android/debug_keystore_pass' = 'android'
    }
    foreach ($key in $settingsMap.Keys) {
        $line = "$key = `"$($settingsMap[$key])`""
        $pattern = '(?m)^' + [regex]::Escape($key) + ' = .*\r?$'
        if ([regex]::IsMatch($settings, $pattern)) { $settings = [regex]::Replace($settings, $pattern, { param($match) $line }) }
        else { $settings += "$line`n" }
    }
    [IO.File]::WriteAllText($settingsFile, $settings, [Text.UTF8Encoding]::new($false))
}

$previousAppData = $env:APPDATA
$localBuildData = Join-Path $projectRoot '.tools/test-user-data'
$buildLogDir = Join-Path $projectRoot 'builds/build-reports'
New-Item -ItemType Directory -Force -Path $localBuildData, $buildLogDir | Out-Null
Push-Location $projectRoot
try {
    $env:APPDATA = $localBuildData
    & $godotExe --headless --path $projectRoot --editor --import --log-file (Join-Path $buildLogDir 'import.log')
    if ($LASTEXITCODE -ne 0) { throw 'Godot resource import failed.' }
    Assert-GodotBuildLog (Join-Path $buildLogDir 'import.log')
    if ($Target -in @('all', 'windows')) {
        $releaseInputs = Get-ReleaseInputFingerprint $projectRoot 'windows'
        & $godotExe --headless --path $projectRoot --export-release 'Windows Desktop' (Join-Path $projectRoot 'builds/windows/UmaRaceStudio.exe') --log-file (Join-Path $buildLogDir 'windows-export.log')
        if ($LASTEXITCODE -ne 0) { throw 'Windows export failed.' }
        Assert-GodotBuildLog (Join-Path $buildLogDir 'windows-export.log')
        Write-ReleaseBuildReceipt $projectRoot 'windows' $releaseInputs
        Copy-Item -LiteralPath (Join-Path $projectRoot 'third_party/GODOT-LICENSE.txt'), (Join-Path $projectRoot 'third_party/GODOT-COPYRIGHT.txt') -Destination (Join-Path $projectRoot 'builds/windows') -Force
        Write-Host 'Built builds/windows/UmaRaceStudio.exe'
    }
    if ($Target -in @('all', 'android')) {
        $releaseInputs = Get-ReleaseInputFingerprint $projectRoot 'android'
        & $godotExe --headless --path $projectRoot --export-debug 'Android' (Join-Path $projectRoot 'builds/android/UmaRaceStudio.apk') --log-file (Join-Path $buildLogDir 'android-export.log')
        if ($LASTEXITCODE -ne 0) { throw 'Android export failed.' }
        Assert-GodotBuildLog (Join-Path $buildLogDir 'android-export.log')
        Write-ReleaseBuildReceipt $projectRoot 'android' $releaseInputs
        Copy-Item -LiteralPath (Join-Path $projectRoot 'third_party/GODOT-LICENSE.txt'), (Join-Path $projectRoot 'third_party/GODOT-COPYRIGHT.txt') -Destination (Join-Path $projectRoot 'builds/android') -Force
        Write-Host 'Built builds/android/UmaRaceStudio.apk (development signed)'
    }
} finally {
    $env:APPDATA = $previousAppData
    Pop-Location
}
