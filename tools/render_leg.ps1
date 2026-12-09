<#
.SYNOPSIS
Renders the Cybernetic Descendant Scooter Leg as worn, for two or three placements of its motor sprite.

.DESCRIPTION
Draws, from the Home & Harbor atlas in the player's own Barotrauma install, the worn right leg of
scooterleg_descendant (ProstheticsPlus/Items/legs.xml) at -Zoom times its atlas size on a dark background:
the Descendant leg sprite (64,102,30,98, origin 0.4,0.6), the scooter motor sprite of each candidate
(a crop of the scooter leg strip 10,238,26,120 with its own origin) and the Descendant foot sprite. Each
candidate is drawn facing right and facing left, side by side, labelled A, B, C with its crop and origin.

The placement follows the game's maths (client Limb.cs CalculateDrawParameters, Sprite.cs RelativeOrigin):
a sprite's origin is a fraction of its source rectangle measured from the rectangle's top-left, and every
sprite of a limb is drawn with its origin on the limb's centre. The leg and motor sprites have the same
scale attributes (scale 1.1, inheritscale, ignorelimbscale), so they share one scale and are drawn here in
atlas pixels. Facing left, the game mirrors the origin's x and flips the sprite, which mirrors the whole
limb about its centre; that is what the left panel shows. The motor is drawn after the leg sprite, so in
front of it, as the game draws a limb's successive wearable sprites.
The foot is approximate: it sits on its own limb, placed here from the human ragdoll's RightAnkle joint
(Content/Characters/Human/Ragdolls/HumanDefaultRagdoll.xml, anchors times JointScale 0.5) in a standing
pose, at its own scale 0.5 (it does not inherit the limb scale). Markers: the limb centre (cross) and the
knee and ankle joints (rings). All sprites are tinted with the item's SpriteColor.

Targets PowerShell 7 (pwsh) on Windows (System.Drawing).

.PARAMETER AtlasPath
The DLC atlas Prosthetics.png. Defaults to the Home & Harbor folder under $env:BAROTRAUMA_DIR, else under
the default Steam library path.

.PARAMETER OutDir
The folder to write leg-render.png into. Created when missing.

.PARAMETER Zoom
Screen pixels per atlas pixel of the leg sprite.

.EXAMPLE
pwsh tools/render_leg.ps1 -OutDir ./render
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$AtlasPath = (Join-Path -Path $(if ($env:BAROTRAUMA_DIR) { $env:BAROTRAUMA_DIR } else { 'D:/Steam Library/steamapps/common/Barotrauma' }) -ChildPath 'DLC/Home & Harbor/Content/Items/Prosthetics/Prosthetics.png'),
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$OutDir,
    [ValidateRange(1, 32)]
    [int]$Zoom = 8
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

if (-not (Test-Path -LiteralPath $AtlasPath -PathType Leaf)) { throw "Atlas not found: $AtlasPath" }

# The item's SpriteColor (Items/legs.xml).
$tint = @(225, 205, 170)
# The Descendant leg and foot sprites (DLC Prosthetics.xml:99-100, origins and foot scale from the vanilla
# base prostheticbasicleg, Content/Items/Jobgear/prosthetics.xml:66-67).
$leg = @{ Rect = @(64, 102, 30, 98); Origin = @(0.4, 0.6) }
$foot = @{ Rect = @(66, 202, 52, 28); Origin = @(0.4, 0.4) }
# The leg sprite's scale on a human: 1.1 times the ragdoll's LimbScale 0.5 (ignorelimbscale drops only the
# limb's own scale, which is 1). The foot's: 0.5. In leg-atlas pixels the foot is 0.5 / 0.55 of its size.
$legScale = 1.1 * 0.5
$footScale = 0.5 / $legScale
# Joints on the leg limb in world pixels (y down), facing right: anchors times JointScale 0.5, sim y up.
$knee = @((-0.6147495 * 0.5), (-41.310158 * 0.5))
$ankle = @((0.5 * 0.5), (41.187973 * 0.5))
$footAnchor = @((-10.862407 * 0.5), (-6.005065 * 0.5))
# The foot limb's centre: the ankle minus the foot's own anchor (foot level with the ground).
$footCentre = @(($ankle[0] - $footAnchor[0]), ($ankle[1] - $footAnchor[1]))

# The motor sprite candidates: a crop of the scooter strip (10,238,26,120) and its origin.
$candidates = @(
    @{ Label = 'A'; Note = 'lower shin, over the shaft'; Rect = @(10, 302, 26, 56); Origin = @(0.35, 0.3) },
    @{ Label = 'B'; Note = 'behind the calf'; Rect = @(10, 302, 26, 56); Origin = @(0.92, 0.51) },
    @{ Label = 'C'; Note = 'motor body on the shin'; Rect = @(10, 310, 26, 40); Origin = @(0.42, 0.72) }
)

# A panel: leg-atlas pixels from -24 to 64 across and -12 to 136 down, around the leg rectangle's top-left.
$panelLeft = -24; $panelTop = -12; $panelWidth = 88; $panelHeight = 148
$headerHeight = 64
$panelPixelsWide = $panelWidth * $Zoom
$canvasWidth = $panelPixelsWide * 2 * $candidates.Count
$canvasHeight = $headerHeight + $panelHeight * $Zoom

