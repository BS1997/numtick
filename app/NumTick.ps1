# NumTick — OTP 번호 트레이 앱 (폴더명 OtpTray)
# 작업 표시줄 트레이에 상주하며, 아이콘을 누르면 등록한 계정들의 현재 OTP(TOTP) 번호를 보여준다.
# - 번호를 누르면 클립보드에 복사 (30초 뒤 클립보드에 그 번호가 그대로 있으면 지움)
# - 계정 여러 개 등록: 설정키(Base32), otpauth:// 주소, QR 이미지(파일·캡처 붙여넣기·끌어다 놓기, ZXing.Net)
# - 비밀키는 Windows DPAPI로 암호화해 저장 → 이 PC의 이 Windows 사용자만 풀 수 있음
#   -SelfTest : RFC 6238 표준 테스트 값으로 OTP 계산이 맞는지 확인하고 끝냄
param([switch]$SelfTest, [string]$LayoutShot, [string]$PopupShot, [string]$DataPath)   # -LayoutShot <png> : 추가 창 모양을 그림으로 저장하고 끝냄 (테스트용)

$ErrorActionPreference = 'Continue'
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$DataFile = if ($DataPath) { $DataPath } else { Join-Path $Dir 'accounts.json' }   # -DataPath: 테스트용 다른 계정 파일

# ---------------- OTP 계산 ----------------
function ConvertFrom-Base32([string]$s) {
    $s = ($s -replace '[\s=-]', '').ToUpperInvariant()
    if (-not $s) { throw '비밀키가 비어 있어요.' }
    $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
    $bytes = New-Object System.Collections.Generic.List[byte]
    $buffer = 0; $bits = 0
    foreach ($ch in $s.ToCharArray()) {
        $v = $alphabet.IndexOf($ch)
        if ($v -lt 0) { throw "비밀키에 쓸 수 없는 글자가 있어요: '$ch' (A~Z, 2~7만 가능)" }
        $buffer = (($buffer -shl 5) -bor $v) -band 0xFFFF
        $bits += 5
        if ($bits -ge 8) { $bits -= 8; $bytes.Add([byte](($buffer -shr $bits) -band 0xFF)) }
    }
    if ($bytes.Count -eq 0) { throw '비밀키가 너무 짧아요.' }
    , $bytes.ToArray()
}

function Get-Totp([byte[]]$Key, [int]$Digits = 6, [int]$Period = 30, [string]$Algo = 'SHA1', [long]$Unix = -1) {
    if ($Unix -lt 0) { $Unix = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
    $counter = [long][math]::Floor($Unix / $Period)
    $cb = [BitConverter]::GetBytes($counter)
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($cb) }
    $h = switch ($Algo.ToUpperInvariant()) {
        'SHA256' { New-Object System.Security.Cryptography.HMACSHA256 (, $Key) }
        'SHA512' { New-Object System.Security.Cryptography.HMACSHA512 (, $Key) }
        default  { New-Object System.Security.Cryptography.HMACSHA1 (, $Key) }
    }
    $hash = $h.ComputeHash($cb); $h.Dispose()
    $o = $hash[$hash.Length - 1] -band 0x0F
    [long]$bin = ([long]($hash[$o] -band 0x7F) -shl 24) -bor ([long]$hash[$o + 1] -shl 16) -bor ([long]$hash[$o + 2] -shl 8) -bor [long]$hash[$o + 3]
    ($bin % [long][math]::Pow(10, $Digits)).ToString().PadLeft($Digits, '0')
}

if ($SelfTest) {
    $k1 = [Text.Encoding]::ASCII.GetBytes('12345678901234567890')
    $k256 = [Text.Encoding]::ASCII.GetBytes('12345678901234567890123456789012')
    $k512 = [Text.Encoding]::ASCII.GetBytes('1234567890123456789012345678901234567890123456789012345678901234')
    $cases = @(
        @($k1, 'SHA1', 59, '94287082'), @($k1, 'SHA1', 1111111109, '07081804'), @($k1, 'SHA1', 1234567890, '89005924'),
        @($k1, 'SHA1', 20000000000, '65353130'), @($k256, 'SHA256', 59, '46119246'), @($k256, 'SHA256', 1234567890, '91819424'),
        @($k512, 'SHA512', 59, '90693936'), @($k512, 'SHA512', 1234567890, '93441116'))
    $fail = 0
    foreach ($c in $cases) {
        $got = Get-Totp -Key $c[0] -Digits 8 -Period 30 -Algo $c[1] -Unix $c[2]
        $ok = $got -eq $c[3]; if (-not $ok) { $fail++ }
        '{0,-6} T={1,-12} 기대 {2}  계산 {3}  {4}' -f $c[1], $c[2], $c[3], $got, $(if ($ok) { 'OK' } else { '틀림' })
    }
    # Base32 확인: '12345678901234567890' = GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ
    $b = ConvertFrom-Base32 'GEZD GNBV GY3T QOJQ GEZD GNBV GY3T QOJQ'
    'Base32 디코딩: ' + $(if ([Text.Encoding]::ASCII.GetString($b) -eq '12345678901234567890') { 'OK' } else { $fail++; '틀림' })
    "실패 $fail 건"
    return
}

