# NumTick 설치 마법사 (관리자 권한 필요 없음, 현재 Windows 사용자에게만 설치)
#   단계: 환영 → 사용 동의 → 설치 위치·옵션 → 설치 진행 → 완료
#   -Silent                : 화면 없이 기본값으로 설치
#   -InstallDir <폴더> -NoShell : 테스트용 (바로가기·자동 실행·제거 항목·실행 없이 파일만 복사)
#   -Shot <폴더>           : 각 단계 화면을 그림으로 저장하고 끝냄 (테스트용, 설치 안 함)
param([string]$InstallDir, [switch]$NoShell, [switch]$Silent, [string]$Shot)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$Src = Split-Path -Parent $MyInvocation.MyCommand.Path
$DefaultDir = Join-Path $env:LOCALAPPDATA 'Programs\NumTick'
if (-not $InstallDir) { $InstallDir = $DefaultDir }
$Version = '1.0.0'
$UninstKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\NumTick'

$License = @'
NumTick 사용 안내 및 동의

1. NumTick은 OTP(일회용 비밀번호) 번호를 이 PC에서 계산해 보여 주는 프로그램입니다. 인터넷으로 아무 정보도 보내지 않습니다.

2. 등록한 설정키(비밀키)는 Windows 암호화(DPAPI)로 이 PC의 이 Windows 사용자 계정에만 묶여 저장됩니다. 다른 PC나 다른 사용자 계정으로 파일을 옮기면 풀 수 없습니다.

3. 이 PC에 로그인할 수 있는 사람은 OTP 번호를 볼 수 있습니다. Windows 로그인 비밀번호(또는 PIN)를 꼭 설정해 두세요.

4. 설정키는 OTP를 처음 등록할 때 서비스가 보여 준 화면(QR 또는 키)에서만 얻을 수 있습니다. PC를 바꾸거나 프로그램을 지우기 전에, 각 서비스의 OTP를 다시 등록할 방법을 확인해 두세요. 설정키를 잃어버려 생기는 로그인 불가 등의 문제는 각 서비스에서 해결해야 합니다.

5. OTP 번호는 PC 시계를 기준으로 계산됩니다. Windows 시간 자동 동기화를 켜 두세요.

6. 이 프로그램은 있는 그대로 제공되며, 사용으로 생긴 손해에 대해 책임지지 않습니다.

7. 제거: 설정 > 앱 > NumTick > 제거 (제거 시 등록된 계정의 보존 여부를 선택할 수 있습니다.)
'@

# ---------------- 실제 설치 ----------------
function Install-NumTick([string]$dir, [bool]$startMenu, [bool]$autoRun, [bool]$desktop, [scriptblock]$log) {
    & $log '실행 중인 NumTick 종료 중...'
    if (-not $NoShell) {
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
            Where-Object { $_.CommandLine -match 'NumTick\.ps1|OtpTray\.ps1' -and $_.ProcessId -ne $PID } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 800
    }
    & $log "파일 복사 중: $dir"
    New-Item -ItemType Directory -Force (Join-Path $dir 'icons') | Out-Null
    foreach ($n in 'NumTick.ps1', 'start.vbs', 'uninstall.ps1') { Copy-Item (Join-Path $Src $n) (Join-Path $dir $n) -Force }
    # QR 읽기 구성 요소 (ZXing.Net). 저장소에서는 lib\ 아래, 설치 파일(.exe)에서는 같은 폴더에 있음
    New-Item -ItemType Directory -Force (Join-Path $dir 'lib') | Out-Null
    foreach ($n in 'zxing.dll', 'THIRD-PARTY-NOTICES.txt') {
        $p = Join-Path $Src "lib\$n"; if (-not (Test-Path $p)) { $p = Join-Path $Src $n }
        if (Test-Path $p) { Copy-Item $p (Join-Path $dir "lib\$n") -Force }
    }
    Remove-Item (Join-Path $dir 'qr_read.py') -Force -ErrorAction SilentlyContinue   # 예전 버전의 파이썬 QR 읽기
    foreach ($n in 'otp.ico', 'otp_tray.ico') { Copy-Item (Join-Path $Src $n) (Join-Path $dir "icons\$n") -Force }

    $old = Join-Path $env:USERPROFILE 'OtpTray\accounts.json'
    $new = Join-Path $dir 'accounts.json'
    if (-not $NoShell -and (Test-Path $old) -and -not (Test-Path $new)) { & $log '기존 계정 정보 가져오는 중...'; Copy-Item $old $new }
    if ($NoShell) { & $log '완료 (테스트: 바로가기·등록 생략)'; return }

    $ws = New-Object -ComObject WScript.Shell
    $vbs = Join-Path $dir 'start.vbs'; $ico = Join-Path $dir 'icons\otp.ico'
    $links = @{
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'NumTick.lnk')         = $startMenu
        (Join-Path ([Environment]::GetFolderPath('Startup')) 'NumTick.lnk')          = $autoRun
        (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'NumTick.lnk') = $desktop
    }
    foreach ($lnk in $links.Keys) {
        if ($links[$lnk]) {
            & $log ('바로 가기 만드는 중: ' + (Split-Path (Split-Path $lnk -Parent) -Leaf))
            $s = $ws.CreateShortcut($lnk)
            $s.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'
            $s.Arguments = '"' + $vbs + '"'; $s.WorkingDirectory = $dir
            $s.IconLocation = "$ico,0"; $s.Description = 'NumTick - OTP 번호'; $s.Save()
        } elseif (Test-Path $lnk) { Remove-Item $lnk -Force }
    }

    & $log '프로그램 목록에 등록하는 중...'
    New-Item -Path $UninstKey -Force | Out-Null
    $un = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $dir 'uninstall.ps1') + '"'
    $kb = [int](((Get-ChildItem $dir -Recurse -File | Measure-Object Length -Sum).Sum) / 1KB)
    $props = [ordered]@{ DisplayName = 'NumTick'; DisplayVersion = $Version; Publisher = 'NumTick'; DisplayIcon = $ico
        InstallLocation = $dir; UninstallString = $un; QuietUninstallString = "$un -Quiet"
        InstallDate = (Get-Date -Format 'yyyyMMdd'); EstimatedSize = $kb; NoModify = 1; NoRepair = 1 }
    foreach ($k in $props.Keys) {
        $type = if ($props[$k] -is [int]) { 'DWord' } else { 'String' }
        New-ItemProperty -Path $UninstKey -Name $k -Value $props[$k] -PropertyType $type -Force | Out-Null
    }
    & $log '설치를 완료했습니다.'
}

