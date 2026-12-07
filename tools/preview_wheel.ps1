<#
.SYNOPSIS
Draws offline previews of the tool wheel (Lua/armwheel.lua) from the game's own art.

.DESCRIPTION
Composes the wheel the way armwheel.lua draws it in game, from the same sprite files, source
rectangles, layout numbers and colours, read from the player's own Barotrauma install: the sonar
display's background, overlay and line sprite, the GUI's soft circular glow and hand slot icons, the
tools' real inventory icons (resolved through their item XML, variants included), the GUI style's
colours (Content/UI/style.xml) and its fonts (Exo2-Bold for SubHeadingFont and Exo2-SemiBold for
SmallFont, at their 1920x1080 sizes). It writes six PNGs: a 5-mode Medic Arm (hand, bone saw,
syringe gun, medicine pouch, flashlight, plus the light slice) and an 8-mode arm (hand and seven
vanilla tools, plus the light slice), each with a slice highlighted and idle (the cursor in the hub);
the 5-mode wheel with the pouch highlighted; and the Advanced Medic Arm (its five modes and the light
slice) with its long "Advanced Syringe Gun" highlighted.
Slices show icons only; the hub's text is fitted inside the hub by the same rule as the Lua's
AW.hub_text, measured with the same fonts. A development tool: it is
not part of the mod package, and no image it writes is committed.

The $Layout, $Art and $Alpha tables must match AW.LAYOUT, AW.ART and AW.ALPHA in
ProstheticArmsPlus/Lua/armwheel.lua; tests/test_medic_arm.py compares them.

Targets PowerShell 7 on Windows (System.Drawing).

.PARAMETER OutDir
The folder to write the PNGs to (created when missing).

.PARAMETER GameDir
The Barotrauma install folder. Defaults to $env:BAROTRAUMA_DIR, then the default Steam library path.

.EXAMPLE
pwsh -NoProfile -File tools/preview_wheel.ps1 -OutDir "$env:TEMP/wheel-preview"
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$OutDir,

    [ValidateNotNullOrEmpty()]
    [string]$GameDir = $(if ($env:BAROTRAUMA_DIR) { $env:BAROTRAUMA_DIR } else { 'D:/Steam Library/steamapps/common/Barotrauma' })
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

# The wheel's layout at GUI scale 1, in pixels from its centre. Must match AW.LAYOUT in armwheel.lua.
$Layout = [ordered]@{
    dim_radius = 190
    disc_radius = 150
    line_radius = 136
    slice_inner = 66
    slice_outer = 112
    icon_radius = 89
    icon_size = 40
    icon_share = 0.62
    hub_radius = 62
    pip_radius = 143
    pip_size = 12
    glow_share = 1.5
    divider_width = 3
    hub_inset = 4
    text_gap = 2
}
# The game's art. Must match AW.ART in armwheel.lua (file, source rectangle, origin, texture radius).
$Art = [ordered]@{
    disc = @{ file = 'Content/Items/Command/sonarBackground.png'; radius = 492 }
    ring = @{ file = 'Content/Items/Command/sonarOverlay.png'; radius = 429 }
    line = @{ file = 'Content/Items/Command/NavUI.png'; rect = @(181, 141, 109, 4); origin = @(0, 0.5) }
    glow = @{ file = 'Content/UI/UIAtlasGeneral.png'; rect = @(508, 898, 121, 120) }
    left_hand = @{ file = 'Content/UI/InventoryUIAtlas.png'; rect = @(634, 0, 128, 128) }
    right_hand = @{ file = 'Content/UI/InventoryUIAtlas.png'; rect = @(762, 0, 128, 128) }
    light = @{ file = 'Content/Items/InventoryIconAtlas.png'; rect = @(704, 320, 64, 64) }
    placeholder = @{ file = 'Content/UI/CommandUIAtlas.png'; rect = @(639, 926, 128, 80) }
}
# Opacity of each translucent piece. Must match AW.ALPHA in armwheel.lua.
$Alpha = [ordered]@{ dim = 0.55; glow = 0.45; divider = 0.85; band = 0.8; idle = 0.85; light_off = 0.45 }
# A sprite under this size is a placeholder (AW.MIN_ICON_SOURCE): the slice shows its name instead.
$MinIconSource = 4

