<#
Checks Windows executable startup and the Android APK signature and manifest.
All Windows test saves and logs stay under .tools/test-user-data.
This does not substitute for testing rendering/touch controls on an Android device.
#>
[CmdletBinding()]
param(
    [ValidateSet('all', 'windows', 'android')][string]$Target = 'all',
    [string]$AndroidSdkPath = '',
    [string]$JavaSdkPath = '',
    [string]$WindowsExecutable = '',
    [string]$AndroidApk = ''
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path $projectRoot '.tools/test-user-data'
New-Item -ItemType Directory -Force -Path $testRoot | Out-Null

if ($Target -in @('all', 'windows')) {
    $exe = if ($WindowsExecutable) { (Resolve-Path -LiteralPath $WindowsExecutable).Path } else { Join-Path $projectRoot 'builds/windows/UmaRaceStudio.exe' }
    if (!(Test-Path -LiteralPath $exe)) { throw 'Build the Windows executable before running the smoke check.' }
    if (!(Test-Path -LiteralPath (Join-Path (Split-Path -Parent $exe) 'uma_js_runtime.windows.x86_64.dll'))) {
        throw 'Windows native runtime DLL must accompany the executable.'
    }
    $logFile = Join-Path $testRoot 'windows-startup.log'
    $previousAppData = $env:APPDATA
    try {
        # Godot's Windows backend uses APPDATA for user://. This changes only
        # this PowerShell process and its child, and is restored below.
        $env:APPDATA = $testRoot
        $process = Start-Process -FilePath $exe -ArgumentList @('--headless', '--quit-after', '120', '--log-file', ('"' + $logFile + '"')) -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Hidden -Wait -PassThru
        if ($process.ExitCode -ne 0) { throw "Windows startup failed with exit code $($process.ExitCode). See $logFile" }
    } finally { $env:APPDATA = $previousAppData }
    if (!(Test-Path -LiteralPath $logFile)) { throw "Windows startup did not produce its expected log: $logFile" }
    $startupErrors = @(Get-Content -LiteralPath $logFile | Where-Object { $_ -match '^(SCRIPT ERROR:|ERROR:)' -and $_ -notmatch 'Failed to read the root certificate store' })
    if ($startupErrors.Count -gt 0) { throw "Windows startup logged errors: $($startupErrors -join '; ')" }
    Write-Host 'Windows startup passed (120 headless frames; no script/runtime errors).'
}

if ($Target -in @('all', 'android')) {
    $apk = if ($AndroidApk) { (Resolve-Path -LiteralPath $AndroidApk).Path } else { Join-Path $projectRoot 'builds/android/UmaRaceStudio.apk' }
    if (!(Test-Path -LiteralPath $apk)) { throw 'Build the Android APK before running the smoke check.' }
    if (!$AndroidSdkPath) {
        if (Test-Path -LiteralPath (Join-Path $projectRoot '.tools/android-sdk')) { $AndroidSdkPath = Join-Path $projectRoot '.tools/android-sdk' }
        elseif ($env:ANDROID_HOME) { $AndroidSdkPath = $env:ANDROID_HOME }
        elseif ($env:ANDROID_SDK_ROOT) { $AndroidSdkPath = $env:ANDROID_SDK_ROOT }
        else { $AndroidSdkPath = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
    }
    if (!$JavaSdkPath) {
        if ($env:JAVA_HOME) { $JavaSdkPath = $env:JAVA_HOME }
        elseif (Test-Path -LiteralPath 'C:\Program Files\Android\openjdk\jdk-21.0.8') { $JavaSdkPath = 'C:\Program Files\Android\openjdk\jdk-21.0.8' }
        elseif (Test-Path -LiteralPath 'C:\Program Files\Android\Android Studio\jbr') { $JavaSdkPath = 'C:\Program Files\Android\Android Studio\jbr' }
        else { throw 'Pass -JavaSdkPath with your JDK path.' }
    }
    $buildTools = Join-Path $AndroidSdkPath 'build-tools/35.0.0'
    $previousJavaHome = $env:JAVA_HOME
    try {
        $env:JAVA_HOME = $JavaSdkPath
        & (Join-Path $buildTools 'apksigner.bat') verify --verbose $apk
        if ($LASTEXITCODE -ne 0) { throw 'Android APK signature verification failed.' }
        $manifest = & (Join-Path $buildTools 'aapt2.exe') dump badging $apk
        if ($LASTEXITCODE -ne 0) { throw 'Android APK manifest could not be read.' }
        $manifestText = $manifest -join "`n"
        if ($manifestText -notmatch "package: name='app\.umaracestudio\.simulator'") { throw 'Android package name is unexpected.' }
        if ($manifestText -notmatch 'launchable-activity:') { throw 'Android app has no launcher activity.' }
        if ($manifestText -notmatch "minSdkVersion:'24'") { throw 'Android minimum SDK is unexpected.' }
        if ($manifestText -notmatch "targetSdkVersion:'35'") { throw 'Android target SDK is unexpected.' }
        if ($manifestText -notmatch "native-code:.*'arm64-v8a'.*'armeabi-v7a'") { throw 'Android ARM64/ARMv7 libraries are missing.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [IO.Compression.ZipFile]::OpenRead($apk)
        try {
            $requiredEntries = @(
                'lib/arm64-v8a/libuma_js_runtime.android.arm64.so',
                'lib/armeabi-v7a/libuma_js_runtime.android.arm32.so',
                'assets/simulation/umalator_global.js',
                'assets/simulation/umalator_jp.js',
                'assets/data/catalog_global.json',
                'assets/data/catalog_jp.json'
            )
            foreach ($name in $requiredEntries) {
                $entry = $archive.GetEntry($name)
                if (!$entry -or $entry.Length -lt 1000) { throw "APK is missing required runtime data: $name" }
            }
            foreach ($notice in @('GODOT-LICENSE.txt', 'QUICKJS-NG-LICENSE.txt', 'UMALATOR-LICENSE.txt', 'IMMUTABLE-LICENSE.txt', 'PRANDO-LICENSE.txt')) {
                if (!$archive.GetEntry("assets/third_party/$notice")) { throw "APK is missing required license: $notice" }
            }
            foreach ($abi in @(@('arm64-v8a', 'arm64', 183), @('armeabi-v7a', 'arm32', 40))) {
                $stream = $archive.GetEntry("lib/$($abi[0])/libuma_js_runtime.android.$($abi[1]).so").Open()
                try {
                    $header = New-Object byte[] 20
                    if ($stream.Read($header, 0, 20) -ne 20 -or $header[0] -ne 127 -or $header[1] -ne 69 -or $header[2] -ne 76 -or $header[3] -ne 70 -or [BitConverter]::ToUInt16($header, 18) -ne $abi[2]) {
                        throw "Incorrect native ELF architecture in $($abi[0])."
                    }
                } finally { $stream.Dispose() }
            }
        } finally { $archive.Dispose() }
        $manifest | Where-Object { $_ -match 'package:|minSdkVersion:|targetSdkVersion:|application-label:|launchable-activity:|native-code:' } | Write-Host
        Write-Host 'Android package passed (signature, app identity, SDKs, launcher, native ARM runtimes, JS bundles and data).'
    } finally { $env:JAVA_HOME = $previousJavaHome }
}
