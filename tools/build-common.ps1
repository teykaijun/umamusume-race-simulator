# Shared release validation; importing this file does not build or export anything.
function Assert-GodotBuildLog([string]$Path) {
    if (!(Test-Path -LiteralPath $Path)) { throw "Godot did not create a build log: $Path" }
    $errors = @(Get-Content -LiteralPath $Path | Where-Object {
        $_ -match '^\s*(SCRIPT ERROR:|ERROR:)' -and $_ -notmatch 'Failed to read the root certificate store'
    })
    if ($errors.Count) { throw "Godot reported errors in ${Path}: $($errors -join '; ')" }
}

function Get-NativeSourceHashes([string]$Root) {
    $inputs = @('native/src/uma_js_runtime.c', 'native/src/gdextension_interface.h',
        'native/vendor/quickjs/quickjs-amalgam.c', 'native/vendor/quickjs/quickjs.h',
        'tools/build-native.ps1')
    $hashes = [ordered]@{}
    foreach ($relativePath in $inputs) {
        $hashes[$relativePath] = (Get-FileHash -LiteralPath (Join-Path $Root $relativePath) -Algorithm SHA256).Hash
    }
    return $hashes
}

function Write-NativeBuildManifest([string]$Root, [string]$Name) {
    $directory = Join-Path $Root 'native/build-manifests'
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    $manifest = [ordered]@{
        format = 1
        binary = $Name
        sha256 = (Get-FileHash -LiteralPath (Join-Path $Root "native/bin/$Name") -Algorithm SHA256).Hash
        sources = Get-NativeSourceHashes $Root
    }
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $directory "$Name.json") -Encoding UTF8
}