function Add-PpSprite {
    <#
    .SYNOPSIS
    Draws one atlas sprite with its origin on the limb centre, in leg-atlas pixels.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Drawing.Graphics]$Graphics,
        [Parameter(Mandatory)][System.Drawing.Image]$Atlas,
        [Parameter(Mandatory)][double[]]$Rect,
        [Parameter(Mandatory)][double[]]$Origin,
        [double[]]$At = @(0, 0),
        [double]$Scale = 1.0,
        [Parameter(Mandatory)][System.Drawing.Imaging.ImageAttributes]$Attributes
    )
    $width = $Rect[2] * $Scale
    $height = $Rect[3] * $Scale
    $left = $At[0] - $Origin[0] * $width
    $top = $At[1] - $Origin[1] * $height
    $target = [System.Drawing.RectangleF]::new([single]$left, [single]$top, [single]$width, [single]$height)
    $points = [System.Drawing.PointF[]]@(
        [System.Drawing.PointF]::new($target.Left, $target.Top),
        [System.Drawing.PointF]::new($target.Right, $target.Top),
        [System.Drawing.PointF]::new($target.Left, $target.Bottom)
    )
    $source = [System.Drawing.RectangleF]::new([single]$Rect[0], [single]$Rect[1], [single]$Rect[2], [single]$Rect[3])
    $Graphics.DrawImage($Atlas, $points, $source, [System.Drawing.GraphicsUnit]::Pixel, $Attributes)
}

function Add-PpMarker {
    <#
    .SYNOPSIS
    Draws a cross (limb centre) or a ring (joint) at a point in leg-atlas pixels.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Drawing.Graphics]$Graphics,
        [Parameter(Mandatory)][double[]]$At,
        [switch]$Ring
    )
    $pen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(220, 90, 220, 255), [single](1.5 / $Zoom))
    try {
        $r = [single](3.0 / $Zoom * 2)
        if ($Ring) {
            $Graphics.DrawEllipse($pen, [single]($At[0] - $r), [single]($At[1] - $r), [single](2 * $r), [single](2 * $r))
        }
        else {
            $Graphics.DrawLine($pen, [single]($At[0] - $r), [single]$At[1], [single]($At[0] + $r), [single]$At[1])
            $Graphics.DrawLine($pen, [single]$At[0], [single]($At[1] - $r), [single]$At[0], [single]($At[1] + $r))
        }
    }
    finally { $pen.Dispose() }
}

$atlas = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $AtlasPath).ProviderPath)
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

    # The limb centre in leg-rectangle pixels (the leg sprite's origin).
    $centre = @(($leg.Origin[0] * $leg.Rect[2]), ($leg.Origin[1] * $leg.Rect[3]))
    $panel = 0
    foreach ($candidate in $candidates) {
        foreach ($facing in @('right', 'left')) {
            $x0 = $panel * $panelPixelsWide
            if ($panel -gt 0) { $graphics.DrawLine($dividerPen, $x0, 0, $x0, $canvasHeight) }
            $header = "$($candidate.Label) facing $facing  $($candidate.Note)`ncrop $($candidate.Rect -join ',')  origin $($candidate.Origin -join ',')`nfoot approximate"
            $graphics.DrawString($header, $font, $textBrush, [single]($x0 + 8), [single]6)

            $state = $graphics.Save()
            # Panel space: leg-atlas pixels with the limb centre at the origin, mirrored when facing left.
            $centreX = $x0 + ($centre[0] - $panelLeft) * $Zoom
            $centreY = $headerHeight + ($centre[1] - $panelTop) * $Zoom
            $graphics.TranslateTransform([single]$centreX, [single]$centreY)
            $mirror = if ($facing -eq 'left') { -1 } else { 1 }
            $graphics.ScaleTransform([single]($Zoom * $mirror), [single]$Zoom)

            $footAt = @(($footCentre[0] / $legScale), ($footCentre[1] / $legScale))
            Add-PpSprite -Graphics $graphics -Atlas $atlas -Rect $leg.Rect -Origin $leg.Origin -Attributes $attributes
            Add-PpSprite -Graphics $graphics -Atlas $atlas -Rect $candidate.Rect -Origin $candidate.Origin -Attributes $attributes
            Add-PpSprite -Graphics $graphics -Atlas $atlas -Rect $foot.Rect -Origin $foot.Origin -At $footAt -Scale $footScale -Attributes $attributes
            Add-PpMarker -Graphics $graphics -At @(0, 0)
            Add-PpMarker -Graphics $graphics -At @(($knee[0] / $legScale), ($knee[1] / $legScale)) -Ring
            Add-PpMarker -Graphics $graphics -At @(($ankle[0] / $legScale), ($ankle[1] / $legScale)) -Ring
            $graphics.Restore($state)
            $panel++
        }
    }

    $outPath = Join-Path -Path ([System.IO.Path]::GetFullPath($OutDir)) -ChildPath 'leg-render.png'
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outPath))
    $canvas.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "wrote $outPath ($canvasWidth x $canvasHeight)"
}
finally {
    $dividerPen.Dispose(); $textBrush.Dispose(); $font.Dispose(); $attributes.Dispose()
    $graphics.Dispose(); $canvas.Dispose(); $atlas.Dispose()
}