# ---------------- 계정 저장 (DPAPI 암호화) ----------------
function Protect-Text([string]$plain) { ConvertFrom-SecureString (ConvertTo-SecureString $plain -AsPlainText -Force) }
function Unprotect-Text([string]$enc) {
    $ss = ConvertTo-SecureString $enc
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}

$script:Accounts = New-Object System.Collections.ArrayList   # 각 항목: Name, Enc, Key(byte[]), Digits, Period, Algo

function Load-Accounts {
    $script:Accounts.Clear()
    if (-not (Test-Path $DataFile)) { return }
    try {
        foreach ($a in (Get-Content $DataFile -Raw -Encoding UTF8 | ConvertFrom-Json)) {
            try {
                $key = ConvertFrom-Base32 (Unprotect-Text $a.secret)
                [void]$script:Accounts.Add([pscustomobject]@{ Name = $a.name; Enc = $a.secret; Key = $key
                        Digits = [int]$a.digits; Period = [int]$a.period; Algo = [string]$a.algo })
            } catch {
                [void]$script:Accounts.Add([pscustomobject]@{ Name = "$($a.name) (복호화 실패)"; Enc = $a.secret; Key = $null
                        Digits = [int]$a.digits; Period = [int]$a.period; Algo = [string]$a.algo })
            }
        }
    } catch {}
}

function Save-Accounts {
    $list = @($script:Accounts | ForEach-Object { [ordered]@{ name = $_.Name; secret = $_.Enc; digits = $_.Digits; period = $_.Period; algo = $_.Algo } })
    $json = if ($list.Count -eq 0) { '[]' } elseif ($list.Count -eq 1) { '[' + ($list[0] | ConvertTo-Json) + ']' } else { $list | ConvertTo-Json }
    [IO.File]::WriteAllText($DataFile, $json, (New-Object Text.UTF8Encoding($false)))
}

function Parse-OtpInput([string]$text) {
    # otpauth://totp/Issuer:account?secret=...&issuer=...&digits=6&period=30&algorithm=SHA1  또는 Base32 비밀키
    $text = $text.Trim()
    $r = @{ Secret = $text; Name = $null; Digits = $null; Period = $null; Algo = $null }
    if ($text -match '^otpauth://') {
        $u = [Uri]$text
        if ($u.Host -ne 'totp') { throw '시간 기반(totp) OTP만 지원해요.' }
        $q = @{}
        foreach ($pair in $u.Query.TrimStart('?').Split('&')) {
            if (-not $pair) { continue }
            $kv = $pair.Split('=', 2)
            $q[[Uri]::UnescapeDataString($kv[0]).ToLowerInvariant()] = if ($kv.Count -gt 1) { [Uri]::UnescapeDataString($kv[1].Replace('+', ' ')) } else { '' }
        }
        if (-not $q['secret']) { throw 'otpauth 주소에 secret 값이 없어요.' }
        $r.Secret = $q['secret']
        $label = [Uri]::UnescapeDataString($u.AbsolutePath.TrimStart('/'))
        $r.Name = if ($q['issuer'] -and $label -notlike "$($q['issuer'])*") { "$($q['issuer']) ($label)" } elseif ($label) { $label } else { $q['issuer'] }
        if ($q['digits']) { $r.Digits = [int]$q['digits'] }
        if ($q['period']) { $r.Period = [int]$q['period'] }
        if ($q['algorithm']) { $r.Algo = $q['algorithm'].ToUpperInvariant() }
    }
    $r
}

if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Force $Dir | Out-Null }

# ---------------- 화면 ----------------
$mutex = New-Object System.Threading.Mutex($false, 'Local\OtpTray')
if (-not $mutex.WaitOne(0)) { return }   # 이미 실행 중

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
[System.Windows.Forms.Application]::EnableVisualStyles()

$C = @{
    Bg     = [System.Drawing.ColorTranslator]::FromHtml('#1E2230')
    Row    = [System.Drawing.ColorTranslator]::FromHtml('#272C3C')
    RowHov = [System.Drawing.ColorTranslator]::FromHtml('#323849')
    Text   = [System.Drawing.ColorTranslator]::FromHtml('#F2F4F8')
    Sub    = [System.Drawing.ColorTranslator]::FromHtml('#9AA3B5')
    Accent = [System.Drawing.ColorTranslator]::FromHtml('#4C8DFF')
    Warn   = [System.Drawing.ColorTranslator]::FromHtml('#FF6B6B')
    Track  = [System.Drawing.ColorTranslator]::FromHtml('#3A4054')
}

