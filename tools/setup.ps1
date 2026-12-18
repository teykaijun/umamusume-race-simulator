<#
Downloads official Godot binaries into this project only. The first full setup
downloads about 1.4 GB. Existing downloads and templates are reused.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$version = '4.5.2'
$release = "$version-stable"
$baseUrl = "https://github.com/godotengine/godot-builds/releases/download/$release"
$downloadDir = Join-Path $projectRoot '.tools/downloads'
$godotDir = Join-Path $projectRoot '.tools/godot'
$templateDir = Join-Path $projectRoot '.tools/templates'
New-Item -ItemType Directory -Force -Path $downloadDir, $godotDir, $templateDir | Out-Null
$manifest = Join-Path $downloadDir 'SHA512-SUMS.txt'
if (!(Test-Path -LiteralPath $manifest)) {
    Invoke-WebRequest -Uri "$baseUrl/SHA512-SUMS.txt" -OutFile $manifest
}

function Get-OfficialArchive([string]$Name, [string]$Destination) {
    if (!(Test-Path -LiteralPath $Destination)) {
        Write-Host "Downloading $Name from the official Godot release..."
        Invoke-WebRequest -Uri "$baseUrl/$Name" -OutFile $Destination
    }
    $line = Get-Content -LiteralPath $manifest | Where-Object { $_ -match ([regex]::Escape($Name) + '$') } | Select-Object -First 1
    if (!$line) { throw "The official checksum for $Name was not found." }
    $expected = ($line -split '\s+')[0]
    $actual = (Get-FileHash -LiteralPath $Destination -Algorithm SHA512).Hash
    if ($actual -ne $expected) { throw "Checksum mismatch: $Destination" }
}

$editorExe = Join-Path $godotDir "Godot_v$release`_win64_console.exe"
if (!(Test-Path -LiteralPath $editorExe)) {
    $editorZip = Join-Path $downloadDir 'godot-4.5.2-win64.zip'
    Get-OfficialArchive "Godot_v$release`_win64.exe.zip" $editorZip
    Expand-Archive -LiteralPath $editorZip -DestinationPath $godotDir -Force
}
Set-Content -LiteralPath (Join-Path $godotDir '_sc_') -Value '' -Encoding UTF8

$wanted = @('windows_debug_x86_64.exe', 'windows_release_x86_64.exe', 'android_debug.apk', 'android_release.apk')
$missing = @($wanted | Where-Object { !(Test-Path -LiteralPath (Join-Path $templateDir $_)) })
if ($missing.Count -gt 0) {
    $templates = Join-Path $downloadDir 'godot-4.5.2-templates.tpz'
    Get-OfficialArchive "Godot_v$release`_export_templates.tpz" $templates
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($templates)
    try {
        foreach ($name in $wanted) {
            $entry = $archive.GetEntry("templates/$name")
            if (!$entry) { throw "Export template not found in archive: $name" }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $templateDir $name), $true)
        }
    } finally { $archive.Dispose() }
}
Write-Host 'Godot 4.5.2 and Windows/Android export templates are ready.'
