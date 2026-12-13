# OTP 트레이 아이콘 만들기: icons\otp.ico (16~256px) + 미리보기 PNG
param([string]$Preview)
Add-Type -AssemblyName System.Drawing
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path
New-Item -ItemType Directory -Force (Join-Path $Dir 'icons') | Out-Null

function New-RoundRect([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure(); $p
}

function Draw-Icon([int]$s) {
    $k = $s / 64.0
    $bmp = New-Object System.Drawing.Bitmap $s, $s
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    # 바탕: 둥근 사각형, 파랑→보라 그라데이션
    $bgRect = New-Object System.Drawing.RectangleF (1 * $k), (1 * $k), (62 * $k), (62 * $k)
    $bg = New-RoundRect $bgRect.X $bgRect.Y $bgRect.Width $bgRect.Height (15 * $k)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush $bgRect, ([System.Drawing.ColorTranslator]::FromHtml('#3B82F6')), ([System.Drawing.ColorTranslator]::FromHtml('#7C3AED')), 45.0
    $g.FillPath($grad, $bg)
    # 위쪽 은은한 하이라이트
    if ($s -ge 32) {
        $hl = New-Object System.Drawing.Drawing2D.LinearGradientBrush $bgRect, ([System.Drawing.Color]::FromArgb(60, 255, 255, 255)), ([System.Drawing.Color]::FromArgb(0, 255, 255, 255)), 90.0
        $g.FillPath($hl, $bg)
    }
    $white = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    # 자물쇠 고리
    $pw = [Math]::Max(1.8, 6.0 * $k)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), $pw
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawArc($pen, (21 * $k), (11 * $k), (22 * $k), (22 * $k), 180, 180)
    $g.DrawLine($pen, (21 * $k), (22 * $k), (21 * $k), (30 * $k))
    $g.DrawLine($pen, (43 * $k), (22 * $k), (43 * $k), (30 * $k))
    # 자물쇠 몸통
    $body = New-RoundRect (14 * $k) (28 * $k) (36 * $k) (26 * $k) (6 * $k)
    $g.FillPath($white, $body)
    # 몸통 안: 큰 크기에서는 OTP 점 3개, 작은 크기에서는 열쇠 구멍
    $ink = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#5B5BF0'))
    if ($s -ge 40) {
        foreach ($cx in 23, 32, 41) { $g.FillEllipse($ink, ($cx - 3.2) * $k, (41 - 3.2) * $k, 6.4 * $k, 6.4 * $k) }
    } elseif ($s -ge 20) {
        $g.FillEllipse($ink, (28.5 * $k), (35 * $k), (7 * $k), (7 * $k))
        $g.FillRectangle($ink, (30.5 * $k), (39 * $k), (3 * $k), (8 * $k))
    }
    $g.Dispose()
    $bmp
}

$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pngs = foreach ($s in $sizes) { $b = Draw-Icon $s; $ms = New-Object IO.MemoryStream; $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); , $ms.ToArray() }

# .ico 쓰기 (PNG 항목)
$out = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $d = $pngs[$i]
    $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s }))); $bw.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$d.Length); $bw.Write([uint32]$offset); $offset += $d.Length
}
foreach ($d in $pngs) { $bw.Write($d) }
$bw.Flush()
[IO.File]::WriteAllBytes((Join-Path $Dir 'icons\otp.ico'), $out.ToArray())
"saved icons\otp.ico ($($out.Length) bytes)"

if ($Preview) {
    # 미리보기: 어두운/밝은 바탕 위에 16, 20, 24, 32, 48, 128 크기
    $show = 16, 20, 24, 32, 48, 128
    $W = 40 + ($show | Measure-Object -Sum).Sum + 30 * $show.Count; $H = 2 * 160
    $pv = New-Object System.Drawing.Bitmap ([int]$W), ([int]$H)
    $g = [System.Drawing.Graphics]::FromImage($pv)
    $g.InterpolationMode = 'NearestNeighbor'
    $g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#202020'))), 0, 0, $W, 160)
    $g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#F3F3F3'))), 0, 160, $W, 160)
    foreach ($row in 0, 1) {
        $x = 20
        foreach ($s in $show) {
            $b = if ($s -eq 128) { Draw-Icon 128 } else { Draw-Icon $s }
            $g.DrawImage($b, $x, $row * 160 + (80 - $s / 2), $s, $s); $b.Dispose()
            $x += $s + 30
        }
    }
    $g.Dispose(); $pv.Save($Preview, [System.Drawing.Imaging.ImageFormat]::Png); "preview $Preview"
}