function Start-NumTick([string]$dir) {
    Start-Process (Join-Path $env:WINDIR 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $dir 'start.vbs') + '"')
}

if ($Silent) {
    # 화면 없이 설치하고 진행 상황을 콘솔에 표시 (한 줄 설치에서 사용)
    Write-Host ''
    Write-Host "  NumTick $Version 설치" -ForegroundColor Cyan
    Write-Host '  ----------------------------------------'
    $step = { param($m) Write-Host "  - $m" }
    try {
        Install-NumTick $InstallDir $true $true $false $step
        if (-not $NoShell) { & $step 'NumTick 실행'; Start-NumTick $InstallDir }
        Write-Host '  ----------------------------------------'
        Write-Host '  설치가 완료되었습니다.' -ForegroundColor Green
        Write-Host "  설치 위치: $InstallDir"
        Write-Host '  사용 방법: 작업 표시줄 트레이의 열쇠 아이콘 클릭 → [+ 추가]'
        Write-Host '  제거 방법: 설정 > 앱 > NumTick > 제거'
        Write-Host ''
    } catch {
        Write-Host "  설치하지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
    return
}

# ---------------- 마법사 화면 ----------------
$existing = Test-Path $UninstKey
if ($existing -and -not $PSBoundParameters.ContainsKey('InstallDir')) {
    $loc = (Get-ItemProperty $UninstKey -ErrorAction SilentlyContinue).InstallLocation
    if ($loc) { $InstallDir = $loc }
}

$Accent = [System.Drawing.ColorTranslator]::FromHtml('#4F6BF5')
$Accent2 = [System.Drawing.ColorTranslator]::FromHtml('#7C3AED')
$fontBody = New-Object System.Drawing.Font('맑은 고딕', 9)
$fontTitle = New-Object System.Drawing.Font('맑은 고딕', 14, [System.Drawing.FontStyle]::Bold)
$fontSub = New-Object System.Drawing.Font('맑은 고딕', 9.5)

$form = New-Object System.Windows.Forms.Form
$form.Text = 'NumTick 설치'; $form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false; $form.MinimizeBox = $false
$form.StartPosition = 'CenterScreen'; $form.AutoScaleMode = 'None'; $form.ClientSize = New-Object System.Drawing.Size(680, 430)
$form.Font = $fontBody; $form.BackColor = [System.Drawing.Color]::White
$icoPath = Join-Path $Src 'otp.ico'
if (Test-Path $icoPath) { $form.Icon = New-Object System.Drawing.Icon $icoPath, 32, 32 }

# 왼쪽 띠: 그라데이션 + 큰 아이콘 + 이름
$side = New-Object System.Windows.Forms.Panel
$side.Dock = 'Left'; $side.Width = 170
$side.add_Paint({
    param($s, $e)
    $r = $s.ClientRectangle
    $b = New-Object System.Drawing.Drawing2D.LinearGradientBrush $r, $Accent, $Accent2, 60.0
    $e.Graphics.FillRectangle($b, $r); $b.Dispose()
    $e.Graphics.SmoothingMode = 'AntiAlias'; $e.Graphics.TextRenderingHint = 'AntiAliasGridFit'
    if (Test-Path $icoPath) { $ic = New-Object System.Drawing.Icon $icoPath, 64, 64; $e.Graphics.DrawIcon($ic, (New-Object System.Drawing.Rectangle 53, 70, 64, 64)); $ic.Dispose() }
    $f1 = New-Object System.Drawing.Font('Segoe UI Semibold', 16)
    $f2 = New-Object System.Drawing.Font('맑은 고딕', 8.5)
    $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'
    $e.Graphics.DrawString('NumTick', $f1, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 145, $r.Width, 34), $sf)
    $e.Graphics.DrawString("OTP 인증 번호 생성기", $f2, (New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(220, 255, 255, 255))), (New-Object System.Drawing.RectangleF 0, 182, $r.Width, 40), $sf)
    $e.Graphics.DrawString("버전 $Version", $f2, (New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(170, 255, 255, 255))), (New-Object System.Drawing.RectangleF 0, ($r.Height - 30), $r.Width, 20), $sf)
    $f1.Dispose(); $f2.Dispose()
})

