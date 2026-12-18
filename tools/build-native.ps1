<#
Build the native JavaScript bridge with local, pinned portable toolchains.
  .\tools\build-native.ps1 -Setup
  .\tools\build-native.ps1 -Target windows

The Android NDK's Clang builds all targets. Windows uses LLVM-MinGW's portable
headers/static libraries; no installed Windows SDK, CMake or C++ bindings needed.
Toolchain setup downloads official archives only and changes no global settings.
#>
[CmdletBinding()]
param(
    [ValidateSet('all', 'windows', 'android')][string]$Target = 'all',
    [switch]$Setup
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'build-common.ps1')
$nativeTools = Join-Path $projectRoot '.tools/native'
$downloads = Join-Path $projectRoot '.tools/downloads'
$ndk = Join-Path $nativeTools 'android-ndk-r29'
$mingw = Join-Path $nativeTools 'llvm-mingw-20260922-ucrt-x86_64'
$clang = Join-Path $ndk 'toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe'
$bin = Join-Path $projectRoot 'native/bin'
New-Item -ItemType Directory -Force -Path $bin | Out-Null

function Get-Toolchain([string]$Url, [string]$File, [string]$Algorithm, [string]$Hash, [string]$Expected) {
    if (Test-Path -LiteralPath $Expected) { return }
    New-Item -ItemType Directory -Force -Path $downloads, $nativeTools | Out-Null
    $archive = Join-Path $downloads $File
    if (!(Test-Path -LiteralPath $archive)) {
        Write-Host "Downloading $File"
        Invoke-WebRequest -Uri $Url -OutFile $archive
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm $Algorithm).Hash -ne $Hash) {
        throw "Checksum mismatch for $archive. Remove that archive and retry."
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $nativeTools -Force
    if (!(Test-Path -LiteralPath $Expected)) { throw "Toolchain extraction failed: $Expected" }
}

if ($Setup) {
    Get-Toolchain 'https://dl.google.com/android/repository/android-ndk-r29-windows.zip' 'android-ndk-r29-windows.zip' 'SHA1' 'AB3BB30FBB9E6903666D60C55D11E78B04E07472' $clang
    if ($Target -in @('all', 'windows')) {
        Get-Toolchain 'https://github.com/mstorsjo/llvm-mingw/releases/download/20260922/llvm-mingw-20260922-ucrt-x86_64.zip' 'llvm-mingw-20260922-ucrt-x86_64.zip' 'SHA256' 'E3AD77D117A4BEA19A7A3B333341824D79A5A371004A10E25B8504E7B3047666' (Join-Path $mingw 'include/windows.h')
    }
}
if (!(Test-Path -LiteralPath $clang)) { throw 'Native compiler missing. Run tools/build-native.ps1 -Setup.' }
if ($Target -in @('all', 'windows') -and !(Test-Path -LiteralPath (Join-Path $mingw 'include/windows.h'))) {
    throw 'Windows headers/libraries missing. Run tools/build-native.ps1 -Setup.'
}

$common = @('-std=c11', '-O2', '-DNDEBUG', '-D_GNU_SOURCE', '-DQUICKJS_NG_BUILD', '-fvisibility=hidden', '-shared',
    (Join-Path $projectRoot 'native/src/uma_js_runtime.c'),
    (Join-Path $projectRoot 'native/vendor/quickjs/quickjs-amalgam.c'),
    '-I', (Join-Path $projectRoot 'native/src'), '-I', (Join-Path $projectRoot 'native/vendor/quickjs'))

function Compile-Runtime([string]$Name, [string[]]$Flags) {
    $output = Join-Path $bin $Name
    Write-Host "Building $Name"
    & $clang @common @Flags -o $output
    if ($LASTEXITCODE -ne 0) { throw "Native compilation failed for $Name (exit $LASTEXITCODE)." }
    Write-NativeBuildManifest $projectRoot $Name
    $item = Get-Item -LiteralPath $output
    Write-Host ("Built {0}: {1:N0} bytes" -f $Name, $item.Length)
}

if ($Target -in @('all', 'windows')) {
    Compile-Runtime 'uma_js_runtime.windows.x86_64.dll' @('--target=x86_64-w64-windows-gnu', "--sysroot=$mingw",
        '-fuse-ld=lld', '-nodefaultlibs', '-static', '-Wl,--no-insert-timestamp',
        '-lmingw32', '-lmingwex', '-lucrt', '-lkernel32', '-ladvapi32', '-lshell32', '-luser32', '-lws2_32',
        (Join-Path $mingw 'lib/clang/23/lib/windows/libclang_rt.builtins-x86_64.a'))
}
if ($Target -in @('all', 'android')) {
    $androidFlags = @('-fPIC', '-Wl,-z,max-page-size=16384', '-Wl,-z,common-page-size=4096', '-Wl,--no-undefined', '-lm', '-ldl')
    Compile-Runtime 'libuma_js_runtime.android.arm64.so' (@('--target=aarch64-linux-android24') + $androidFlags)
    Compile-Runtime 'libuma_js_runtime.android.arm32.so' (@('--target=armv7a-linux-androideabi24') + $androidFlags)
}
