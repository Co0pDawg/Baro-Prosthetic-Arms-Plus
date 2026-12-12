<#
.SYNOPSIS
Builds the Steam Workshop preview image for Prosthetics Plus.

.DESCRIPTION
Draws docs/workshop/previews/prosthetics-plus.png (512x512, PNG) from art in the player's own
Barotrauma install: the Home & Harbor arm sprites the mod's five arms use (the utility arm; the arm blade
for the Medic, Advanced Medic and Security Arms; the harpoon gun arm for the Diver's Arm), tinted as in
game, and below them the two eyes' inventory icons, the scooter leg as worn with its motor, and the
three chest implants' inventory icons. The image is the only place in this repo where game art appears;
the mod package itself ships none.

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
    [string]$OutFile = (Join-Path $PSScriptRoot '../docs/workshop/previews/prosthetics-plus.png')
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
$otherAtlases = foreach ($relative in 'DLC/Home & Harbor/Content/UI/InventoryIconAtlas.png', 'Content/Items/InventoryIconAtlas.png', 'DLC/Home & Harbor/Content/Items/Jobgear/Security/SecurityGears.png', 'Content/Items/JobGear/TalentGear.png') {
    $path = Join-Path $GameDir $relative
    if (-not (Test-Path -LiteralPath $path)) { throw "Game file not found: $path" }
    [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $path))
}
$dlcIcons, $gameIcons, $securityGear, $talentGear = $otherAtlases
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
        param([string]$Text, [single]$FontSize, [single]$CenterX, [single]$Top, [single]$OutlineWidth = 10)
        $family = [System.Drawing.FontFamily]::new('Impact')
        $format = [System.Drawing.StringFormat]::new()
        $format.Alignment = [System.Drawing.StringAlignment]::Center
        $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
        $path.AddString($Text, $family, 0, $FontSize, [System.Drawing.PointF]::new($CenterX, $Top), $format)
        $outline = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 30, 26, 22), $OutlineWidth)
        $outline.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $fill = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 246, 238, 222))
        $graphics.DrawPath($outline, $path)
        $graphics.FillPath($fill, $path)
        $outline.Dispose(); $fill.Dispose(); $path.Dispose(); $format.Dispose(); $family.Dispose()
    }

    Add-Title -Text 'PROSTHETICS' -FontSize 58 -CenterX 256 -Top 4
    Add-Title -Text 'PLUS' -FontSize 50 -CenterX 256 -Top 68

    # Row 1: the five arms, upright, with their names. Rectangles are the item sprites in the DLC atlas;
    # the tints are the arms' SpriteColor in Items/medicarm.xml, diverarm.xml and securityarm.xml.
    $armScale = 2.5
    $armY = 236
    Add-Sprite -Atlas $armAtlas -Rect 144, 1, 21, 72 -Scale $armScale -CenterX 56 -CenterY $armY
    Add-Sprite -Atlas $armAtlas -Rect 121, 1, 22, 72 -Scale $armScale -CenterX 156 -CenterY $armY -Tint 185, 225, 195
    Add-Sprite -Atlas $armAtlas -Rect 121, 1, 22, 72 -Scale $armScale -CenterX 256 -CenterY $armY -Tint 195, 205, 240
    # The Diver's Arm: the harpoon gun arm's forearm cut off at the wrist, with the hand the arm has in
    # game (the arm blade's hand sprite) in place of its end.
    Add-Sprite -Atlas $armAtlas -Rect 321, 99, 21, 50 -Scale $armScale -CenterX 356 -CenterY ($armY - 27) -Tint 165, 215, 205
    Add-Sprite -Atlas $armAtlas -Rect 124, 49, 19, 24 -Scale $armScale -CenterX 357 -CenterY ($armY + 63) -Tint 165, 215, 205
    Add-Sprite -Atlas $armAtlas -Rect 121, 1, 22, 72 -Scale $armScale -CenterX 456 -CenterY $armY -Tint 235, 195, 190
    Add-Title -Text 'UTILITY' -FontSize 21 -CenterX 56 -Top 330 -OutlineWidth 7
    Add-Title -Text 'MEDIC' -FontSize 21 -CenterX 156 -Top 330 -OutlineWidth 7
    Add-Title -Text 'ADV. MEDIC' -FontSize 21 -CenterX 256 -Top 330 -OutlineWidth 7
    Add-Title -Text 'DIVER' -FontSize 21 -CenterX 356 -Top 330 -OutlineWidth 7
    Add-Title -Text 'SECURITY' -FontSize 21 -CenterX 456 -Top 330 -OutlineWidth 7

    # Row 2: the eyes, the leg and the chest implants, as their inventory icons with the items'
    # InventoryIconColor (Items/eyes.xml, legs.xml, chest.xml).
    $iconY = 410
    Add-Sprite -Atlas $dlcIcons -Rect 320, 0, 64, 64 -Scale 1.0 -CenterX 50 -CenterY $iconY -Tint 255, 210, 160
    Add-Sprite -Atlas $dlcIcons -Rect 256, 0, 64, 64 -Scale 1.0 -CenterX 118 -CenterY $iconY -Tint 175, 230, 190
    # The scooter leg as worn: the item's leg-and-foot sprite with the motor sprite in front, placed as
    # Items/legs.xml places it (both origins on the limb's centre: leg 64,102,30,98 at 0.4,0.6; motor
    # 10,302,26,56 at 0.92,0.51).
    $legScale = 0.62
    Add-Sprite -Atlas $armAtlas -Rect 64, 102, 53, 128 -Scale $legScale -CenterX (204 + 6.0 * $legScale) -CenterY $iconY -Tint 225, 205, 170
    Add-Sprite -Atlas $armAtlas -Rect 10, 302, 26, 56 -Scale $legScale -CenterX (204 - 19.4 * $legScale) -CenterY ($iconY - 5.8 * $legScale) -Tint 225, 205, 170
    Add-Sprite -Atlas $gameIcons -Rect 960, 256, 64, 64 -Scale 1.0 -CenterX 300 -CenterY $iconY -Tint 170, 205, 255
    Add-Sprite -Atlas $securityGear -Rect 128, 0, 128, 128 -Scale 0.5 -CenterX 372 -CenterY $iconY -Tint 205, 180, 255
    Add-Sprite -Atlas $talentGear -Rect 198, 132, 67, 57 -Scale 1.0 -CenterX 444 -CenterY $iconY -Tint 255, 190, 120
    Add-Title -Text 'EYES' -FontSize 21 -CenterX 84 -Top 456 -OutlineWidth 7
    Add-Title -Text 'LEG' -FontSize 21 -CenterX 204 -Top 456 -OutlineWidth 7
    Add-Title -Text 'CHEST IMPLANTS' -FontSize 21 -CenterX 372 -Top 456 -OutlineWidth 7

    $outPath = [System.IO.Path]::GetFullPath($OutFile)
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outPath))
    $canvas.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "wrote $outPath ($((Get-Item -LiteralPath $outPath).Length) bytes)"
}
finally {
    $armAtlas.Dispose(); $otherAtlases | ForEach-Object { $_.Dispose() }; $graphics.Dispose(); $canvas.Dispose()
}
