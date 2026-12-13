# NumTick 한 줄 설치 (예전 주소 — 새 주소는 install.ps1)
#   cmd 또는 PowerShell에서:
#   powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/BS1997/numtick/main/web-install.ps1 | iex"
#
# GitHub에서 최신 파일을 받아 임시 폴더에 풀고, 설치 마법사 없이 바로 설치합니다.
# 진행 상황은 이 창에 표시됩니다. 관리자 권한이 필요하지 않으며, 현재 사용자 계정에만 설치됩니다.
# 설치 마법사로 설치하려면 Releases의 NumTick_Setup.exe를 사용하십시오.

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$repo = 'BS1997/numtick'
$branch = 'main'
$tmp = Join-Path $env:TEMP ('numtick_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    Write-Host ''
    Write-Host '  - 설치 파일 받는 중 (github.com/BS1997/numtick)'
    $zip = Join-Path $tmp 'numtick.zip'
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$repo/archive/refs/heads/$branch.zip" -OutFile $zip
    $ProgressPreference = $pp
    Write-Host '  - 압축 푸는 중'
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $app = Get-ChildItem $tmp -Directory | ForEach-Object { Join-Path $_.FullName 'app' } | Where-Object { Test-Path (Join-Path $_ 'install.ps1') } | Select-Object -First 1
    if (-not $app) { throw '받은 파일에서 설치 스크립트를 찾지 못했습니다.' }
    Get-ChildItem $app -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

    # 같은 창에서 설치 진행 (출력이 이 창에 표시됨)
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $ps -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $app 'install.ps1') -Silent
} catch {
    Write-Host "  설치하지 못했습니다: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
