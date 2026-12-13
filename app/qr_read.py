"""QR 코드 읽기 (OtpTray 도우미).

사용:
  python -I qr_read.py <이미지 파일>      이미지 파일에서 QR 읽기
  python -I qr_read.py --clipboard        클립보드의 이미지(Win+Shift+S 캡처 등)에서 QR 읽기

결과는 JSON 한 줄(ASCII)로 표준출력에만 내보낸다. 디스크에는 아무것도 쓰지 않는다.
  {"ok": true, "texts": ["otpauth://totp/..."]}  /  {"ok": false, "error": "..."}
"""
import json
import sys


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=True))
    sys.stdout.flush()


def load_image(arg):
    from PIL import Image, ImageGrab
    if arg == "--clipboard":
        data = ImageGrab.grabclipboard()
        if data is None:
            raise ValueError("클립보드에 이미지가 없어요. Win+Shift+S로 QR을 캡처한 뒤 다시 눌러 주세요.")
        if isinstance(data, list):  # 탐색기에서 이미지 파일을 복사한 경우
            files = [p for p in data if str(p).lower().endswith((".png", ".jpg", ".jpeg", ".bmp", ".gif", ".webp"))]
            if not files:
                raise ValueError("클립보드에 이미지가 없어요.")
            return Image.open(files[0])
        return data
    return Image.open(arg)


def main():
    if len(sys.argv) < 2:
        emit({"ok": False, "error": "이미지가 지정되지 않았어요."})
        return
    try:
        import zxingcpp
        img = load_image(sys.argv[1]).convert("RGB")
        texts = []
        # 작은 캡처도 읽히도록 원본 → 2배 확대 순서로 시도
        for scale in (1, 2, 3):
            im = img if scale == 1 else img.resize((img.width * scale, img.height * scale))
            texts = [r.text for r in zxingcpp.read_barcodes(im) if r.text]
            if texts:
                break
        if not texts:
            emit({"ok": False, "error": "이미지에서 QR 코드를 찾지 못했어요. QR이 잘리지 않게 다시 캡처해 주세요."})
        else:
            emit({"ok": True, "texts": texts})
    except Exception as ex:  # noqa: BLE001
        emit({"ok": False, "error": str(ex)})


if __name__ == "__main__":
    main()
