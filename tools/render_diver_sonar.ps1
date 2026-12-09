<#
.SYNOPSIS
Renders the Diver's Arm's inventory icon candidates and its wrist sonar as worn, for the owner to choose from.

.DESCRIPTION
Draws, from the player's own Barotrauma install, two rows on a dark background, all tinted with the arm's
colour (InventoryIconColor and SpriteColor 165,215,205, ProstheticsPlus/Items/diverarm.xml):

Top row, the icon candidates of diverarmprosthetic: the DLC harpoon arm's forearm sprite from the Home &
Harbor atlas Prosthetics.png, whole (321,99,21,73) and as the arm wears it, cut at the wrist (321,99,21,54).
Each is drawn into a slot as the game draws an InventoryIcon (client Inventory.cs DrawSlot): centred on its
origin, upright (the XML Sprite constructor reads no rotation), at the scale
min((slot - 10) / width, (slot - 10) / height, 2). The slot is drawn at its size in pixels and enlarged.

Bottom row, the worn arm in sonar mode (mode 3), facing right and facing left, for each device placement:
the forearm sprite (the wrist cut, origin 0.48,0.54), the device sprite (a crop of the vanilla handheld
sonar's sprite in Content/Items/Tools/tools.png, 227,163,48,24) and the bare hand (DLC 124,49,19,24, origin
0.4,0.5). The device is a Wearable sprite on the forearm limb, so it follows the game's maths for those
(client Limb.cs CalculateDrawParameters, Sprite.cs RelativeOrigin): its origin, a fraction of its source
rectangle from the top-left, lies on the limb centre; it is drawn at rotation -rotation (counter-clockwise
on screen for a positive rotation attribute, as the DLC's retracted arm blade, rotation 90, lies along the
forearm); with inheritscale and ignorelimbscale it has the forearm sprite's scale multipliers, so it is drawn
at its scale / 1.1 in forearm-atlas pixels. Facing left, the game flips each sprite and mirrors its origin's
x and its rotation, which mirrors the whole limb about its centre; that is what the left panel shows. The
device comes after the forearm sprite, so in front of it; the hand (depthlimb the forearm) is in front of both.
The hand is approximate: it sits on its own limb, about 18.4 world pixels below the forearm's centre with the
wrist straight, at its own scale 0.6 against the forearm's 0.605. Markers: the forearm limb centre and the
hand limb centre (crosses).

Targets PowerShell 7 (pwsh) on Windows (System.Drawing).

.PARAMETER ProstheticsAtlasPath
The Home & Harbor atlas Prosthetics.png. Defaults to the DLC folder under $env:BAROTRAUMA_DIR, else under the
default Steam library path.

.PARAMETER ToolsAtlasPath
The vanilla atlas Content/Items/Tools/tools.png. Defaults to the same install as the DLC atlas.

.PARAMETER OutDir
The folder to write diver-sonar-render.png into. Created when missing.

.PARAMETER Zoom
Screen pixels per forearm-atlas pixel in the worn panels.

.PARAMETER SlotSize
The inventory slot's size in screen pixels for the icon row.

.EXAMPLE
pwsh tools/render_diver_sonar.ps1 -OutDir ./render
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$ProstheticsAtlasPath = (Join-Path -Path $(if ($env:BAROTRAUMA_DIR) { $env:BAROTRAUMA_DIR } else { 'D:/Steam Library/steamapps/common/Barotrauma' }) -ChildPath 'DLC/Home & Harbor/Content/Items/Prosthetics/Prosthetics.png'),
    [ValidateNotNullOrEmpty()]
    [string]$ToolsAtlasPath = (Join-Path -Path $(if ($env:BAROTRAUMA_DIR) { $env:BAROTRAUMA_DIR } else { 'D:/Steam Library/steamapps/common/Barotrauma' }) -ChildPath 'Content/Items/Tools/tools.png'),
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$OutDir,
    [ValidateRange(1, 32)]
    [int]$Zoom = 8,
    [ValidateRange(32, 256)]
    [int]$SlotSize = 64
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