function Assert-NativeBuildCurrent([string]$Root, [string]$Name) {
    $binary = Join-Path $Root "native/bin/$Name"
    $manifestPath = Join-Path $Root "native/build-manifests/$Name.json"
    $rebuild = 'Run tools/build-native.ps1 -Target all (use -Setup if toolchains are missing).'
    if (!(Test-Path -LiteralPath $binary) -or !(Test-Path -LiteralPath $manifestPath)) {
        throw "Native binary/build manifest missing for $Name. $rebuild"
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($manifest.format -ne 1 -or $manifest.binary -ne $Name -or
        $manifest.sha256 -ne (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash) {
        throw "Native binary does not match its build manifest: $Name. $rebuild"
    }
    $expected = Get-NativeSourceHashes $Root
    foreach ($key in $expected.Keys) {
        if ($manifest.sources.$key -ne $expected[$key]) {
            throw "Native binary $Name is stale after a change to $key. $rebuild"
        }
    }
}

function Get-ReleaseVersion([string]$Root) {
    $presets = Get-Content -LiteralPath (Join-Path $Root 'export_presets.cfg') -Raw
    $match = [regex]::Match($presets, '(?m)^version/name="([0-9]+\.[0-9]+\.[0-9]+)"\r?$')
    if (!$match.Success) { throw 'The export presets have no valid release version.' }
    $version = $match.Groups[1].Value
    foreach ($field in @('application/file_version', 'application/product_version')) {
        if ($presets -notmatch ('(?m)^' + [regex]::Escape($field) + '="' + [regex]::Escape($version + '.0') + '"\r?$')) {
            throw "Windows and Android export versions do not agree: $field"
        }
    }
    return $version
}

function Get-SimulationInputFiles([string]$Root) {
    $paths = @('data/starting-stalls.json', 'simulation/package-lock.json', 'simulation/course_traffic_data.json', 'simulation/field_cooldown_data.json', 'simulation/field_jp_data.json', 'simulation/jp_balance_data.json','simulation/jp_december_data.json', 'simulation/skill_evolutions.json', 'third_party/umalator-provenance.json')
    $paths += Get-ChildItem -LiteralPath (Join-Path $Root 'simulation') -File |
        Where-Object { $_.Extension -in @('.ts', '.mjs') -and $_.Name -notmatch '^(test|reference|mechanics_probe)' } |
        ForEach-Object { 'simulation/' + $_.Name }
    $paths += Get-ChildItem -LiteralPath (Join-Path $Root 'simulation/patches') -Filter '*.mjs' -File |
        ForEach-Object { 'simulation/patches/' + $_.Name }
    $provenance = Get-Content -LiteralPath (Join-Path $Root 'third_party/umalator-provenance.json') -Raw | ConvertFrom-Json
    foreach ($file in $provenance.files) { $paths += 'third_party/umalator/' + $file.path }
    return @($paths | Sort-Object -Unique)
}

function Assert-SimulationBuildCurrent([string]$Root) {
    $path = Join-Path $Root 'simulation/build-manifest.json'
    $rebuild = 'Run npm ci and npm run build in simulation, then rerun the simulator checks.'
    if (!(Test-Path -LiteralPath $path)) { throw "Simulator build manifest missing. $rebuild" }
    $manifest = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    if ($manifest.schema -ne 1) { throw "Unknown simulator build manifest format. $rebuild" }
    $expectedInputs = @(Get-SimulationInputFiles $Root)
    $expectedOutputs = @('simulation/umalator_global.js', 'simulation/umalator_jp.js')
    if ((@($manifest.inputs.path | Sort-Object) -join "`n") -cne ($expectedInputs -join "`n") -or
        (@($manifest.outputs.path | Sort-Object) -join "`n") -cne ($expectedOutputs -join "`n")) {
        throw "Simulator build manifest does not cover the current source/output files. $rebuild"
    }
    foreach ($file in @($manifest.inputs) + @($manifest.outputs)) {
        $full = Join-Path $Root $file.path
        if (!(Test-Path -LiteralPath $full) -or
            $file.sha256 -ne (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash) {
            throw "Simulator bundle is stale or changed: $($file.path). $rebuild"
        }
    }
}

function Get-ReleaseInputFiles([string]$Root, [string]$Target) {
    # Runtime inputs only: documentation can be corrected after export without
    # rebuilding the game, but its executable source and bundled data cannot.
    $paths = @('project.godot', 'main.tscn', 'export_presets.cfg',
        'native/uma_js_runtime.gdextension',
        'simulation/umalator_global.js', 'simulation/umalator_jp.js', 'simulation/build-manifest.json')
    if ($Target -eq 'windows') { $paths += 'native/bin/uma_js_runtime.windows.x86_64.dll' }
    elseif ($Target -eq 'android') { $paths += @('native/bin/libuma_js_runtime.android.arm64.so', 'native/bin/libuma_js_runtime.android.arm32.so') }
    else { throw "Unknown export target: $Target" }
    foreach ($directory in @('scripts', 'assets', 'data', 'addons')) {
        $paths += Get-ChildItem -LiteralPath (Join-Path $Root $directory) -File -Recurse |
            Where-Object { $_.Extension -ne '.import' } |
            ForEach-Object { $_.FullName.Substring($Root.Length + 1).Replace('\', '/') }
    }
    $paths += Get-ChildItem -LiteralPath (Join-Path $Root 'third_party') -File |
        Where-Object { $_.Extension -in @('.txt', '.json') } |
        ForEach-Object { $_.FullName.Substring($Root.Length + 1).Replace('\', '/') }
    return @($paths | Sort-Object -Unique)
}

function Get-ReleaseInputFingerprint([string]$Root, [string]$Target) {
    $lines = foreach ($relativePath in (Get-ReleaseInputFiles $Root $Target)) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $Root $relativePath) -Algorithm SHA256).Hash
        $relativePath + ':' + $hash
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-ReleaseOutputFiles([string]$Target) {
    if ($Target -eq 'windows') { return @('windows/UmaRaceStudio.exe', 'windows/uma_js_runtime.windows.x86_64.dll') }
    if ($Target -eq 'android') { return @('android/UmaRaceStudio.apk') }
    throw "Unknown export target: $Target"
}

function Write-ReleaseBuildReceipt([string]$Root, [string]$Target, [string]$InputFingerprint) {
    if ((Get-ReleaseInputFingerprint $Root $Target) -ne $InputFingerprint) {
        throw 'Runtime source changed during export. Run tools/build.ps1 again before packaging.'
    }
    $outputs = [ordered]@{}
    foreach ($relativePath in (Get-ReleaseOutputFiles $Target)) {
        $outputs[$relativePath] = (Get-FileHash -LiteralPath (Join-Path $Root "builds/$relativePath") -Algorithm SHA256).Hash
    }
    $directory = Join-Path $Root 'builds/build-reports'
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    [ordered]@{ format = 1; target = $Target; version = Get-ReleaseVersion $Root; inputs = $InputFingerprint; outputs = $outputs } |
        ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $directory "$Target-receipt.json") -Encoding UTF8
}

function Assert-ReleaseBuildCurrent([string]$Root, [string]$Target, [string]$Version) {
    $path = Join-Path $Root "builds/build-reports/$Target-receipt.json"
    $rebuild = 'Run tools/build.ps1 -Target all before packaging.'
    if (!(Test-Path -LiteralPath $path)) { throw "Missing $Target export receipt. $rebuild" }
    $receipt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    if ($receipt.format -ne 1 -or $receipt.target -ne $Target -or $receipt.version -ne $Version -or (Get-ReleaseVersion $Root) -ne $Version) {
        throw "Requested package version does not match the $Target export. $rebuild"
    }
    if ($receipt.inputs -ne (Get-ReleaseInputFingerprint $Root $Target)) { throw "Runtime source/data changed after $Target export. $rebuild" }
    foreach ($relativePath in (Get-ReleaseOutputFiles $Target)) {
        $output = Join-Path $Root "builds/$relativePath"
        if (!(Test-Path -LiteralPath $output) -or $receipt.outputs.$relativePath -ne (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash) {
            throw "Exported file is missing or modified: $relativePath. $rebuild"
        }
    }
}