function New-TrayIcon {
    $n = 64
    $bmp = New-Object System.Drawing.Bitmap $n, $n
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $C.Accent), 1, 1, 62, 62)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 6
    $g.DrawArc($pen, 21, 12, 22, 24, 180, 180)                       # 자물쇠 고리
    $g.DrawLine($pen, 21, 24, 21, 30); $g.DrawLine($pen, 43, 24, 43, 30)
    $g.FillRectangle([System.Drawing.Brushes]::White, 15, 29, 34, 23) # 자물쇠 몸통
    $g.FillEllipse((New-Object System.Drawing.SolidBrush $C.Accent), 28, 35, 8, 8)
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $C.Accent), 30, 40, 4, 7)
    $g.Dispose()
    [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

function Format-Code([string]$code) {
    if ($code.Length -eq 6) { $code.Substring(0, 3) + ' ' + $code.Substring(3) }
    elseif ($code.Length -eq 8) { $code.Substring(0, 4) + ' ' + $code.Substring(4) }
    else { $code }
}

$tray = New-Object System.Windows.Forms.NotifyIcon
$IconFile = Join-Path $Dir 'icons\otp.ico'   # make_icon.ps1로 만든 아이콘. 없으면 직접 그린 아이콘
$TrayIconFile = Join-Path $Dir 'icons\otp_tray.ico'   # 트레이용 흰색 열쇠 (make_key_icon.ps1)
if (Test-Path $TrayIconFile) { $IconFileForTray = $TrayIconFile } else { $IconFileForTray = $IconFile }
$tray.Icon = if (Test-Path $IconFileForTray) {
    try { New-Object System.Drawing.Icon $IconFileForTray, ([System.Windows.Forms.SystemInformation]::SmallIconSize) } catch { New-TrayIcon }
} else { New-TrayIcon }
$script:AppIcon = if (Test-Path $IconFile) { try { New-Object System.Drawing.Icon $IconFile, 32, 32 } catch { $tray.Icon } } else { $tray.Icon }
$tray.Text = 'NumTick (누르면 OTP 번호 보기)'
$tray.Visible = $true

# --- 번호 팝업 ---
$popup = New-Object System.Windows.Forms.Form
$popup.FormBorderStyle = 'None'; $popup.ShowInTaskbar = $false; $popup.TopMost = $true
$popup.StartPosition = 'Manual'; $popup.BackColor = $C.Bg; $popup.Width = 290
$popup.KeyPreview = $true
$popup.Font = New-Object System.Drawing.Font('맑은 고딕', 9)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'; $header.Height = 40; $header.BackColor = $C.Bg
$title = New-Object System.Windows.Forms.Label
$title.Text = 'NumTick'; $title.ForeColor = $C.Text; $title.Font = New-Object System.Drawing.Font('맑은 고딕', 11, [System.Drawing.FontStyle]::Bold)
$title.AutoSize = $true; $title.Location = New-Object System.Drawing.Point(14, 10)
$btnAdd = New-Object System.Windows.Forms.Label
$btnAdd.Text = '+ 추가'; $btnAdd.ForeColor = $C.Accent; $btnAdd.Cursor = 'Hand'; $btnAdd.AutoSize = $true
$btnAdd.Font = New-Object System.Drawing.Font('맑은 고딕', 9.5, [System.Drawing.FontStyle]::Bold)
$btnAdd.Location = New-Object System.Drawing.Point(226, 12)
$header.Controls.AddRange(@($title, $btnAdd))

$list = New-Object System.Windows.Forms.FlowLayoutPanel
$list.Dock = 'Fill'; $list.FlowDirection = 'TopDown'; $list.WrapContents = $false; $list.AutoScroll = $true
$list.BackColor = $C.Bg; $list.Padding = New-Object System.Windows.Forms.Padding(10, 0, 10, 10)

$footer = New-Object System.Windows.Forms.Label
$footer.Dock = 'Bottom'; $footer.Height = 26; $footer.ForeColor = $C.Sub; $footer.TextAlign = 'MiddleCenter'
$footer.Text = '번호를 누르면 복사돼요'
$popup.Controls.Add($list); $popup.Controls.Add($header); $popup.Controls.Add($footer)

$script:Rows = @()
$script:HiddenAt = [datetime]::MinValue
$script:ClipCode = $null; $script:ClipAt = [datetime]::MinValue

function Copy-Code($acc) {
    if (-not $acc.Key) { return }
    $code = Get-Totp -Key $acc.Key -Digits $acc.Digits -Period $acc.Period -Algo $acc.Algo
    try { [System.Windows.Forms.Clipboard]::SetText($code) } catch { return }
    $script:ClipCode = $code; $script:ClipAt = Get-Date
    $footer.Text = "$($acc.Name) 번호를 복사했어요"; $footer.ForeColor = $C.Accent
    $popup.Hide()
}

function Build-Rows {
    $list.SuspendLayout()
    $list.Controls.Clear(); $script:Rows = @()
    $w = $popup.ClientSize.Width - 20 - [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth
    if ($script:Accounts.Count -eq 0) {
        $empty = New-Object System.Windows.Forms.Label
        $empty.Text = "등록된 계정이 없어요.`n오른쪽 위 '+ 추가'를 눌러 등록하세요."
        $empty.ForeColor = $C.Sub; $empty.Width = $w; $empty.Height = 60; $empty.TextAlign = 'MiddleCenter'
        $list.Controls.Add($empty)
    }
    foreach ($acc in $script:Accounts) {
        $row = New-Object System.Windows.Forms.Panel
        # 한 줄 카드: 왼쪽 이름·남은 시간, 오른쪽 번호
        $row.Width = $w; $row.Height = 46; $row.BackColor = $C.Row; $row.Cursor = 'Hand'
        $row.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 6)
        $nm = New-Object System.Windows.Forms.Label
        $nm.Text = $acc.Name; $nm.ForeColor = $C.Text; $nm.AutoSize = $false; $nm.Width = $w - 140; $nm.Height = 18
        $nm.Font = New-Object System.Drawing.Font('맑은 고딕', 9)
        $nm.Location = New-Object System.Drawing.Point(12, 6); $nm.AutoEllipsis = $true
        $sec = New-Object System.Windows.Forms.Label
        $sec.ForeColor = $C.Sub; $sec.AutoSize = $false; $sec.Width = 60; $sec.Height = 16
        $sec.Font = New-Object System.Drawing.Font('맑은 고딕', 7.5)
        $sec.Location = New-Object System.Drawing.Point(12, 24)
        $cd = New-Object System.Windows.Forms.Label
        $cd.ForeColor = $C.Text; $cd.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 14)
        $cd.AutoSize = $false; $cd.Width = 124; $cd.Height = 40; $cd.TextAlign = 'MiddleRight'
        $cd.Location = New-Object System.Drawing.Point(($w - 134), 2)
        $track = New-Object System.Windows.Forms.Panel
        $track.BackColor = $C.Track; $track.Height = 2; $track.Width = $w; $track.Location = New-Object System.Drawing.Point(0, 44)
        $bar = New-Object System.Windows.Forms.Panel
        $bar.BackColor = $C.Accent; $bar.Height = 2; $bar.Location = New-Object System.Drawing.Point(0, 0)
        $track.Controls.Add($bar)
        $row.Controls.AddRange(@($nm, $cd, $sec, $track))
        foreach ($ctl in @($row, $nm, $cd, $sec)) {
            $ctl.Tag = $acc
            $ctl.add_Click({ param($s, $e) Copy-Code $s.Tag })
            $ctl.add_MouseEnter({ param($s, $e) $p = if ($s -is [System.Windows.Forms.Panel]) { $s } else { $s.Parent }; $p.BackColor = $C.RowHov })
            $ctl.add_MouseLeave({ param($s, $e) $p = if ($s -is [System.Windows.Forms.Panel]) { $s } else { $s.Parent }; $p.BackColor = $C.Row })
        }
        $list.Controls.Add($row)
        $script:Rows += [pscustomobject]@{ Acc = $acc; Code = $cd; Sec = $sec; Bar = $bar; Width = $w }
    }
    $list.ResumeLayout()
    $rowsH = [Math]::Max(1, $script:Accounts.Count) * 52
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $popup.Height = [Math]::Min($wa.Height - 40, 40 + $rowsH + 10 + 26)
    Update-Rows
}

