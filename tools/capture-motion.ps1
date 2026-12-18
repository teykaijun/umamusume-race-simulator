<# Capture actual app animation and encode a 960x600 GIF using existing Python/Pillow.
   Default: current source project. Pass -ExportedExe for the packaged Windows app.
   Keeps original 1440x900 PNG frames under builds; never installs dependencies. #>
[CmdletBinding()]
param(
    [ValidateSet('broadcast', 'chase', 'overview')][string]$Camera = 'chase',
    [ValidateRange(2, 600)][int]$Frames = 96,
    [ValidateRange(1, 60)][int]$Fps = 24,
    [ValidateRange(0, 300)][double]$StartTime = 35.0,
    [string]$OutputDirectory = '',
    [string]$ExportedExe = '',
    [string]$PythonPath = ''
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
if (!$OutputDirectory) { $OutputDirectory = Join-Path $projectRoot "builds/motion-review/$Camera" }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
if (!$PythonPath) {
    $pythonCommand = Get-Command python -ErrorAction SilentlyContinue
    if ($pythonCommand) { $PythonPath = $pythonCommand.Source }
}
if (!$PythonPath -or !(Test-Path -LiteralPath $PythonPath)) { throw 'Pass -PythonPath with an existing Python installation that includes Pillow.' }
& $PythonPath -c 'from PIL import Image; print("Pillow available for GIF encoding.")'
if ($LASTEXITCODE -ne 0) { throw 'The selected Python does not include Pillow. No dependency was installed.' }
if ($ExportedExe) {
    $exe = (Resolve-Path -LiteralPath $ExportedExe).Path
    $workingDirectory = Split-Path -Parent $exe
    $mode = 'exported Windows app'
} else {
    $exe = Join-Path $projectRoot '.tools/godot/Godot_v4.5.2-stable_win64_console.exe'
    $workingDirectory = $projectRoot
    $mode = 'source project'
}
if (!(Test-Path -LiteralPath $exe)) { throw "Capture executable missing: $exe" }
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$manifestPath = Join-Path $OutputDirectory 'motion-info.json'
# Reject a stale success marker if this capture exits before writing its manifest.
if (Test-Path -LiteralPath $manifestPath) { Remove-Item -LiteralPath $manifestPath }
$logPath = Join-Path $OutputDirectory 'capture.log'
$scriptPath = Join-Path $PSScriptRoot 'capture-motion.gd'
function Quote-ProcessArgument([string]$Value) {
    if ($Value.Contains('"')) { throw 'Capture paths must not contain a quotation mark.' }
    # Godot resolves absolute script paths consistently with forward slashes;
    # backslashes can prevent the exported project's extension list loading.
    return '"' + $Value.Replace('\', '/') + '"'
}
$arguments = @()
if (!$ExportedExe) { $arguments += @('--path', (Quote-ProcessArgument $projectRoot)) }
$arguments += @('--script', (Quote-ProcessArgument $scriptPath), '--log-file', (Quote-ProcessArgument $logPath), '--',
    (Quote-ProcessArgument "--motion-dir=$($OutputDirectory.Replace('\','/'))"), "--camera=$Camera", "--frames=$Frames", "--fps=$Fps",
    ('--start-time=' + $StartTime.ToString([Globalization.CultureInfo]::InvariantCulture)))
$previousAppData = $env:APPDATA
try {
    $env:APPDATA = Join-Path $projectRoot '.tools/test-user-data'
    New-Item -ItemType Directory -Force -Path $env:APPDATA | Out-Null
    $process = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $workingDirectory -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Motion capture exited $($process.ExitCode). See $logPath" }
} finally { $env:APPDATA = $previousAppData }
if (!(Test-Path -LiteralPath $logPath) -or !(Test-Path -LiteralPath $manifestPath)) { throw 'Capture did not produce its log and manifest.' }
$log = Get-Content -LiteralPath $logPath -Raw
if ($log -notmatch "(?m)^PASS: captured $Frames actual motion frames at $Fps fps" -or
    $log -match '(?m)^(SCRIPT ERROR:|FAIL:)' -or
    @($log -split "`n" | Where-Object { $_ -match '^ERROR:' -and $_ -notmatch 'Failed to read the root certificate store' }).Count) {
    throw "Motion capture failed its runtime check. See $logPath"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$manifest | Add-Member -NotePropertyName capture_mode -NotePropertyValue $mode -Force
$manifest | Add-Member -NotePropertyName capture_executable -NotePropertyValue $exe -Force
$manifest | Add-Member -NotePropertyName executable_sha256 -NotePropertyValue (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -Force
$manifest | Add-Member -NotePropertyName capture_script_sha256 -NotePropertyValue (Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash.ToLowerInvariant() -Force
$manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding utf8
$gifPath = Join-Path $OutputDirectory "race-$Camera.gif"
$encoder = @'
import hashlib, json, pathlib, sys
from PIL import Image
folder = pathlib.Path(sys.argv[1])
gif_path = pathlib.Path(sys.argv[2])
manifest_path = folder / 'motion-info.json'
info = json.loads(manifest_path.read_text(encoding='utf-8-sig'))
paths = [folder / 'frames' / name for name in info['frames']]
if len(paths) != int(sys.argv[3]):
    raise SystemExit('Unexpected number of captured frames')
hashes = [hashlib.sha256(p.read_bytes()).hexdigest() for p in paths]
if len(set(hashes)) < 2:
    raise SystemExit('Captured frames are static; refusing to label this as animation')
width, height = 960, 600
sample_indices = sorted(set(range(0, len(paths), max(1, len(paths)//12))) | {len(paths)-1})
sheet = Image.new('RGB', (240 * len(sample_indices), 150))
for x, index in enumerate(sample_indices):
    with Image.open(paths[index]) as frame:
        sheet.paste(frame.convert('RGB').resize((240,150), Image.Resampling.LANCZOS), (x*240,0))
palette = sheet.quantize(colors=256)
frames = []
for path in paths:
    with Image.open(path) as frame:
        frames.append(frame.convert('RGB').resize((width,height), Image.Resampling.LANCZOS).quantize(palette=palette, dither=Image.Dither.NONE))
fps = int(info['frame_rate'])
# GIF timing has 10ms resolution: distribute rounding to preserve total duration.
durations = [10 * (round((i+1)*100/fps) - round(i*100/fps)) for i in range(len(frames))]
frames[0].save(gif_path, save_all=True, append_images=frames[1:], duration=durations, loop=0, disposal=2, optimize=False)
with Image.open(gif_path) as check:
    if check.n_frames != len(frames) or check.size != (width,height):
        raise SystemExit('Encoded GIF frame count or size differs from captured animation')
    actual_duration = 0
    for index in range(check.n_frames):
        check.seek(index)
        actual_duration += check.info['duration']
    if actual_duration != sum(durations):
        raise SystemExit('Encoded GIF timing differs from captured sequence')
info['gif'] = {'file':gif_path.name,'width':width,'height':height,'frames':len(frames),'duration_ms':actual_duration,
               'unique_source_frames':len(set(hashes)),'sha256':hashlib.sha256(gif_path.read_bytes()).hexdigest(),
               'loop':'Repeated clip with an end cut, not seamless','processing':'Resize and palette encoding only; no generated or interpolated video frames'}
manifest_path.write_text(json.dumps(info,indent=2)+'\n',encoding='utf-8')
print(f'PASS: GIF contains {len(frames)} actual app frames, {actual_duration}ms, {width}x{height}; {gif_path.stat().st_size} bytes')
'@
& $PythonPath -c $encoder $OutputDirectory $gifPath $Frames
if ($LASTEXITCODE -ne 0) { throw 'GIF encoding or verification failed.' }
Write-Output "Motion review ready: $gifPath"
