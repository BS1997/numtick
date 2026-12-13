# NumTick

Windows 작업 표시줄 트레이에서 OTP(일회용 인증 번호)를 바로 확인하는 프로그램입니다.
휴대폰 인증 앱을 꺼내지 않고 PC에서 2단계 인증 번호를 입력할 수 있습니다.

- 트레이 아이콘 클릭으로 OTP 번호 확인
- 번호 클릭 시 클립보드 복사 (30초 후 자동 삭제)
- 설정키, otpauth 주소, QR 이미지로 계정 등록
- 여러 계정 등록, 순서·이름 변경, 삭제
- 관리자 권한 없이 현재 사용자 계정에 설치
- 인터넷으로 아무 정보도 보내지 않음

## 설치

cmd 또는 PowerShell에서 다음 한 줄을 실행하십시오.

```
powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/BS1997/numtick/main/web-install.ps1 | iex"
```

별도의 설치 화면 없이 바로 설치되며, 진행 상황이 창에 표시됩니다. 설치가 끝나면 NumTick이 자동으로 실행됩니다.

- 설치 위치: `%LOCALAPPDATA%\Programs\NumTick`
- 기본 옵션: Windows 시작 시 자동 실행, 시작 메뉴 바로 가기

## 사용 방법

1. 트레이의 흰색 열쇠 아이콘을 클릭합니다. (보이지 않으면 작업 표시줄의 숨겨진 아이콘 `^` 확인)
2. 오른쪽 위 [+ 추가]를 클릭합니다.
3. 서비스의 OTP 등록 화면에서 받은 설정키를 붙여 넣거나, QR 이미지를 등록합니다.
   - [QR 이미지 열기…]: 저장된 QR 이미지 파일 선택
   - [캡처한 QR 붙여넣기]: `Win + Shift + S`로 화면의 QR을 캡처한 후 클릭
   - QR 이미지 파일을 창으로 끌어다 놓기
4. 미리 보기에 표시된 번호를 서비스 화면에 입력하여 등록을 마칩니다.
5. 이후에는 트레이 아이콘을 클릭하고 번호를 클릭하면 복사됩니다.

계정 관리(순서 변경, 이름 변경, 삭제): 트레이 아이콘 오른쪽 클릭 → [계정 관리]

## 보안

- 설정키는 Windows 데이터 보호(DPAPI)로 암호화되어 현재 PC의 현재 사용자 계정에만 저장됩니다. 다른 PC나 다른 사용자 계정에서는 풀 수 없습니다.
- 이 PC에 로그인할 수 있는 사람은 OTP 번호를 볼 수 있습니다. Windows 로그인 비밀번호(또는 PIN)를 반드시 설정하십시오.
- 설정키를 잃어버리면 각 서비스에서 OTP를 다시 등록해야 합니다. PC를 교체하기 전에 재등록 방법을 확인하십시오.
- OTP 번호는 PC 시계를 기준으로 계산됩니다. Windows 시간 자동 동기화를 켜 두십시오.

## QR 이미지 등록 요건

QR 이미지 읽기에는 Python과 다음 패키지가 필요합니다. 설정키 등록은 Python 없이 사용할 수 있습니다.

```
pip install zxing-cpp pillow
```

## 제거

설정 > 앱 > NumTick > 제거. 제거할 때 등록된 계정의 보존 여부를 선택할 수 있습니다.

## 구성

| 경로 | 내용 |
|---|---|
| `app/NumTick.ps1` | 트레이 프로그램 (PowerShell + WinForms) |
| `app/qr_read.py` | QR 이미지 읽기 (zxing-cpp) |
| `app/install.ps1`, `app/uninstall.ps1` | 설치 마법사, 제거 |
| `web-install.ps1` | 한 줄 설치 스크립트 |
| `tools/build-setup.ps1` | 설치 파일(`NumTick_Setup.exe`) 만들기 |

OTP 계산은 RFC 6238(TOTP)을 따르며, `NumTick.ps1 -SelfTest`로 표준 테스트 값을 확인할 수 있습니다.

## 라이선스

MIT