function Update-Rows {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($r in $script:Rows) {
        $a = $r.Acc
        if (-not $a.Key) { $r.Code.Text = '------'; $r.Sec.Text = ''; continue }
        $left = $a.Period - ($now % $a.Period)
        $r.Code.Text = Format-Code (Get-Totp -Key $a.Key -Digits $a.Digits -Period $a.Period -Algo $a.Algo -Unix $now)
        $r.Sec.Text = "${left}초"
        $r.Bar.Width = [int]($r.Width * $left / $a.Period)
        $col = if ($left -le 5) { $C.Warn } else { $C.Accent }
        $r.Bar.BackColor = $col; $r.Code.ForeColor = if ($left -le 5) { $C.Warn } else { $C.Text }
    }
}

function Show-Popup {
    if ($popup.Visible) { $popup.Hide(); return }
    if (((Get-Date) - $script:HiddenAt).TotalMilliseconds -lt 300) { return }   # 아이콘을 다시 눌러 닫은 경우
    $footer.Text = '번호를 누르면 복사돼요'; $footer.ForeColor = $C.Sub
    Build-Rows
    $wa = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
    $x = [Math]::Min($wa.Right - $popup.Width - 8, [Math]::Max($wa.Left + 8, [System.Windows.Forms.Cursor]::Position.X - $popup.Width / 2))
    $y = $wa.Bottom - $popup.Height - 8
    if ([System.Windows.Forms.Cursor]::Position.Y -lt $wa.Top + 50) { $y = $wa.Top + 8 }   # 작업 표시줄이 위에 있을 때
    $popup.Location = New-Object System.Drawing.Point([int]$x, [int]$y)
    $popup.Show(); $popup.Activate()
}

