<#
.SYNOPSIS
Builds the Steam Workshop preview image for Prosthetic Arms Plus.

.DESCRIPTION
Draws docs/workshop/previews/prosthetic-arms-plus.png (512x512, PNG) from sprites in the player's own
Barotrauma install: the Home & Harbor arm sprites the mod's three arms use (the utility arm, the arm
blade for the Medic Arm, the harpoon gun arm for the Diver's Arm), the last two tinted as in game. The
image is the only place in this repo where game art appears; the mod package itself ships none.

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
if (-not (Test-Path -LiteralPath $armAtlasPath)) { throw "Game file not found: $armAtlasPath" }

$size = 512
$canvas = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$graphics = [System.Drawing.Graphics]::FromImage($canvas)
$armAtlas = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $armAtlasPath))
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

    # Draws a sprite cut from an atlas, scaled, centred on (cx, cy), rotated by $angle degrees and
    # multiplied by $Tint (red, green, blue, 0-255), as the game tints an item with SpriteColor.
    function Add-Sprite {
        param($Atlas, [int[]]$Rect, [double]$Scale, [double]$CenterX, [double]$CenterY, [double]$Angle = 0, [int[]]$Tint = @(255, 255, 255))
        $width = $Rect[2] * $Scale
        $height = $Rect[3] * $Scale
        $matrix = [System.Drawing.Imaging.ColorMatrix]::new()
        $matrix.Matrix00 = [single]($Tint[0] / 255); $matrix.Matrix11 = [single]($Tint[1] / 255); $matrix.Matrix22 = [single]($Tint[2] / 255)
        $attributes = [System.Drawing.Imaging.ImageAttributes]::new()
        $attributes.SetColorMatrix($matrix)
        $state = $graphics.Save()
        $graphics.TranslateTransform([single]$CenterX, [single]$CenterY)
        $graphics.RotateTransform([single]$Angle)
        $target = [System.Drawing.Rectangle]::new([int](-$width / 2), [int](-$height / 2), [int]$width, [int]$height)
        $graphics.DrawImage($Atlas, $target, $Rect[0], $Rect[1], $Rect[2], $Rect[3], [System.Drawing.GraphicsUnit]::Pixel, $attributes)
        $graphics.Restore($state)
        $attributes.Dispose()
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

    # The three arms, upright, with their names. Rectangles are the item sprites in the DLC atlas; the
    # tints are the arms' SpriteColor in Items/medicarm.xml and Items/diverarm.xml.
    Add-Sprite -Atlas $armAtlas -Rect 144, 1, 21, 72 -Scale 3.5 -CenterX 96 -CenterY 312
    Add-Sprite -Atlas $armAtlas -Rect 121, 1, 22, 72 -Scale 3.5 -CenterX 256 -CenterY 312 -Tint 185, 225, 195
    # The Diver's Arm: the harpoon gun arm's forearm cut off at the wrist, with the hand the arm has in
    # game (the arm blade's hand sprite) in place of its end.
    Add-Sprite -Atlas $armAtlas -Rect 321, 99, 21, 50 -Scale 3.5 -CenterX 416 -CenterY 274 -Tint 165, 215, 205
    Add-Sprite -Atlas $armAtlas -Rect 124, 49, 19, 24 -Scale 3.5 -CenterX 418 -CenterY 400 -Tint 165, 215, 205
    Add-Title -Text 'UTILITY' -FontSize 34 -CenterX 96 -Top 448
    Add-Title -Text 'MEDIC' -FontSize 34 -CenterX 256 -Top 448
    Add-Title -Text 'DIVER' -FontSize 34 -CenterX 416 -Top 448

    $outPath = [System.IO.Path]::GetFullPath($OutFile)
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outPath))
    $canvas.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "wrote $outPath ($((Get-Item -LiteralPath $outPath).Length) bytes)"
}
finally {
    $armAtlas.Dispose(); $graphics.Dispose(); $canvas.Dispose()
}
