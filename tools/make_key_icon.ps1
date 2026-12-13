# 트레이용 흰색 열쇠 아이콘 (배경 없음): icons\otp_tray.ico + 미리보기
param([string]$Preview)
Add-Type -AssemblyName System.Drawing
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Draw-Key([int]$s, [System.Drawing.Color]$col) {
    $k = $s / 64.0
    $bmp = New-Object System.Drawing.Bitmap $s, $s
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    $br = New-Object System.Drawing.SolidBrush $col
    # 열쇠를 45도 기울여 그린다 (머리 왼쪽 위, 날 오른쪽 아래)
    $g.TranslateTransform(32 * $k, 32 * $k); $g.RotateTransform(45); $g.ScaleTransform(1.18, 1.18); $g.TranslateTransform(-32 * $k, -32 * $k)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.FillMode = 'Winding'
    # 머리 (둥근 고리)
    $path.AddEllipse((4 * $k), (18 * $k), (28 * $k), (28 * $k))
    # 자루
    $path.AddRectangle((New-Object System.Drawing.RectangleF (28 * $k), (26.5 * $k), (32 * $k), (11 * $k)))
    # 톱니 2개
    $path.AddRectangle((New-Object System.Drawing.RectangleF (44 * $k), (36 * $k), (7 * $k), (9 * $k)))
    $path.AddRectangle((New-Object System.Drawing.RectangleF (53 * $k), (36 * $k), (7 * $k), (12 * $k)))
    $g.FillPath($br, $path)
    # 머리 구멍 (투명하게 뚫기)
    $g.CompositingMode = 'SourceCopy'
    $hole = [Math]::Max(3.5, 10 * $k * 1.18)
    $g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::Transparent)), (18 * $k - $hole / 2), (32 * $k - $hole / 2), $hole, $hole)
    $g.Dispose()
    $bmp
}

$white = [System.Drawing.Color]::FromArgb(255, 255, 255, 255)
$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pngs = foreach ($s in $sizes) { $b = Draw-Key $s $white; $ms = New-Object IO.MemoryStream; $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); , $ms.ToArray() }
$out = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $d = $pngs[$i]; $sz = if ($s -ge 256) { 0 } else { $s }
    $bw.Write([byte]$sz); $bw.Write([byte]$sz); $bw.Write([byte]0); $bw.Write([byte]0); $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$d.Length); $bw.Write([uint32]$offset); $offset += $d.Length
}
foreach ($d in $pngs) { $bw.Write($d) }; $bw.Flush()
[IO.File]::WriteAllBytes((Join-Path $Dir 'icons\otp_tray.ico'), $out.ToArray())
"saved icons\otp_tray.ico"

if ($Preview) {
    $show = 16, 20, 24, 32, 64
    $pv = New-Object System.Drawing.Bitmap 300, 90
    $g = [System.Drawing.Graphics]::FromImage($pv)
    $g.Clear([System.Drawing.ColorTranslator]::FromHtml('#1F1F1F'))
    $x = 14
    foreach ($s in $show) { $b = Draw-Key $s $white; $g.DrawImage($b, $x, (45 - $s / 2), $s, $s); $b.Dispose(); $x += $s + 22 }
    $g.Dispose(); $pv.Save($Preview, [System.Drawing.Imaging.ImageFormat]::Png); "preview $Preview"
}