$Canvas = 440
$ModDir = Join-Path $PSScriptRoot '../ProstheticArmsPlus'

function Get-WheelGamePath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $full = Join-Path $GameDir $Path
    if (-not (Test-Path -LiteralPath $full)) { throw "Game file not found: $full" }
    return (Resolve-Path -LiteralPath $full).Path
}

# Every item element by lower-case identifier: the vanilla Item files the game registers
# (Content/ContentPackages/Vanilla.xml) and the mod's own item files.
function Get-WheelItemIndex {
    [CmdletBinding()]
    param()
    $index = @{}
    $files = @()
    [xml]$vanilla = Get-Content -Raw -LiteralPath (Get-WheelGamePath -Path 'Content/ContentPackages/Vanilla.xml')
    foreach ($entry in $vanilla.DocumentElement.ChildNodes) {
        if ($entry.NodeType -eq 'Element' -and $entry.Name -eq 'Item') { $files += (Join-Path $GameDir $entry.GetAttribute('file')) }
    }
    $files += Get-ChildItem -LiteralPath (Join-Path $ModDir 'Items') -Filter '*.xml' | ForEach-Object { $_.FullName }
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath $file)) { continue }
        [xml]$doc = Get-Content -Raw -LiteralPath $file
        $roots = @($doc.DocumentElement)
        foreach ($root in $roots) {
            foreach ($node in $root.ChildNodes) {
                if ($node.NodeType -ne 'Element') { continue }
                $elements = @($node)
                if ($node.Name -eq 'Override') { $elements = @($node.ChildNodes | Where-Object { $_.NodeType -eq 'Element' }) }
                foreach ($element in $elements) {
                    $id = $element.GetAttribute('identifier')
                    if ($id) { $index[$id.ToLowerInvariant()] = $element }
                }
            }
        }
    }
    return $index
}

function Get-WheelChild {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Element, [Parameter(Mandatory)][string]$Name)
    foreach ($child in $Element.ChildNodes) {
        if ($child.NodeType -eq 'Element' -and $child.Name -ieq $Name) { return $child }
    }
    return $null
}

# A sprite element's texture and source rectangle (sourcerect, or sheetindex and sheetelementsize).
function Get-WheelSpriteSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Element)
    $texture = $Element.GetAttribute('texture')
    if (-not $texture -or $texture.StartsWith('%')) { return $null }
    $sheet = $Element.GetAttribute('sheetindex')
    if ($sheet) {
        $index = $sheet.Split(',') | ForEach-Object { [int]$_.Trim() }
        $size = $Element.GetAttribute('sheetelementsize').Split(',') | ForEach-Object { [int]$_.Trim() }
        $rect = @(($index[0] * $size[0]), ($index[1] * $size[1]), $size[0], $size[1])
    }
    else {
        $rect = $Element.GetAttribute('sourcerect').Split(',') | ForEach-Object { [int]$_.Trim() }
    }
    return @{ file = $texture; rect = @($rect) }
}

# An item's slice icon as the game resolves it: the InventoryIcon of the item or its nearest
# variant parent, else the Sprite the same way; $null when the result is a placeholder.
function Get-WheelIcon {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Index, [Parameter(Mandatory)][string]$Identifier)
    foreach ($member in @('InventoryIcon', 'Sprite')) {
        $id = $Identifier.ToLowerInvariant()
        $seen = @{}
        while ($id -and $Index.ContainsKey($id) -and -not $seen.ContainsKey($id)) {
            $seen[$id] = $true
            $item = $Index[$id]
            $child = Get-WheelChild -Element $item -Name $member
            if ($null -ne $child) {
                $source = Get-WheelSpriteSource -Element $child
                if ($null -ne $source) {
                    if ([Math]::Max($source.rect[2], $source.rect[3]) -lt $MinIconSource) { return $null }
                    return $source
                }
            }
            $id = $item.GetAttribute('variantof').ToLowerInvariant()
        }
    }
    return $null
}

# One colour of the GUI style as r, g, b, a.
function Get-WheelStyleColor {
    [CmdletBinding()]
    param([Parameter(Mandatory)][xml]$Style, [Parameter(Mandatory)][string]$Name)
    $node = $Style.DocumentElement.SelectSingleNode($Name)
    return @($node.GetAttribute('color').Split(',') | ForEach-Object { [int]$_.Trim() })
}

