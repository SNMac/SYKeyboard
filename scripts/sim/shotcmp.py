#!/usr/bin/env python3
"""시뮬레이터 캡처(PNG)를 픽셀 단위로 비교한다.

사용법: scripts/sim/shotcmp.py <A> <B> [--from-y <px>]
  A, B       둘 다 폴더면 같은 이름의 PNG끼리, 둘 다 파일이면 그 둘을 비교한다
  --from-y   이 행(px)부터 아래만 본다. 키보드 영역만 볼 때 쓴다(iPhone 13 mini 세로: 1150)

하나라도 다르면 1로 끝난다. 캡처는 `xcrun simctl io <UDID> screenshot <파일>`로 찍는다.
같은 빌드를 같은 순서로 찍어도 가장자리 1px 줄이 달라지는 캡처가 있다. 기준 빌드를 두 번 찍어 서로 비교해
흔들리는 캡처를 먼저 가려내고, 바꾼 빌드의 캡처가 기준 두 벌 중 하나와 같은지로 판정한다.
PIL 없이 macOS의 sips로 BMP로 바꿔 읽는다.
"""
import argparse
import os
import struct
import subprocess
import sys
import tempfile


def load(png):
    """(행 목록, 너비, 픽셀당 바이트)를 돌려준다. 행은 위에서 아래 순서다."""
    handle, bmp = tempfile.mkstemp(suffix=".bmp")
    os.close(handle)
    try:
        subprocess.run(["sips", "-s", "format", "bmp", png, "--out", bmp], check=True, capture_output=True)
        with open(bmp, "rb") as source:
            data = source.read()
    finally:
        os.remove(bmp)
    offset, = struct.unpack_from("<I", data, 10)
    width, height = struct.unpack_from("<ii", data, 18)
    bits, = struct.unpack_from("<H", data, 28)
    pixel = bits // 8
    stride = ((bits * width + 31) // 32) * 4
    rows = [data[offset + i * stride: offset + i * stride + width * pixel] for i in range(abs(height))]
    return (rows[::-1] if height > 0 else rows), width, pixel


def compare(path_a, path_b, from_y):
    """차이가 없으면 None, 있으면 설명을 돌려준다."""
    rows_a, width_a, pixel_a = load(path_a)
    rows_b, width_b, pixel_b = load(path_b)
    if (len(rows_a), width_a, pixel_a) != (len(rows_b), width_b, pixel_b):
        return "크기가 다르다(%dx%d, %dx%d)" % (width_a, len(rows_a), width_b, len(rows_b))
    points = []
    worst = 0
    for y in range(from_y, len(rows_a)):
        if rows_a[y] == rows_b[y]:
            continue
        row_a, row_b = rows_a[y], rows_b[y]
        for x in range(width_a):
            a, b = row_a[x * pixel_a:(x + 1) * pixel_a], row_b[x * pixel_a:(x + 1) * pixel_a]
            if a != b:
                points.append((x, y))
                worst = max(worst, max(abs(p - q) for p, q in zip(a, b)))
    if not points:
        return None
    xs = [x for x, _ in points]
    ys = [y for _, y in points]
    return "행 %d-%d, 열 %d-%d, 픽셀 %d개, 채널 최대 차이 %d/255" % (min(ys), max(ys), min(xs), max(xs), len(points), worst)


def main():
    parser = argparse.ArgumentParser(description="시뮬레이터 캡처를 픽셀 단위로 비교한다")
    parser.add_argument("a")
    parser.add_argument("b")
    parser.add_argument("--from-y", type=int, default=0, help="이 행(px)부터 아래만 본다")
    args = parser.parse_args()

    if os.path.isdir(args.a) != os.path.isdir(args.b):
        parser.error("A와 B는 둘 다 폴더이거나 둘 다 파일이어야 한다")
    if os.path.isdir(args.a):
        names = sorted(name for name in os.listdir(args.a) if name.endswith(".png"))
        pairs = [(name, os.path.join(args.a, name), os.path.join(args.b, name)) for name in names]
    else:
        pairs = [(os.path.basename(args.a), args.a, args.b)]

    different = 0
    for name, path_a, path_b in pairs:
        if not os.path.exists(path_b):
            print("  없음 %s" % name)
            different += 1
            continue
        result = compare(path_a, path_b, args.from_y)
        if result is None:
            print("  같음 %s" % name)
        else:
            print("  다름 %s: %s" % (name, result))
            different += 1
    print("비교 %d장, 다름 %d장 (y>=%d)" % (len(pairs), different, args.from_y))
    return 1 if different else 0


if __name__ == "__main__":
    sys.exit(main())