# 아래 버튼 줄
$bottom = New-Object System.Windows.Forms.Panel
$bottom.Dock = 'Bottom'; $bottom.Height = 54; $bottom.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#F4F5F8')
$line = New-Object System.Windows.Forms.Panel; $line.Dock = 'Top'; $line.Height = 1; $line.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#E1E3EA')
$bottom.Controls.Add($line)
function New-Btn($text, $x) { $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.Size = New-Object System.Drawing.Size(92, 30); $b.Location = New-Object System.Drawing.Point($x, 13); $bottom.Controls.Add($b); $b }
$btnBack = New-Btn '< 뒤로' 278
$btnNext = New-Btn '다음 >' 376
$btnCancel = New-Btn '취소' 576

$content = New-Object System.Windows.Forms.Panel
$content.Dock = 'Fill'; $content.Padding = New-Object System.Windows.Forms.Padding(28, 24, 28, 10)
$form.Controls.Add($content); $form.Controls.Add($bottom); $form.Controls.Add($side)

function New-Page($title, $sub) {
    $p = New-Object System.Windows.Forms.Panel; $p.Dock = 'Fill'; $p.Visible = $false
    $t = New-Object System.Windows.Forms.Label; $t.Text = $title; $t.Font = $fontTitle; $t.AutoSize = $true; $t.Location = New-Object System.Drawing.Point(0, 0)
    $t.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#1F2433')
    $s = New-Object System.Windows.Forms.Label; $s.Text = $sub; $s.Font = $fontSub; $s.AutoSize = $false; $s.Size = New-Object System.Drawing.Size(450, 40)
    $s.Location = New-Object System.Drawing.Point(1, 34); $s.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#5B6275')
    $p.Controls.AddRange(@($t, $s)); $content.Controls.Add($p); $p
}

# 1) 환영
$pgWelcome = New-Page 'NumTick 설치 마법사 시작' $(if ($existing) { "NumTick이 이미 설치되어 있습니다. 버전 ${Version}(으)로 업데이트하며, 등록된 계정은 유지됩니다. 계속하려면 [다음]을 클릭하십시오." } else { "이 마법사는 컴퓨터에 NumTick ${Version}을 설치합니다. 계속하려면 [다음]을 클릭하십시오." })
$wl = New-Object System.Windows.Forms.Label; $wl.AutoSize = $false; $wl.Size = New-Object System.Drawing.Size(450, 210); $wl.Location = New-Object System.Drawing.Point(1, 92)
$wl.Font = $fontSub; $wl.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#2F3545')
$wl.Text = "주요 기능`n`n•  트레이 아이콘 클릭으로 OTP 번호 확인`n`n•  번호 클릭 시 클립보드 복사 (30초 후 자동 삭제)`n`n•  설정키, otpauth 주소, QR 이미지로 계정 등록`n`n•  관리자 권한 없이 현재 사용자 계정에 설치"
$pgWelcome.Controls.Add($wl)

