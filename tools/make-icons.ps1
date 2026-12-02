# Genera los iconos PNG del plugin con System.Drawing.
# Uso: powershell -NoProfile -ExecutionPolicy Bypass -File tools\make-icons.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path $PSScriptRoot
$static = Join-Path $root 'static'
New-Item -ItemType Directory -Force -Path $static | Out-Null

function New-RoundedRectPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

# Icono monocromo (blanco sobre transparente) para el manifest: plugin,
# categoria y lista de acciones. Se dibuja en un lienzo de diseno de 144x144
# escalado al tamano pedido.
function New-MonoIcon {
    param([string]$File, [string]$Kind, [int]$Size, [double]$Fill = 0.8)

    $bmp = New-Object System.Drawing.Bitmap $Size, $Size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)

    $white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $scale = ($Size / 144.0) * $Fill
    $off = ($Size - (144 * $scale)) / 2.0
    $g.TranslateTransform([single]$off, [single]$off)
    $g.ScaleTransform([single]$scale, [single]$scale)

    if ($Kind -eq 'headset') {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 13
        $g.DrawArc($pen, 46, 22, 52, 64, 180, 180)
        $g.FillPath($white, (New-RoundedRectPath 36 56 24 44 10))
        $g.FillPath($white, (New-RoundedRectPath 84 56 24 44 10))
    }
    elseif ($Kind -eq 'mouse') {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 8
        $g.DrawPath($pen, (New-RoundedRectPath 56 26 32 70 16))
        $g.FillPath($white, (New-RoundedRectPath 68 40 8 24 4))
    }
    elseif ($Kind -eq 'battery') {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 10
        $g.DrawPath($pen, (New-RoundedRectPath 30 52 84 40 12))
        $g.FillPath($white, (New-RoundedRectPath 38 60 68 24 8))
        $g.FillRectangle($white, 116, 64, 8, 16)
    }

    $g.Dispose()
    $bmp.Save((Join-Path $static $File), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  $File"
}

function New-Icon {
    param(
        [string]$File, [string]$Kind, [string]$Accent, [double]$LevelFrac = 1.0, [int]$Size = 144,
        [int]$GlyphDy = 0, [double]$GlyphScale = 1.0, [int]$BarY = 112, [int]$BarH = 16
    )
    $bmp = New-Object System.Drawing.Bitmap $Size, $Size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)

    $bg = [System.Drawing.Color]::FromArgb(255, 27, 31, 36)
    $white = [System.Drawing.Color]::FromArgb(255, 232, 234, 237)
    $dim = [System.Drawing.Color]::FromArgb(255, 154, 164, 178)
    $border = [System.Drawing.Color]::FromArgb(200, 232, 234, 237)

    $s = $Size
    $bgPath = New-RoundedRectPath 0 0 $s $s ($s * 0.14)
    $g.FillPath((New-Object System.Drawing.SolidBrush $bg), $bgPath)
    $g.Dispose()

    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    # Escala el glifo alrededor del centro y luego lo desplaza en vertical.
    if ($GlyphScale -ne 1.0) {
        $c = $Size / 2.0
        $g.TranslateTransform($c, $c)
        $g.ScaleTransform($GlyphScale, $GlyphScale)
        $g.TranslateTransform(-$c, -$c)
    }
    $g.TranslateTransform(0, $GlyphDy)
    $accentBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($Accent))
    $whiteBrush = New-Object System.Drawing.SolidBrush $white
    $dimBrush = New-Object System.Drawing.SolidBrush $dim

    $k = $s / 144.0

    if ($Kind -eq 'headset') {
        # diadema
        $pen = New-Object System.Drawing.Pen ($white), (13 * $k)
        $g.DrawArc($pen, (46 * $k), (22 * $k), (52 * $k), (64 * $k), 180, 180)
        # copas
        $c1 = New-RoundedRectPath (36 * $k) (56 * $k) (24 * $k) (44 * $k) (10 * $k)
        $c2 = New-RoundedRectPath (84 * $k) (56 * $k) (24 * $k) (44 * $k) (10 * $k)
        $g.FillPath($whiteBrush, $c1)
        $g.FillPath($whiteBrush, $c2)
    }
    elseif ($Kind -eq 'mouse') {
        # cuerpo
        $body = New-RoundedRectPath (56 * $k) (26 * $k) (32 * $k) (70 * $k) (16 * $k)
        $g.FillPath($whiteBrush, $body)
        # rueda
        $wheel = New-RoundedRectPath (68 * $k) (40 * $k) (8 * $k) (24 * $k) (4 * $k)
        $g.FillPath($accentBrush, $wheel)
    }
    elseif ($Kind -eq 'battery') {
        # solo pila
    }

    # La pila se dibuja en coordenadas absolutas: deshace el desplazamiento del glifo.
    $g.ResetTransform()

    # pila inferior
    $fx = 36 * $k; $fy = $BarY * $k; $fw = 72 * $k; $fh = $BarH * $k
    $outline = New-RoundedRectPath $fx $fy $fw $fh ($fh / 2)
    $pen2 = New-Object System.Drawing.Pen ($border), (3 * $k)
    $g.DrawPath($pen2, $outline)
    $inner = [Math]::Max(3 * $k, $fh / 5)
    if ($LevelFrac -gt 0.03) {
        $fill = New-RoundedRectPath ($fx + $inner) ($fy + $inner) ([Math]::Max($inner, ($fw - 2 * $inner) * $LevelFrac)) ($fh - 2 * $inner) (($fh - 2 * $inner) / 2)
        $g.FillPath($accentBrush, $fill)
    }

    $g.Dispose()
    $bmp.Save((Join-Path $static $File), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "  $File"
}