$script:images = @{}
function Get-WheelImage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$File)
    if (-not $script:images.ContainsKey($File)) {
        $script:images[$File] = [System.Drawing.Bitmap]::FromFile((Get-WheelGamePath -Path $File))
    }
    return $script:images[$File]
}

# Draws a source rectangle of an image so that its origin lands on (X, Y), scaled and rotated, tinted
# like the game's SpriteBatch tint (colour channels multiplied, alpha multiplied).
function Add-WheelSprite {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Graphics,
        [Parameter(Mandatory)][string]$File,
        [int[]]$Rect,
        [double]$X, [double]$Y,
        [double]$ScaleX, [double]$ScaleY,
        [double[]]$Origin = @(0.5, 0.5),
        [double]$Rotation = 0,
        [double[]]$Tint = @(255, 255, 255, 255)
    )
    $image = Get-WheelImage -File $File
    if ($null -eq $Rect -or $Rect.Count -ne 4) { $Rect = @(0, 0, $image.Width, $image.Height) }
    $matrix = [System.Drawing.Imaging.ColorMatrix]::new()
    $matrix.Matrix00 = [single]($Tint[0] / 255); $matrix.Matrix11 = [single]($Tint[1] / 255)
    $matrix.Matrix22 = [single]($Tint[2] / 255); $matrix.Matrix33 = [single]($Tint[3] / 255)
    $attributes = [System.Drawing.Imaging.ImageAttributes]::new()
    $attributes.SetColorMatrix($matrix)
    $state = $Graphics.Save()
    $Graphics.TranslateTransform([single]$X, [single]$Y)
    $Graphics.RotateTransform([single]($Rotation * 180 / [Math]::PI))
    $Graphics.ScaleTransform([single]$ScaleX, [single]$ScaleY)
    $target = [System.Drawing.Rectangle]::new([int](-$Origin[0] * $Rect[2]), [int](-$Origin[1] * $Rect[3]), $Rect[2], $Rect[3])
    $Graphics.DrawImage($image, $target, $Rect[0], $Rect[1], $Rect[2], $Rect[3], [System.Drawing.GraphicsUnit]::Pixel, $attributes)
    $Graphics.Restore($state)
    $attributes.Dispose()
}

# The size of a text in a font (typographic, as the game measures without padding).
function Get-WheelTextSize {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Graphics, [Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)]$Font)
    $format = [System.Drawing.StringFormat]::GenericTypographic
    $size = $Graphics.MeasureString($Text, $Font, [System.Drawing.PointF]::new(0, 0), $format)
    return @($size.Width, $size.Height)
}

# The width a text row spanning Y0..Y1 (offsets from the centre) may take inside a circle.
function Get-WheelChord {
    [CmdletBinding()]
    param([double]$Radius, [double]$Y0, [double]$Y1)
    $edge = [Math]::Max([Math]::Abs($Y0), [Math]::Abs($Y1))
    if ($edge -ge $Radius) { return 0 }
    return 2 * [Math]::Sqrt($Radius * $Radius - $edge * $edge)
}

# One line, then each split into two lines at a space, most even first (as line_options in the Lua).
function Get-WheelLineOption {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Label)
    $splits = @()
    for ($i = 0; $i -lt $Label.Length; $i++) {
        if ($Label[$i] -eq ' ') { $splits += , @($Label.Substring(0, $i), $Label.Substring($i + 1)) }
    }
    $sorted = @($splits | Sort-Object -Stable -Property { [Math]::Max($_[0].Length, $_[1].Length) })
    return @(, @($Label)) + $sorted
}

# Stacks the rows centred on the hub; $null when a row is wider than the hub at its height.
function Get-WheelStack {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Graphics, [Parameter(Mandatory)][object[]]$Rows, [double]$Radius)
    $total = 0
    for ($i = 0; $i -lt $Rows.Count; $i++) {
        $text = if ($Rows[$i].upper) { $Rows[$i].text.ToUpperInvariant() } else { $Rows[$i].text }
        $size = Get-WheelTextSize -Graphics $Graphics -Text $text -Font $Rows[$i].font
        $Rows[$i].w = $size[0]; $Rows[$i].h = $size[1]; $Rows[$i].drawn = $text
        $total += $size[1]
        if ($i -gt 0 -and $Rows[$i - 1].block -ne $Rows[$i].block) { $total += $Layout.text_gap }
    }
    $top = - $total / 2
    for ($i = 0; $i -lt $Rows.Count; $i++) {
        if ($i -gt 0 -and $Rows[$i - 1].block -ne $Rows[$i].block) { $top += $Layout.text_gap }
        $Rows[$i].y = $top
        if ($Rows[$i].w -gt (Get-WheelChord -Radius $Radius -Y0 $top -Y1 ($top + $Rows[$i].h))) { return $null }
        $top += $Rows[$i].h
    }
    return , $Rows
}