foreach ($path in @($ProstheticsAtlasPath, $ToolsAtlasPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Atlas not found: $path" }
}

# The arm's colour (Items/diverarm.xml).
$tint = @(165, 215, 205)
# The icon candidates on the DLC atlas: the forearm sprite whole, and as worn (cut at the wrist).
$icons = @(
    @{ Label = 'icon 1: whole DLC forearm'; Rect = @(321, 99, 21, 73) },
    @{ Label = 'icon 2: forearm cut at the wrist'; Rect = @(321, 99, 21, 54) }
)
$iconEnlarge = 4
# The worn sprites, in forearm-atlas pixels.
$forearm = @{ Rect = @(321, 99, 21, 54); Origin = @(0.48, 0.54) }
$hand = @{ Rect = @(124, 49, 19, 24); Origin = @(0.4, 0.5) }
$forearmWorldScale = 0.605
$handScale = 0.6 / $forearmWorldScale
$handBelow = 18.4 / $forearmWorldScale
# The device placements: a crop of the handheld sonar sprite, its scale attribute (with the forearm's
# inheritscale and ignorelimbscale), its rotation attribute in degrees and its origin. None: no device.
$sonarRect = @(227, 163, 48, 24)
$placements = @(
    @{ Label = 'A'; Note = 'along the wrist'; Rect = $sonarRect; Scale = 0.4; Rotation = 90; Origin = @(1.12, 0.5) },
    @{ Label = 'B'; Note = 'across the wrist'; Rect = $sonarRect; Scale = 0.4; Rotation = 0; Origin = @(0.5, -0.7) },
    @{ Label = 'C'; Note = 'no device (fallback)'; Rect = $null; Scale = 0; Rotation = 0; Origin = @(0, 0) }
)

# A worn panel: forearm-atlas pixels from -22 to 22 across and -36 to 50 down, around the limb centre.
$panelLeft = -22; $panelTop = -36; $panelWidth = 44; $panelHeight = 86
$headerHeight = 64
$panelPixelsWide = $panelWidth * $Zoom
$canvasWidth = $panelPixelsWide * 2 * $placements.Count
$iconRowHeight = $headerHeight + $SlotSize * $iconEnlarge + 24
$canvasHeight = $iconRowHeight + $headerHeight + $panelHeight * $Zoom

function Add-PpSprite {
    <#
    .SYNOPSIS
    Draws one atlas sprite with its origin at a point, rotated about it (degrees, clockwise on screen).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Drawing.Graphics]$Graphics,
        [Parameter(Mandatory)][System.Drawing.Image]$Atlas,
        [Parameter(Mandatory)][double[]]$Rect,
        [Parameter(Mandatory)][double[]]$Origin,
        [double[]]$At = @(0, 0),
        [double]$Scale = 1.0,
        [double]$Rotation = 0.0,
        [Parameter(Mandatory)][System.Drawing.Imaging.ImageAttributes]$Attributes
    )
    $state = $Graphics.Save()
    try {
        $Graphics.TranslateTransform([single]$At[0], [single]$At[1])
        $Graphics.RotateTransform([single]$Rotation)
        $width = $Rect[2] * $Scale
        $height = $Rect[3] * $Scale
        $left = - $Origin[0] * $width
        $top = - $Origin[1] * $height
        $points = [System.Drawing.PointF[]]@(
            [System.Drawing.PointF]::new([single]$left, [single]$top),
            [System.Drawing.PointF]::new([single]($left + $width), [single]$top),
            [System.Drawing.PointF]::new([single]$left, [single]($top + $height))
        )
        $source = [System.Drawing.RectangleF]::new([single]$Rect[0], [single]$Rect[1], [single]$Rect[2], [single]$Rect[3])
        $Graphics.DrawImage($Atlas, $points, $source, [System.Drawing.GraphicsUnit]::Pixel, $Attributes)
    }
    finally { $Graphics.Restore($state) }
}

function Add-PpMarker {
    <#
    .SYNOPSIS
    Draws a cross at a point in panel pixels.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Drawing.Graphics]$Graphics,
        [Parameter(Mandatory)][double[]]$At
    )
    $pen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(220, 90, 220, 255), [single](1.5 / $Zoom))
    try {
        $r = [single](6.0 / $Zoom)
        $Graphics.DrawLine($pen, [single]($At[0] - $r), [single]$At[1], [single]($At[0] + $r), [single]$At[1])
        $Graphics.DrawLine($pen, [single]$At[0], [single]($At[1] - $r), [single]$At[0], [single]($At[1] + $r))
    }
    finally { $pen.Dispose() }
}

function New-PpSlotImage {
    <#
    .SYNOPSIS
    Returns a SlotSize-square bitmap with the icon drawn as the game draws an InventoryIcon in a slot.
    #>
    [CmdletBinding()]
    [OutputType([System.Drawing.Bitmap])]
    param(
        [Parameter(Mandatory)][System.Drawing.Image]$Atlas,
        [Parameter(Mandatory)][double[]]$Rect,
        [Parameter(Mandatory)][System.Drawing.Imaging.ImageAttributes]$Attributes
    )
    $slot = [System.Drawing.Bitmap]::new($SlotSize, $SlotSize, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [System.Drawing.Graphics]::FromImage($slot)
    $border = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 110, 112, 124), 1)
    try {
        $graphics.Clear([System.Drawing.Color]::FromArgb(255, 52, 56, 66))
        $graphics.DrawRectangle($border, 0, 0, $SlotSize - 1, $SlotSize - 1)
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::Bilinear
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
        $scale = [Math]::Min([Math]::Min(($SlotSize - 10) / $Rect[2], ($SlotSize - 10) / $Rect[3]), 2.0)
        Add-PpSprite -Graphics $graphics -Atlas $Atlas -Rect $Rect -Origin @(0.5, 0.5) -At @(($SlotSize / 2), ($SlotSize / 2)) -Scale $scale -Attributes $Attributes
    }
    finally { $border.Dispose(); $graphics.Dispose() }
    return $slot
}

