<#
.SYNOPSIS
Builds the Steam Workshop preview image for Prosthetic Arms Plus.

.DESCRIPTION
Draws docs/workshop/previews/prosthetic-arms-plus.png (512x512, PNG) from sprites in the player's own
Barotrauma install: the Home & Harbor utility arm and the vanilla plasma cutter and crowbar. The image
is the only place in this repo where game art appears; the mod package itself ships none.

.PARAMETER GameDir
The Barotrauma install folder. Defaults to $env:BAROTRAUMA_DIR, then the default Steam library path.

.PARAMETER OutFile
Where to write the PNG.

.EXAMPLE
pwsh tools/make_preview.ps1
#>
[CmdletBinding()]
param(
    [string]$GameDir = $(if ($env:BAROTRAUMA_DIR) { $env:BAROTRAUMA_DIR } else { 'D:/Steam Library/steamapps/common/Barotrauma' }),
    [string]$OutFile = (Join-Path $PSScriptRoot '../docs/workshop/previews/prosthetic-arms-plus.png')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$armAtlasPath = Join-Path $GameDir 'DLC/Home & Harbor/Content/Items/Prosthetics/Prosthetics.png'
$toolsPath = Join-Path $GameDir 'Content/Items/Tools/tools.png'
foreach ($path in @($armAtlasPath, $toolsPath)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Game file not found: $path" }
}

$size = 512
$canvas = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$graphics = [System.Drawing.Graphics]::FromImage($canvas)
$armAtlas = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $armAtlasPath))
$tools = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $toolsPath))
try {
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias

    # Background: a steel-blue gradient, a little darker at the bottom (light enough for the dark crowbar).
    $full = [System.Drawing.Rectangle]::new(0, 0, $size, $size)
    $top = [System.Drawing.Color]::FromArgb(255, 70, 130, 158)
    $bottom = [System.Drawing.Color]::FromArgb(255, 44, 86, 110)
    $background = [System.Drawing.Drawing2D.LinearGradientBrush]::new($full, $top, $bottom, 90.0)
    $graphics.FillRectangle($background, $full)
    $background.Dispose()

    # Draws a sprite cut from an atlas, scaled, centred on (cx, cy) and rotated by $angle degrees.
    function Add-Sprite {
        param($Atlas, [int[]]$Rect, [double]$Scale, [double]$CenterX, [double]$CenterY, [double]$Angle = 0)
        $source = [System.Drawing.Rectangle]::new($Rect[0], $Rect[1], $Rect[2], $Rect[3])
        $width = $Rect[2] * $Scale
        $height = $Rect[3] * $Scale
        $state = $graphics.Save()
        $graphics.TranslateTransform([single]$CenterX, [single]$CenterY)
        $graphics.RotateTransform([single]$Angle)
        $target = [System.Drawing.RectangleF]::new([single](-$width / 2), [single](-$height / 2), [single]$width, [single]$height)
        $graphics.DrawImage($Atlas, $target, $source, [System.Drawing.GraphicsUnit]::Pixel)
        $graphics.Restore($state)
    }

    # Draws outlined text centred on x.
    function Add-Title {
        param([string]$Text, [single]$FontSize, [single]$CenterX, [single]$Top)
        $family = [System.Drawing.FontFamily]::new('Impact')
        $format = [System.Drawing.StringFormat]::new()
        $format.Alignment = [System.Drawing.StringAlignment]::Center
        $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $path.AddString($Text, $family, 0, $FontSize, [System.Drawing.PointF]::new($CenterX, $Top), $format)
        $outline = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 30, 26, 22), 10)
        $outline.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $fill = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 246, 238, 222))
        $graphics.DrawPath($outline, $path)
        $graphics.FillPath($fill, $path)
        $outline.Dispose(); $fill.Dispose(); $path.Dispose(); $format.Dispose(); $family.Dispose()
    }

    Add-Title -Text 'PROSTHETIC ARMS' -FontSize 66 -CenterX 256 -Top 14
    Add-Title -Text 'PLUS' -FontSize 60 -CenterX 256 -Top 96

    # The utility arm (DLC atlas 144,1,21,72), large on the left.
    Add-Sprite -Atlas $armAtlas -Rect 144, 1, 21, 72 -Scale 4.6 -CenterX 104 -CenterY 338 -Angle 12
    # The two tools the mod adds: the vanilla plasma cutter and crowbar sprites.
    Add-Sprite -Atlas $tools -Rect 0, 166, 159, 87 -Scale 1.75 -CenterX 352 -CenterY 268 -Angle -6
    Add-Sprite -Atlas $tools -Rect 227, 225, 130, 30 -Scale 2.1 -CenterX 352 -CenterY 420 -Angle -14
    Add-Title -Text '+' -FontSize 80 -CenterX 196 -Top 268

    $outPath = [System.IO.Path]::GetFullPath($OutFile)
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outPath))
    $canvas.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "wrote $outPath ($((Get-Item -LiteralPath $outPath).Length) bytes)"
}
finally {
    $armAtlas.Dispose(); $tools.Dispose(); $graphics.Dispose(); $canvas.Dispose()
}
