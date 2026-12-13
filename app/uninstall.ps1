# NumTick 제거
param([switch]$Quiet)
Add-Type -AssemblyName System.Windows.Forms
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not $Quiet) {
    $r = [System.Windows.Forms.MessageBox]::Show("NumTick을 제거하시겠습니까?", 'NumTick 제거', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
}
$keepAccounts = $true
if (-not $Quiet -and (Test-Path (Join-Path $Dir 'accounts.json'))) {
    $r = [System.Windows.Forms.MessageBox]::Show("등록된 OTP 계정도 삭제하시겠습니까?`n`n[예] 계정까지 모두 삭제 (복구할 수 없습니다)`n[아니요] 계정 파일 보존 (다시 설치하면 그대로 사용할 수 있습니다)", 'NumTick 제거', 'YesNo', 'Warning', 'Button2')
    $keepAccounts = ($r -ne 'Yes')
}

# 실행 중인 NumTick 끄기
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match 'NumTick\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

# 바로가기, 제거 항목
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'NumTick.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'NumTick.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'NumTick.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\NumTick' -Recurse -Force -ErrorAction SilentlyContinue

# 파일 (계정 파일은 선택에 따라)
Get-ChildItem $Dir -Force | Where-Object { $_.Name -ne 'uninstall.ps1' -and -not ($keepAccounts -and $_.Name -eq 'accounts.json') } |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
# 이 스크립트와(계정을 지우는 경우) 폴더는 끝난 뒤 지움
$tail = if ($keepAccounts) { "del /q `"$Dir\uninstall.ps1`"" } else { "rmdir /s /q `"$Dir`"" }
Start-Process cmd.exe -ArgumentList "/c timeout /t 2 /nobreak >nul & $tail" -WindowStyle Hidden

if (-not $Quiet) {
    $msg = if ($keepAccounts) { "NumTick을 제거했습니다.`n계정 파일은 다음 위치에 보존되었습니다.`n$Dir\accounts.json" } else { 'NumTick과 등록된 계정을 모두 제거했습니다.' }
    [void][System.Windows.Forms.MessageBox]::Show($msg, 'NumTick 제거', 'OK', 'Information')
}