# The hub's rows for a name and a hint, by the Lua's AW.hub_text rule.
function Get-WheelHubRow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Graphics, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Hint, [Parameter(Mandatory)][hashtable]$View)
    $radius = $Layout.hub_radius - $Layout.hub_inset
    $styles = @(@{ font = $View.name_font; upper = $true }, @{ font = $View.hint_font; upper = $false })
    $hints = @(Get-WheelLineOption -Label $Hint) + , @()
    foreach ($hintLines in $hints) {
        foreach ($style in $styles) {
            foreach ($nameLines in (Get-WheelLineOption -Label $Name)) {
                $rows = @()
                foreach ($line in $nameLines) { $rows += @{ text = $line; font = $style.font; upper = $style.upper; block = 'name' } }
                foreach ($line in $hintLines) { $rows += @{ text = $line; font = $View.hint_font; upper = $false; block = 'hint' } }
                $fit = Get-WheelStack -Graphics $Graphics -Rows $rows -Radius $radius
                if ($null -ne $fit) { return , $fit }
            }
        }
    }
    $cut = $Name
    while ($cut.Length -gt 0) {
        $cut = $cut.Substring(0, $cut.Length - 1)
        $fit = Get-WheelStack -Graphics $Graphics -Rows @(@{ text = $cut + '...'; font = $View.hint_font; upper = $false; block = 'name' }) -Radius $radius
        if ($null -ne $fit) { return , $fit }
    }
    return , @()
}

function Get-WheelPoint {
    [CmdletBinding()]
    param([double]$X, [double]$Y, [double]$Radius, [double]$Angle)
    return @(($X + $Radius * [Math]::Sin($Angle)), ($Y - $Radius * [Math]::Cos($Angle)))
}