$popup.add_Deactivate({ $popup.Hide(); $script:HiddenAt = Get-Date })
$popup.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Escape') { $popup.Hide() } })

# --- QR 읽기 (ZXing.Net: lib\zxing.dll, Apache 2.0). 이미지는 메모리로만 읽고 디스크에 남기지 않음 ---
$ZxingDll = Join-Path $Dir 'lib\zxing.dll'
$script:ZxingLoaded = $false
function Read-QrImage([string]$arg) {
    function Fail($m) { [pscustomobject]@{ ok = $false; error = $m } }
    if (-not $script:ZxingLoaded) {
        if (-not (Test-Path $ZxingDll)) { return (Fail "QR 읽기 구성 요소가 없습니다.`n$ZxingDll`nNumTick을 다시 설치하십시오.") }
        try { Add-Type -Path $ZxingDll; $script:ZxingLoaded = $true } catch { return (Fail "QR 읽기 구성 요소를 불러오지 못했습니다.`n$($_.Exception.Message)") }
    }
    $img = $null
    try {
        if ($arg -eq '--clipboard') {
            if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
                $img = New-Object System.Drawing.Bitmap ([System.Windows.Forms.Clipboard]::GetImage())
            } elseif ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
                $file = @([System.Windows.Forms.Clipboard]::GetFileDropList()) | Where-Object { $_ -match '\.(png|jpe?g|bmp|gif|webp)$' } | Select-Object -First 1
                if ($file) { $arg = $file }
            }
            if (-not $img -and $arg -eq '--clipboard') { return (Fail "클립보드에 이미지가 없어요.`nWin + Shift + S로 QR을 캡처한 뒤 다시 눌러 주세요.") }
        }
        if (-not $img) {
            # 파일을 잠그지 않도록 메모리로 읽어서 엶
            $ms = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($arg))
            $img = New-Object System.Drawing.Bitmap ([System.Drawing.Image]::FromStream($ms))
            $ms.Dispose()
        }
        $reader = New-Object ZXing.BarcodeReader
        $reader.Options.TryHarder = $true
        $reader.AutoRotate = $true
        $text = $null
        foreach ($scale in 1, 2, 3) {   # 작은 캡처도 읽히도록 확대해서 다시 시도
            $bmp = if ($scale -eq 1) { $img } else { New-Object System.Drawing.Bitmap $img, ($img.Width * $scale), ($img.Height * $scale) }
            $res = $reader.Decode($bmp)
            if ($scale -ne 1) { $bmp.Dispose() }
            if ($res -and $res.Text) { $text = $res.Text; break }
        }
        if (-not $text) { return (Fail "이미지에서 QR 코드를 찾지 못했어요.`nQR이 잘리지 않게 다시 캡처해 주세요.") }
        [pscustomobject]@{ ok = $true; texts = @($text) }
    } catch {
        Fail "QR 읽기 오류: $($_.Exception.Message)"
    } finally {
        if ($img) { $img.Dispose() }
    }
}

