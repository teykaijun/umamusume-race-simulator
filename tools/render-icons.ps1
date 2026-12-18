<# Render Android launcher assets from the repository's original SVG icon. #>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$godot = Join-Path $projectRoot '.tools/godot/Godot_v4.5.2-stable_win64_console.exe'
if (!(Test-Path -LiteralPath $godot)) { throw 'Run tools/setup.ps1 first.' }
$script = Join-Path $projectRoot '.tools/render_android_icons.gd'
$code = @'
extends SceneTree

func _initialize() -> void:
    var svg: String = FileAccess.get_file_as_string("res://assets/icon.svg")
    var main_icon: Image = Image.new()
    if main_icon.load_svg_from_string(svg, 192.0 / 256.0) != OK:
        push_error("Could not render main SVG icon")
        quit(1)
        return
    main_icon.save_png("res://assets/icon-192.png")
    var foreground_svg: String = svg.replace('<rect width="256" height="256" rx="56" fill="#152e37"/>', '')
    var glyph: Image = Image.new()
    if glyph.load_svg_from_string(foreground_svg, 320.0 / 256.0) != OK:
        push_error("Could not render adaptive foreground")
        quit(1)
        return
    glyph.convert(Image.FORMAT_RGBA8)
    var foreground: Image = Image.create(432, 432, false, Image.FORMAT_RGBA8)
    foreground.fill(Color.TRANSPARENT)
    foreground.blit_rect(glyph, Rect2i(0, 0, 320, 320), Vector2i(56, 56))
    foreground.save_png("res://assets/icon-foreground-432.png")
    var background: Image = Image.create(432, 432, false, Image.FORMAT_RGBA8)
    background.fill(Color("152e37"))
    background.save_png("res://assets/icon-background-432.png")
    var monochrome: Image = foreground.duplicate()
    var dark_r: float = Color("152e37").r
    var light_r: float = Color("c9ef76").r
    for y: int in range(432):
        for x: int in range(432):
            var pixel: Color = foreground.get_pixel(x, y)
            var opacity: float = pixel.a * clampf((pixel.r - dark_r) / (light_r - dark_r), 0.0, 1.0)
            monochrome.set_pixel(x, y, Color(1.0, 1.0, 1.0, opacity))
    monochrome.save_png("res://assets/icon-monochrome-432.png")
    print("Rendered Android main, adaptive foreground/background, and monochrome icons")
    quit(0)
'@
[IO.File]::WriteAllText($script, $code, [Text.UTF8Encoding]::new($false))
$previousAppData = $env:APPDATA
try {
    $env:APPDATA = Join-Path $projectRoot '.tools/test-user-data'
    & $godot --headless --path $projectRoot --script $script --log-file (Join-Path $projectRoot '.tools/render-icons.log')
    if ($LASTEXITCODE -ne 0) { throw 'Android icon generation failed.' }
} finally { $env:APPDATA = $previousAppData }