# Draws one wheel: $Entries is a list of @{ label; icon } (icon a source or $null), $Current the
# entry index of the current mode, $Highlighted the highlighted entry index or $null (cursor in the hub).
function Add-Wheel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Graphics,
        [Parameter(Mandatory)][object[]]$Entries,
        [int]$Current,
        $Highlighted,
        [Parameter(Mandatory)][hashtable]$View
    )
    $x = $Canvas / 2; $y = $Canvas / 2
    $n = $Entries.Count
    $step = 2 * [Math]::PI / $n
    $slot = [Math]::Min([Math]::Min($Layout.icon_size, $Layout.icon_share * $step * $Layout.icon_radius), 0.8 * ($Layout.slice_outer - $Layout.slice_inner))
    $glow = $Art.glow
    $glowSize = [Math]::Max($glow.rect[2], $glow.rect[3])
    $dim = 2 * $Layout.dim_radius / $glowSize
    Add-WheelSprite -Graphics $Graphics -File $glow.file -Rect $glow.rect -X $x -Y $y -ScaleX $dim -ScaleY $dim -Tint @(0, 0, 0, (255 * $Alpha.dim))
    $disc = $Art.disc
    $band = $Layout.disc_radius / $disc.radius
    Add-WheelSprite -Graphics $Graphics -File $disc.file -X $x -Y $y -ScaleX $band -ScaleY $band
    if ($null -ne $Highlighted) {
        $angle = ($Highlighted - 1) * $step
        $point = Get-WheelPoint -X $x -Y $y -Radius $Layout.icon_radius -Angle $angle
        $s = $Layout.glow_share * $slot / $glowSize
        $green = $View.green
        Add-WheelSprite -Graphics $Graphics -File $glow.file -Rect $glow.rect -X $point[0] -Y $point[1] -ScaleX $s -ScaleY $s -Tint @($green[0], $green[1], $green[2], ($green[3] * $Alpha.glow))
    }
    $ring = $Art.ring
    $r = $Layout.line_radius / $ring.radius
    Add-WheelSprite -Graphics $Graphics -File $ring.file -X $x -Y $y -ScaleX $r -ScaleY $r
    $line = $Art.line
    $text = $View.text
    for ($i = 1; $i -le $n; $i++) {
        $edge = ($i - 1) * $step + $step / 2
        $start = Get-WheelPoint -X $x -Y $y -Radius $Layout.slice_inner -Angle $edge
        $length = $Layout.slice_outer - $Layout.slice_inner
        Add-WheelSprite -Graphics $Graphics -File $line.file -Rect $line.rect -X $start[0] -Y $start[1] -ScaleX ($length / $line.rect[2]) -ScaleY ($Layout.divider_width / $line.rect[3]) -Origin $line.origin -Rotation ($edge - [Math]::PI / 2) -Tint @($text[0], $text[1], $text[2], ($text[3] * $Alpha.divider))
    }
    $hub = $Layout.hub_radius / $disc.radius
    Add-WheelSprite -Graphics $Graphics -File $disc.file -X $x -Y $y -ScaleX $hub -ScaleY $hub
    for ($i = 1; $i -le $n; $i++) {
        $entry = $Entries[$i - 1]
        $point = Get-WheelPoint -X $x -Y $y -Radius $Layout.icon_radius -Angle (($i - 1) * $step)
        $icon = $entry.icon
        if ($null -eq $icon) { $icon = $Art.placeholder }
        $s = $slot / [Math]::Max($icon.rect[2], $icon.rect[3])
        if ($entry.ContainsKey('light')) {
            $tint = if ($entry.on) { $View.green } else { @(255, 255, 255, (255 * $Alpha.light_off)) }
        }
        else {
            $tint = if ($i -eq $Highlighted) { @(255, 255, 255, 255) } else { @(255, 255, 255, (255 * $Alpha.idle)) }
        }
        Add-WheelSprite -Graphics $Graphics -File $icon.file -Rect $icon.rect -X $point[0] -Y $point[1] -ScaleX $s -ScaleY $s -Tint $tint
    }
    $pip = Get-WheelPoint -X $x -Y $y -Radius $Layout.pip_radius -Angle (($Current - 1) * $step)
    $p = $Layout.pip_size / $glowSize
    Add-WheelSprite -Graphics $Graphics -File $glow.file -Rect $glow.rect -X $pip[0] -Y $pip[1] -ScaleX $p -ScaleY $p -Tint $View.green
    if ($null -ne $Highlighted) {
        $name = $Entries[$Highlighted - 1].label; $nameColor = $View.green; $hint = 'release to select'
    }
    else {
        $name = 'Cancel'; $nameColor = $View.dim; $hint = 'release to keep mode'
    }
    $rows = Get-WheelHubRow -Graphics $Graphics -Name $name -Hint $hint -View $View
    $format = [System.Drawing.StringFormat]::GenericTypographic
    foreach ($row in $rows) {
        $c = if ($row.block -eq 'name') { $nameColor } else { $View.dim }
        $brush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb($c[3], $c[0], $c[1], $c[2]))
        $Graphics.DrawString($row.drawn, $row.font, $brush, [single]($x - $row.w / 2), [single]($y + $row.y), $format)
        $brush.Dispose()
    }
}