$colors = @{ green = '#35d07f'; yellow = '#f0c21a'; red = '#ff4b4b'; gray = '#9aa4b2' }

# Variante por defecto (texto abajo): glifo arriba y pila en la base.
# El gris (sin datos / apagado) lleva la pila vacia: no debe parecer llena.
foreach ($name in 'green', 'yellow', 'red', 'gray') {
    $frac = if ($name -eq 'gray') { 0.0 } else { 1.0 }
    New-Icon -File "iconHeadset-$name.png" -Kind 'headset' -Accent $colors[$name] -LevelFrac $frac
    New-Icon -File "iconMouse-$name.png"   -Kind 'mouse'   -Accent $colors[$name] -LevelFrac $frac
}

# Variante "top" (texto arriba): pila pegada al titulo y glifo algo mas pequeno y subido.
foreach ($name in 'green', 'yellow', 'red', 'gray') {
    $frac = if ($name -eq 'gray') { 0.0 } else { 1.0 }
    New-Icon -File "iconHeadset-$name-top.png" -Kind 'headset' -Accent $colors[$name] -LevelFrac $frac -GlyphScale 0.88 -GlyphDy 26 -BarY 28 -BarH 14
    New-Icon -File "iconMouse-$name-top.png"   -Kind 'mouse'   -Accent $colors[$name] -LevelFrac $frac -GlyphScale 0.88 -GlyphDy 26 -BarY 28 -BarH 14
}

# Iconos monocromos del manifest (se referencian sin extension en manifest.json):
# plugin 256/512, categoria 28/56 (@2x) y lista de acciones 20/40 (@2x).
New-MonoIcon -File 'icon.png'                 -Kind 'battery' -Size 256 -Fill 0.8
New-MonoIcon -File 'icon@2x.png'              -Kind 'battery' -Size 512 -Fill 0.8
New-MonoIcon -File 'categoryIcon.png'         -Kind 'battery' -Size 28  -Fill 0.85
New-MonoIcon -File 'categoryIcon@2x.png'      -Kind 'battery' -Size 56  -Fill 0.85
New-MonoIcon -File 'iconHeadsetAction.png'    -Kind 'headset' -Size 20  -Fill 0.92
New-MonoIcon -File 'iconHeadsetAction@2x.png' -Kind 'headset' -Size 40  -Fill 0.92
New-MonoIcon -File 'iconMouseAction.png'      -Kind 'mouse'   -Size 20  -Fill 0.92
New-MonoIcon -File 'iconMouseAction@2x.png'   -Kind 'mouse'   -Size 40  -Fill 0.92

Write-Host "Iconos generados en $static" -ForegroundColor Green