# --- 계정 추가 창 ---
function Show-AddDialog {
    $popup.Hide()
    $f = New-Object System.Windows.Forms.Form
    $f.Icon = $script:AppIcon; $f.Text = 'NumTick · 계정 추가'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
    $f.Font = New-Object System.Drawing.Font('맑은 고딕', 9)
    $f.AutoScaleMode = 'None'
    # 글자 크기(화면 배율)에 따라 실제 높이를 재서 위에서부터 차례로 놓는다 → 글자와 상자가 겹치지 않음
    $script:fy = 14; $pad = 16; $W = 420
    function Add-Ctl($ctl, [int]$x = $pad, [int]$gap = 4, [switch]$SameRow) {
        $ctl.Location = New-Object System.Drawing.Point($x, $script:fy)
        $f.Controls.Add($ctl)
        if (-not $SameRow) { $script:fy += $ctl.Height + $gap }
        $ctl
    }
    function New-L($t) { $l = New-Object System.Windows.Forms.Label; $l.Text = $t; $l.AutoSize = $true; $l }
    [void](Add-Ctl (New-L '이름 (예: 홈택스, 네이버)'))
    $tbName = New-Object System.Windows.Forms.TextBox; $tbName.Width = $W; [void](Add-Ctl $tbName -gap 14)
    [void](Add-Ctl (New-L '설정키 (띄어쓰기 상관없음) 또는 otpauth:// 주소'))
    $tbSecret = New-Object System.Windows.Forms.TextBox; $tbSecret.Width = $W; $tbSecret.UseSystemPasswordChar = $true
    [void](Add-Ctl $tbSecret -gap 6)
    $cbShow = New-Object System.Windows.Forms.CheckBox; $cbShow.Text = '비밀키 보이기'; $cbShow.AutoSize = $true
    $btnQrClip = New-Object System.Windows.Forms.Button; $btnQrClip.Text = '캡처한 QR 붙여넣기'; $btnQrClip.AutoSize = $true
    $btnQrFile = New-Object System.Windows.Forms.Button; $btnQrFile.Text = 'QR 이미지 열기…'; $btnQrFile.AutoSize = $true
    [void](Add-Ctl $cbShow -SameRow)
    $f.Controls.Add($btnQrClip); $f.Controls.Add($btnQrFile)   # 너비를 먼저 알아야 오른쪽 정렬 가능
    $btnQrClip.Location = New-Object System.Drawing.Point(($pad + $W - $btnQrClip.Width), $script:fy)
    $btnQrFile.Location = New-Object System.Drawing.Point(($btnQrClip.Left - 6 - $btnQrFile.Width), $script:fy)
    $script:fy += $btnQrClip.Height + 14
    $qrApply = {
        param($arg)
        $r = Read-QrImage $arg
        if (-not $r.ok) { [System.Windows.Forms.MessageBox]::Show($f, $r.error, 'QR 읽기', 'OK', 'Information') | Out-Null; return }
        $txt = @($r.texts | Where-Object { $_ -like 'otpauth://*' })
        if (-not $txt) {
            $msg = if (@($r.texts | Where-Object { $_ -like 'otpauth-migration://*' })) { 'Google OTP 앱의 "계정 내보내기" QR은 지원하지 않아요. 서비스에서 처음 받은 등록용 QR이나 설정키를 써 주세요.' } else { 'OTP 등록용 QR이 아니에요 (otpauth:// 주소가 없음).' }
            [System.Windows.Forms.MessageBox]::Show($f, $msg, 'QR 읽기', 'OK', 'Information') | Out-Null; return
        }
        $tbSecret.Text = $txt[0]   # 아래 미리보기가 이름·자릿수 등을 채우고 지금 번호를 보여줌
    }
    $btnQrClip.add_Click({ & $qrApply '--clipboard' })
    $btnQrFile.add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = 'OTP 등록용 QR 이미지 선택'; $dlg.Filter = '이미지 (*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.webp)|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.webp|모든 파일 (*.*)|*.*'
        if ($dlg.ShowDialog($f) -eq 'OK') { & $qrApply $dlg.FileName }
    })
    # 이미지 파일을 창에 끌어다 놓아도 읽음
    $f.AllowDrop = $true
    $f.add_DragEnter({ param($s, $e) if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = 'Copy' } })
    $f.add_DragDrop({ param($s, $e) $files = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop); if ($files) { & $qrApply $files[0] } })
    $cbShow.add_CheckedChanged({ $tbSecret.UseSystemPasswordChar = -not $cbShow.Checked })
    [void](Add-Ctl (New-L '자릿수') -SameRow); [void](Add-Ctl (New-L '주기(초)') -x 126 -SameRow); [void](Add-Ctl (New-L '알고리즘') -x 236)
    $cbDigits = New-Object System.Windows.Forms.ComboBox; $cbDigits.DropDownStyle = 'DropDownList'; [void]$cbDigits.Items.AddRange(@('6', '8')); $cbDigits.SelectedIndex = 0; $cbDigits.Width = 96
    $cbPeriod = New-Object System.Windows.Forms.ComboBox; $cbPeriod.DropDownStyle = 'DropDownList'; [void]$cbPeriod.Items.AddRange(@('30', '60')); $cbPeriod.SelectedIndex = 0; $cbPeriod.Width = 96
    $cbAlgo = New-Object System.Windows.Forms.ComboBox; $cbAlgo.DropDownStyle = 'DropDownList'; [void]$cbAlgo.Items.AddRange(@('SHA1', 'SHA256', 'SHA512')); $cbAlgo.SelectedIndex = 0; $cbAlgo.Width = 110
    [void](Add-Ctl $cbDigits -SameRow); [void](Add-Ctl $cbPeriod -x 126 -SameRow); [void](Add-Ctl $cbAlgo -x 236 -gap 16)
    $lbPreview = New-L ''; $lbPreview.AutoSize = $false; $lbPreview.Width = $W; $lbPreview.Height = $tbName.Height
    $lbPreview.ForeColor = [System.Drawing.Color]::DimGray; [void](Add-Ctl $lbPreview -gap 2)
    $hint = New-L 'QR 이미지는 이 창에 끌어다 놓아도 돼요. 자릿수·주기·알고리즘은 보통 그대로.'; $hint.ForeColor = [System.Drawing.Color]::Gray; [void](Add-Ctl $hint -gap 16)
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = '저장'; $ok.AutoSize = $true; $ok.MinimumSize = New-Object System.Drawing.Size(84, 0)
    $cancel = New-Object System.Windows.Forms.Button; $cancel.Text = '취소'; $cancel.AutoSize = $true; $cancel.MinimumSize = New-Object System.Drawing.Size(84, 0)
    [void](Add-Ctl $ok -x ($pad + $W - 84 - 8 - 84) -SameRow); [void](Add-Ctl $cancel -x ($pad + $W - 84) -gap 14)
    $cancel.DialogResult = 'Cancel'; $f.CancelButton = $cancel; $f.AcceptButton = $ok
    $f.ClientSize = New-Object System.Drawing.Size(($pad * 2 + $W), $script:fy)

    $preview = {
        try {
            $p = Parse-OtpInput $tbSecret.Text
            if ($p.Name -and -not $tbName.Text) { $tbName.Text = $p.Name }
            if ($p.Digits) { $cbDigits.SelectedItem = "$($p.Digits)" }
            if ($p.Period) { $cbPeriod.SelectedItem = "$($p.Period)" }
            if ($p.Algo) { $cbAlgo.SelectedItem = $p.Algo }
            $key = ConvertFrom-Base32 $p.Secret
            $lbPreview.Text = '지금 번호: ' + (Format-Code (Get-Totp -Key $key -Digits ([int]$cbDigits.SelectedItem) -Period ([int]$cbPeriod.SelectedItem) -Algo $cbAlgo.SelectedItem)) + '  (서비스 화면의 번호와 같은지 확인하세요)'
            $lbPreview.ForeColor = [System.Drawing.Color]::SeaGreen
        } catch {
            $lbPreview.Text = if ($tbSecret.Text) { "$($_.Exception.Message)" } else { '' }
            $lbPreview.ForeColor = [System.Drawing.Color]::IndianRed
        }
    }
    $tbSecret.add_TextChanged($preview); $cbDigits.add_SelectedIndexChanged($preview)
    $cbPeriod.add_SelectedIndexChanged($preview); $cbAlgo.add_SelectedIndexChanged($preview)

    $ok.add_Click({
        try {
            $p = Parse-OtpInput $tbSecret.Text
            $secret = ($p.Secret -replace '[\s=-]', '').ToUpperInvariant()
            $key = ConvertFrom-Base32 $secret
            $name = $tbName.Text.Trim(); if (-not $name) { $name = if ($p.Name) { $p.Name } else { "계정 $($script:Accounts.Count + 1)" } }
            [void]$script:Accounts.Add([pscustomobject]@{ Name = $name; Enc = (Protect-Text $secret); Key = $key
                    Digits = [int]$cbDigits.SelectedItem; Period = [int]$cbPeriod.SelectedItem; Algo = [string]$cbAlgo.SelectedItem })
            Save-Accounts
            $tbSecret.Text = ''
            $f.DialogResult = 'OK'; $f.Close()
        } catch {
            [System.Windows.Forms.MessageBox]::Show($f, $_.Exception.Message, 'NumTick · 계정 추가', 'OK', 'Warning') | Out-Null
        }
    })
    if ($LayoutShot) { $f.Show(); $f.Refresh(); $b = New-Object System.Drawing.Bitmap $f.Width, $f.Height; $f.DrawToBitmap($b, (New-Object System.Drawing.Rectangle 0, 0, $f.Width, $f.Height)); $b.Save($LayoutShot); $f.Close(); return }
    [void]$f.ShowDialog()
    $f.Dispose()
}

