# NumTick_Setup.exe 만들기 (Windows 기본 도구 IExpress 사용)
#   powershell -ExecutionPolicy Bypass -File tools\build-setup.ps1
# 결과: dist\NumTick_Setup.exe
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$app = Join-Path $root 'app'
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$stage = Join-Path $env:TEMP 'numtick_stage'
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item (Join-Path $app '*') $stage -Force; Copy-Item (Join-Path $app 'lib\*') $stage -Force

$files = 'install.vbs', 'install.ps1', 'uninstall.ps1', 'NumTick.ps1', 'start.vbs', 'otp.ico', 'otp_tray.ico', 'zxing.dll', 'THIRD-PARTY-NOTICES.txt'
$i = 0; $strings = ($files | ForEach-Object { "FILE$i=`"$_`""; $i++ }) -join "`r`n"
$i = 0; $list = ($files | ForEach-Object { "%FILE$i%="; $i++ }) -join "`r`n"
$target = Join-Path $dist 'NumTick_Setup.exe'
$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3
[Options]
PackagePurpose=InstallApp
ShowInstallProgramWindow=0
HideExtractAnimation=1
UseLongFileName=1
InsideCompressed=0
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=%InstallPrompt%
DisplayLicense=%DisplayLicense%
FinishMessage=%FinishMessage%
TargetName=%TargetName%
FriendlyName=%FriendlyName%
AppLaunched=%AppLaunched%
PostInstallCmd=%PostInstallCmd%
AdminQuietInstCmd=%AdminQuietInstCmd%
UserQuietInstCmd=%UserQuietInstCmd%
SourceFiles=SourceFiles
[Strings]
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$target
FriendlyName=NumTick Setup
AppLaunched=wscript.exe install.vbs
PostInstallCmd=<None>
AdminQuietInstCmd=
UserQuietInstCmd=
$strings
[SourceFiles]
SourceFiles0=$stage\
[SourceFiles0]
$list
"@
$sedFile = Join-Path $env:TEMP 'NumTick.sed'
Set-Content $sedFile $sed -Encoding ASCII
Remove-Item $target -ErrorAction SilentlyContinue
$p = Start-Process (Join-Path $env:WINDIR 'System32\iexpress.exe') -ArgumentList '/N', '/Q', $sedFile -Wait -PassThru
Remove-Item $sedFile -ErrorAction SilentlyContinue
if (Test-Path $target) { "만들었습니다: $target" } else { throw "IExpress 실패 (코드 $($p.ExitCode))" }
