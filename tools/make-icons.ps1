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
foreach ($name in 'green', 'yellow', 'red', 'gray') {
    New-Icon -File "iconHeadset-$name.png" -Kind 'headset' -Accent $colors[$name]
    New-Icon -File "iconMouse-$name.png"   -Kind 'mouse'   -Accent $colors[$name]
}

# Variante "top" (texto arriba): pila pegada al titulo y glifo algo mas pequeno y subido.
foreach ($name in 'green', 'yellow', 'red', 'gray') {
    New-Icon -File "iconHeadset-$name-top.png" -Kind 'headset' -Accent $colors[$name] -GlyphScale 0.88 -GlyphDy 26 -BarY 28 -BarH 14
    New-Icon -File "iconMouse-$name-top.png"   -Kind 'mouse'   -Accent $colors[$name] -GlyphScale 0.88 -GlyphDy 26 -BarY 28 -BarH 14
}

New-Icon -File 'icon.png' -Kind 'battery' -Accent '#35d07f' -LevelFrac 1.0 -Size 96
Write-Host "Iconos generados en $static" -ForegroundColor Green