# 2) 동의
$pgLicense = New-Page '사용권 및 이용 안내' '설치를 계속하기 전에 다음 내용을 읽어 주십시오.'
$tbLic = New-Object System.Windows.Forms.TextBox; $tbLic.Multiline = $true; $tbLic.ReadOnly = $true; $tbLic.ScrollBars = 'Vertical'
$tbLic.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#FAFAFC'); $tbLic.Text = $License.Replace("`r`n", "`n").Replace("`n", "`r`n")
$tbLic.Location = New-Object System.Drawing.Point(1, 78); $tbLic.Size = New-Object System.Drawing.Size(452, 206)
$rbAgree = New-Object System.Windows.Forms.RadioButton; $rbAgree.Text = '위 내용에 동의합니다'; $rbAgree.AutoSize = $true; $rbAgree.Location = New-Object System.Drawing.Point(1, 294)
$rbDisagree = New-Object System.Windows.Forms.RadioButton; $rbDisagree.Text = '동의하지 않습니다'; $rbDisagree.AutoSize = $true; $rbDisagree.Location = New-Object System.Drawing.Point(200, 294); $rbDisagree.Checked = $true
$pgLicense.Controls.AddRange(@($tbLic, $rbAgree, $rbDisagree))

# 3) 위치·옵션
$pgOptions = New-Page '설치 위치 및 추가 작업' '설치 위치와 추가 작업을 선택한 후 [설치]를 클릭하십시오.'
$lbDir = New-Object System.Windows.Forms.Label; $lbDir.Text = '설치 위치'; $lbDir.AutoSize = $true; $lbDir.Location = New-Object System.Drawing.Point(1, 84)
$tbDir = New-Object System.Windows.Forms.TextBox; $tbDir.Text = $InstallDir; $tbDir.Location = New-Object System.Drawing.Point(1, 104); $tbDir.Width = 360
$btnBrowse = New-Object System.Windows.Forms.Button; $btnBrowse.Text = '찾아보기…'; $btnBrowse.Location = New-Object System.Drawing.Point(368, 102); $btnBrowse.Size = New-Object System.Drawing.Size(84, 26)
$btnBrowse.add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'NumTick을 설치할 폴더'
    if ($d.ShowDialog($form) -eq 'OK') { $tbDir.Text = Join-Path $d.SelectedPath 'NumTick' }
})
function New-Chk($text, $y, $checked) { $c = New-Object System.Windows.Forms.CheckBox; $c.Text = $text; $c.AutoSize = $true; $c.Checked = $checked; $c.Location = New-Object System.Drawing.Point(1, $y); $pgOptions.Controls.Add($c); $c }
$lbOpt = New-Object System.Windows.Forms.Label; $lbOpt.Text = '추가 작업 선택'; $lbOpt.AutoSize = $true; $lbOpt.Location = New-Object System.Drawing.Point(1, 148)
$pgOptions.Controls.AddRange(@($lbDir, $tbDir, $btnBrowse, $lbOpt))
$cbAuto = New-Chk 'Windows 시작 시 자동 실행' 172 $true
$cbStart = New-Chk '시작 메뉴 바로 가기 만들기' 198 $true
$cbDesk = New-Chk '바탕 화면 바로 가기 만들기' 224 $false

# 4) 진행
$pgProgress = New-Page '설치 중' 'NumTick을 설치하는 중입니다. 잠시 기다려 주십시오.'
$bar = New-Object System.Windows.Forms.ProgressBar; $bar.Location = New-Object System.Drawing.Point(1, 92); $bar.Size = New-Object System.Drawing.Size(452, 18); $bar.Maximum = 8
$lbLog = New-Object System.Windows.Forms.ListBox; $lbLog.Location = New-Object System.Drawing.Point(1, 122); $lbLog.Size = New-Object System.Drawing.Size(452, 170)
$lbLog.BorderStyle = 'None'; $lbLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#FAFAFC'); $lbLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#5B6275')
$pgProgress.Controls.AddRange(@($bar, $lbLog))