# --- 계정 관리 창 ---
function Show-ManageDialog {
    $popup.Hide()
    $f = New-Object System.Windows.Forms.Form
    $f.Icon = $script:AppIcon; $f.Text = 'NumTick · 계정 관리'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.StartPosition = 'CenterScreen'; $f.ClientSize = New-Object System.Drawing.Size(400, 300); $f.TopMost = $true
    $f.Font = New-Object System.Drawing.Font('맑은 고딕', 9)
    $lb = New-Object System.Windows.Forms.ListBox; $lb.Location = New-Object System.Drawing.Point(12, 12); $lb.Size = New-Object System.Drawing.Size(260, 276)
    $refresh = { $sel = $lb.SelectedIndex; $lb.Items.Clear(); foreach ($a in $script:Accounts) { [void]$lb.Items.Add($a.Name) }; if ($sel -ge 0 -and $sel -lt $lb.Items.Count) { $lb.SelectedIndex = $sel } }
    & $refresh
    function B($t, $y) { $b = New-Object System.Windows.Forms.Button; $b.Text = $t; $b.Location = New-Object System.Drawing.Point(284, $y); $b.Width = 104; $f.Controls.Add($b); $b }
    $bUp = B '▲ 위로' 12; $bDown = B '▼ 아래로' 44; $bRen = B '이름 바꾸기' 88; $bDel = B '삭제' 120; $bAdd = B '+ 추가' 164; $bClose = B '닫기' 258
    $bClose.DialogResult = 'OK'; $f.CancelButton = $bClose
    $f.Controls.Add($lb)
    $bUp.add_Click({ $i = $lb.SelectedIndex; if ($i -gt 0) { $a = $script:Accounts[$i]; $script:Accounts.RemoveAt($i); $script:Accounts.Insert($i - 1, $a); Save-Accounts; & $refresh; $lb.SelectedIndex = $i - 1 } })
    $bDown.add_Click({ $i = $lb.SelectedIndex; if ($i -ge 0 -and $i -lt $script:Accounts.Count - 1) { $a = $script:Accounts[$i]; $script:Accounts.RemoveAt($i); $script:Accounts.Insert($i + 1, $a); Save-Accounts; & $refresh; $lb.SelectedIndex = $i + 1 } })
    $bRen.add_Click({
        $i = $lb.SelectedIndex; if ($i -lt 0) { return }
        $n = [Microsoft.VisualBasic.Interaction]::InputBox('새 이름', '이름 바꾸기', $script:Accounts[$i].Name)
        if ($n.Trim()) { $script:Accounts[$i].Name = $n.Trim(); Save-Accounts; & $refresh }
    })
    $bDel.add_Click({
        $i = $lb.SelectedIndex; if ($i -lt 0) { return }
        $r = [System.Windows.Forms.MessageBox]::Show($f, "'$($script:Accounts[$i].Name)' 계정을 삭제할까요?`n삭제하면 이 비밀키는 이 앱에서 되살릴 수 없어요.", '계정 삭제', 'YesNo', 'Warning')
        if ($r -eq 'Yes') { $script:Accounts.RemoveAt($i); Save-Accounts; & $refresh }
    })
    $bAdd.add_Click({ $f.Hide(); Show-AddDialog; & $refresh; $f.Show() })
    [void]$f.ShowDialog()
    $f.Dispose()
}