$prosthetics = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $ProstheticsAtlasPath).ProviderPath)
$tools = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $ToolsAtlasPath).ProviderPath)
$canvas = [System.Drawing.Bitmap]::new($canvasWidth, $canvasHeight, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$graphics = [System.Drawing.Graphics]::FromImage($canvas)
$attributes = [System.Drawing.Imaging.ImageAttributes]::new()
$font = [System.Drawing.Font]::new('Consolas', [single]13, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$textBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 235, 235, 235))
$dividerPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 70, 72, 84), 2)
try {
    $graphics.Clear([System.Drawing.Color]::FromArgb(255, 28, 30, 36))
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
    $matrix = [System.Drawing.Imaging.ColorMatrix]::new()
    $matrix.Matrix00 = [single]($tint[0] / 255); $matrix.Matrix11 = [single]($tint[1] / 255); $matrix.Matrix22 = [single]($tint[2] / 255)
    $attributes.SetColorMatrix($matrix)

    # Top row: the icon candidates, each at slot size and enlarged.
    $x = 16
    foreach ($icon in $icons) {
        $scale = [Math]::Min([Math]::Min(($SlotSize - 10) / $icon.Rect[2], ($SlotSize - 10) / $icon.Rect[3]), 2.0)
        $header = "$($icon.Label)`nsourcerect $($icon.Rect -join ',')  slot $SlotSize px, icon scale $([Math]::Round($scale, 2))"
        $graphics.DrawString($header, $font, $textBrush, [single]$x, [single]8)
        $slot = New-PpSlotImage -Atlas $prosthetics -Rect $icon.Rect -Attributes $attributes
        try {
            $graphics.DrawImage($slot, [single]$x, [single]$headerHeight, [single]$SlotSize, [single]$SlotSize)
            $big = $SlotSize * $iconEnlarge
            $graphics.DrawImage($slot, [single]($x + $SlotSize + 16), [single]$headerHeight, [single]$big, [single]$big)
            $x += [Math]::Max($SlotSize + 16 + $big + 48, 480)
        }
        finally { $slot.Dispose() }
    }

    # Bottom row: the worn arm in sonar mode.
    $panel = 0
    foreach ($placement in $placements) {
        foreach ($facing in @('right', 'left')) {
            $x0 = $panel * $panelPixelsWide
            $y0 = $iconRowHeight
            if ($panel -gt 0) { $graphics.DrawLine($dividerPen, $x0, $y0, $x0, $canvasHeight) }
            $detail = if ($null -eq $placement.Rect) { 'tool sprite 1x1, nothing drawn' } else { "crop $($placement.Rect -join ',')  scale $($placement.Scale)`nrotation $($placement.Rotation)  origin $($placement.Origin -join ',')" }
            $header = "$($placement.Label) facing $facing  $($placement.Note)`n$detail"
            $graphics.DrawString($header, $font, $textBrush, [single]($x0 + 8), [single]($y0 + 6))

            $state = $graphics.Save()
            # Panel space: forearm-atlas pixels, limb centre at the origin, mirrored when facing left.
            $graphics.TranslateTransform([single]($x0 + (-$panelLeft) * $Zoom), [single]($y0 + $headerHeight + (-$panelTop) * $Zoom))
            $mirror = if ($facing -eq 'left') { -1 } else { 1 }
            $graphics.ScaleTransform([single]($Zoom * $mirror), [single]$Zoom)

            Add-PpSprite -Graphics $graphics -Atlas $prosthetics -Rect $forearm.Rect -Origin $forearm.Origin -Attributes $attributes
            if ($null -ne $placement.Rect) {
                Add-PpSprite -Graphics $graphics -Atlas $tools -Rect $placement.Rect -Origin $placement.Origin -Scale ($placement.Scale / 1.1) -Rotation (-$placement.Rotation) -Attributes $attributes
            }
            Add-PpSprite -Graphics $graphics -Atlas $prosthetics -Rect $hand.Rect -Origin $hand.Origin -At @(0, $handBelow) -Scale $handScale -Attributes $attributes
            Add-PpMarker -Graphics $graphics -At @(0, 0)
            Add-PpMarker -Graphics $graphics -At @(0, $handBelow)
            $graphics.Restore($state)
            $panel++
        }
    }

    $outPath = Join-Path -Path ([System.IO.Path]::GetFullPath($OutDir)) -ChildPath 'diver-sonar-render.png'
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outPath))
    $canvas.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "wrote $outPath ($canvasWidth x $canvasHeight)"
}
finally {
    $dividerPen.Dispose(); $textBrush.Dispose(); $font.Dispose(); $attributes.Dispose()
    $graphics.Dispose(); $canvas.Dispose(); $tools.Dispose(); $prosthetics.Dispose()
}