# 5) 완료
$pgDone = New-Page 'NumTick 설치 완료' 'NumTick 설치가 완료되었습니다. [마침]을 클릭하여 설치 마법사를 종료하십시오.'
$dl = New-Object System.Windows.Forms.Label; $dl.AutoSize = $false; $dl.Size = New-Object System.Drawing.Size(450, 160); $dl.Location = New-Object System.Drawing.Point(1, 92)
$dl.Font = $fontSub; $dl.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#2F3545')
$dl.Text = "사용 방법`n`n•  계정 추가: 트레이 아이콘 클릭 → [+ 추가]`n`n•  아이콘이 보이지 않는 경우: 작업 표시줄의 숨겨진 아이콘(^) 확인`n`n•  프로그램 제거: 설정 > 앱 > NumTick > 제거"
$cbRun = New-Object System.Windows.Forms.CheckBox; $cbRun.Text = 'NumTick 실행'; $cbRun.AutoSize = $true; $cbRun.Checked = $true; $cbRun.Location = New-Object System.Drawing.Point(1, 256)
$pgDone.Controls.AddRange(@($dl, $cbRun))

$pages = @($pgWelcome, $pgLicense, $pgOptions, $pgProgress, $pgDone)
$script:page = 0
$script:installed = $false

function Show-Page([int]$i) {
    $script:page = $i
    for ($j = 0; $j -lt $pages.Count; $j++) { $pages[$j].Visible = ($j -eq $i) }
    $btnBack.Enabled = ($i -in 1, 2)
    $btnBack.Visible = ($i -lt 3)
    $btnCancel.Enabled = ($i -ne 3); $btnCancel.Visible = ($i -ne 4)
    switch ($i) {
        1 { $btnNext.Text = '다음 >'; $btnNext.Enabled = $rbAgree.Checked }
        2 { $btnNext.Text = '설치'; $btnNext.Enabled = $true; $btnNext.Visible = $true }
        3 { $btnNext.Enabled = $false; $btnNext.Visible = $false }
        4 { $btnNext.Text = '마침'; $btnNext.Enabled = $true; $btnNext.Visible = $true; $btnNext.BringToFront() }
        default { $btnNext.Text = '다음 >'; $btnNext.Enabled = $true; $btnNext.Visible = $true }
    }
    $form.AcceptButton = $btnNext
}

$rbAgree.add_CheckedChanged({ if ($script:page -eq 1) { $btnNext.Enabled = $rbAgree.Checked } })
$btnBack.add_Click({ if ($script:page -gt 0) { Show-Page ($script:page - 1) } })
$btnCancel.add_Click({
    if ([System.Windows.Forms.MessageBox]::Show($form, '설치를 취소하시겠습니까?', 'NumTick 설치', 'YesNo', 'Question') -eq 'Yes') { $form.Close() }
})
$btnNext.add_Click({
    switch ($script:page) {
        2 {
            $dir = $tbDir.Text.Trim()
            if (-not $dir -or -not [IO.Path]::IsPathRooted($dir)) { [void][System.Windows.Forms.MessageBox]::Show($form, '설치 위치를 전체 경로로 입력하십시오.', 'NumTick 설치', 'OK', 'Warning'); return }
            Show-Page 3; $form.Refresh()
            $log = { param($m) $lbLog.Items.Add($m) | Out-Null; $lbLog.TopIndex = $lbLog.Items.Count - 1; if ($bar.Value -lt $bar.Maximum) { $bar.Value++ }; $form.Refresh(); Start-Sleep -Milliseconds 150 }
            try {
                Install-NumTick $dir $cbStart.Checked $cbAuto.Checked $cbDesk.Checked $log
                $bar.Value = $bar.Maximum; $script:installed = $true; $script:finalDir = $dir
                Show-Page 4
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($form, "설치하지 못했습니다.`n$($_.Exception.Message)", 'NumTick 설치', 'OK', 'Error')
                Show-Page 2
            }
        }
        4 { if ($cbRun.Checked -and -not $NoShell) { Start-NumTick $script:finalDir }; $form.Close() }
        default { Show-Page ($script:page + 1) }
    }
})

Show-Page 0

if ($Shot) {
    # 테스트: 각 단계 화면 저장 (설치는 하지 않음)
    New-Item -ItemType Directory -Force $Shot | Out-Null
    $form.Show()
    foreach ($i in 0, 1, 2, 3, 4) {
        if ($i -eq 1) { $rbAgree.Checked = $false }
        Show-Page $i
        if ($i -eq 3) { $lbLog.Items.AddRange(@('실행 중인 NumTick 종료', "파일 복사: $InstallDir", '바로가기 만들기: Startup')); $bar.Value = 4 }
        $form.Refresh(); [System.Windows.Forms.Application]::DoEvents()
        $b = New-Object System.Drawing.Bitmap $form.Width, $form.Height
        $form.DrawToBitmap($b, (New-Object System.Drawing.Rectangle 0, 0, $form.Width, $form.Height)); $b.Save((Join-Path $Shot "page$i.png")); $b.Dispose()
    }
    $form.Close(); return
}

[void]$form.ShowDialog()