# --- 트레이 메뉴 ---
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miShow = $menu.Items.Add('번호 보기')
$miAdd = $menu.Items.Add('계정 추가')
$miManage = $menu.Items.Add('계정 관리 (순서·이름·삭제)')
$null = $menu.Items.Add('-')
$miExit = $menu.Items.Add('종료')
$tray.ContextMenuStrip = $menu

$tray.add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { Show-Popup } })
$miShow.add_Click({ Show-Popup })
$btnAdd.add_Click({ Show-AddDialog })
$miAdd.add_Click({ Show-AddDialog })
$miManage.add_Click({ Show-ManageDialog })
$miExit.add_Click({ $tray.Visible = $false; [System.Windows.Forms.Application]::Exit() })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$timer.add_Tick({
    if ($popup.Visible) { Update-Rows }
    # 복사한 번호는 30초 뒤 클립보드에 그대로 있으면 지움
    if ($script:ClipCode -and ((Get-Date) - $script:ClipAt).TotalSeconds -ge 30) {
        try { if ([System.Windows.Forms.Clipboard]::GetText() -eq $script:ClipCode) { [System.Windows.Forms.Clipboard]::Clear() } } catch {}
        $script:ClipCode = $null
    }
})
$timer.Start()

Load-Accounts
if ($PopupShot) { $tray.Visible = $false; Build-Rows; $popup.Location = New-Object System.Drawing.Point(100, 100); $popup.Show(); $popup.Refresh(); $b = New-Object System.Drawing.Bitmap $popup.Width, $popup.Height; $popup.DrawToBitmap($b, (New-Object System.Drawing.Rectangle 0, 0, $popup.Width, $popup.Height)); $b.Save($PopupShot); $tray.Dispose(); $mutex.ReleaseMutex(); return }
if ($LayoutShot) { $tray.Visible = $false; Show-AddDialog; $tray.Dispose(); $mutex.ReleaseMutex(); return }
[System.Windows.Forms.Application]::Run()
$tray.Dispose()
$mutex.ReleaseMutex()