$index = Get-WheelItemIndex
[xml]$style = Get-Content -Raw -LiteralPath (Get-WheelGamePath -Path 'Content/UI/style.xml')
$fonts = [System.Drawing.Text.PrivateFontCollection]::new()
$fonts.AddFontFile((Get-WheelGamePath -Path 'Content/Fonts/Exo2-Bold.ttf'))
try {
    $fonts.AddFontFile((Get-WheelGamePath -Path 'Content/Fonts/Exo2-SemiBold.otf'))
}
catch {
    $failure = $Error[0]
    Write-Verbose "Exo2-SemiBold.otf did not load ($failure); SmallFont falls back to Exo2-Bold."
}
$bold = $fonts.Families | Where-Object { $_.Name -match 'Bold' -and $_.Name -notmatch 'Semi' } | Select-Object -First 1
if ($null -eq $bold) { $bold = $fonts.Families[0] }
$semi = $fonts.Families | Where-Object { $_.Name -match 'Semi' } | Select-Object -First 1
if ($null -eq $semi) { $semi = $bold }
$view = @{
    green = Get-WheelStyleColor -Style $style -Name 'Green'
    text = Get-WheelStyleColor -Style $style -Name 'TextColorNormal'
    dim = Get-WheelStyleColor -Style $style -Name 'TextColorDim'
    name_font = [System.Drawing.Font]::new($bold, 16, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    hint_font = [System.Drawing.Font]::new($semi, 12, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
}

$hand = @{ file = $Art.left_hand.file; rect = $Art.left_hand.rect }
$medic = @(
    @{ label = 'Hand'; icon = $hand }
    @{ label = 'Bone Saw'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_bonesaw' }
    @{ label = 'Syringe Gun'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_syringegun' }
    @{ label = 'Medicine Pouch'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_pouch' }
    @{ label = 'Flashlight'; icon = Get-WheelIcon -Index $index -Identifier 'armflashlight' }
    @{ label = 'Light: off'; icon = @{ file = $Art.light.file; rect = $Art.light.rect }; light = $true; on = $false }
)
$advanced = @(
    @{ label = 'Hand'; icon = $hand }
    @{ label = 'Bone Saw'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_bonesaw' }
    @{ label = 'Advanced Syringe Gun'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_advancedsyringegun' }
    @{ label = 'Medicine Pouch'; icon = Get-WheelIcon -Index $index -Identifier 'medicarm_pouch' }
    @{ label = 'Flashlight'; icon = Get-WheelIcon -Index $index -Identifier 'armflashlight' }
    @{ label = 'Light: off'; icon = @{ file = $Art.light.file; rect = $Art.light.rect }; light = $true; on = $false }
)
$big = @(@{ label = 'Hand'; icon = $hand })
foreach ($tool in @(
        @('screwdriver', 'Screwdriver'), @('wrench', 'Wrench'), @('weldingtool', 'Welding Tool'),
        @('plasmacutter', 'Plasma Cutter'), @('crowbar', 'Crowbar'), @('extinguisher', 'Fire Extinguisher'),
        @('flashlight', 'Flashlight'))) {
    $big += @{ label = $tool[1]; icon = Get-WheelIcon -Index $index -Identifier $tool[0] }
}
$big += @{ label = 'Light: off'; icon = @{ file = $Art.light.file; rect = $Art.light.rect }; light = $true; on = $false }

$out = [System.IO.Path]::GetFullPath($OutDir)
[void][System.IO.Directory]::CreateDirectory($out)
$jobs = @(
    @{ name = 'wheel-5-highlighted.png'; entries = $medic; current = 1; highlighted = 2 }
    @{ name = 'wheel-5-idle.png'; entries = $medic; current = 1; highlighted = $null }
    @{ name = 'wheel-8-highlighted.png'; entries = $big; current = 4; highlighted = 6 }
    @{ name = 'wheel-8-idle.png'; entries = $big; current = 4; highlighted = $null }
    @{ name = 'wheel-5-pouch.png'; entries = $medic; current = 1; highlighted = 4 }
    @{ name = 'wheel-5-long-name.png'; entries = $advanced; current = 1; highlighted = 3 }
)
try {
    foreach ($job in $jobs) {
        $bitmap = [System.Drawing.Bitmap]::new($Canvas, $Canvas, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
            # A stand-in for the game world behind the HUD: a dark steel gradient.
            $full = [System.Drawing.Rectangle]::new(0, 0, $Canvas, $Canvas)
            $backdrop = [System.Drawing.Drawing2D.LinearGradientBrush]::new($full, [System.Drawing.Color]::FromArgb(255, 58, 66, 70), [System.Drawing.Color]::FromArgb(255, 26, 30, 33), 90.0)
            $graphics.FillRectangle($backdrop, $full)
            $backdrop.Dispose()
            Add-Wheel -Graphics $graphics -Entries $job.entries -Current $job.current -Highlighted $job.highlighted -View $view
            $path = Join-Path $out $job.name
            if ($PSCmdlet.ShouldProcess($path, 'Write wheel preview')) {
                $bitmap.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
                Write-Output "wrote $path"
            }
        }
        finally {
            $graphics.Dispose(); $bitmap.Dispose()
        }
    }
}
finally {
    foreach ($image in $script:images.Values) { $image.Dispose() }
    $view.name_font.Dispose(); $view.hint_font.Dispose(); $fonts.Dispose()
}
