#!/usr/bin/env python3
"""判断一张模拟器截图是否还是启动屏/转场黑屏（近乎纯色）。

用法: python3 tools/is_blank_shot.py shot.png
退出码 0 = 空白/纯色，1 = 有内容，2 = 无法判断（按有内容处理）。

原理: 用 macOS 自带的 sips 把 PNG 转成 BMP，抽样像素算 RGB 标准差；
标准差极小说明画面基本是纯色（例如深色启动背景），即 App 还没渲染出界面。
不依赖 Pillow。
"""
import math
import os
import struct
import subprocess
import sys
import tempfile


def is_blank(png, threshold=12.0):
    tmp = tempfile.mktemp(suffix=".bmp")
    try:
        r = subprocess.run(
            ["sips", "-s", "format", "bmp", png, "--out", tmp],
            capture_output=True,
            timeout=30,
        )
        if r.returncode != 0 or not os.path.exists(tmp):
            return None
        with open(tmp, "rb") as f:
            data = f.read()
        if len(data) < 60 or data[:2] != b"BM":
            return None
        offset = struct.unpack_from("<I", data, 10)[0]
        w, h = struct.unpack_from("<ii", data, 18)
        bpp = struct.unpack_from("<H", data, 28)[0]
        if bpp not in (24, 32) or w <= 0 or h == 0:
            return None
        step = bpp // 8
        row = ((w * step + 3) // 4) * 4
        px = data[offset:]
        vals = []
        ah = abs(h)
        # 跳过顶部状态栏与底部手势条区域，只看内容区
        y0 = int(ah * 0.08)
        y1 = int(ah * 0.95)
        ystep = max(1, (y1 - y0) // 36)
        for y in range(y0, y1, ystep):
            base = y * row
            for x in range(0, w, max(1, w // 40)):
                i = base + x * step
                if i + 2 < len(px):
                    vals.append(px[i])
                    vals.append(px[i + 1])
                    vals.append(px[i + 2])
        if not vals:
            return None
        mean = sum(vals) / len(vals)
        var = sum((v - mean) ** 2 for v in vals) / len(vals)
        return math.sqrt(var) < threshold
    finally:
        try:
            os.remove(tmp)
        except OSError:
            pass


def main():
    if len(sys.argv) < 2:
        print("usage: is_blank_shot.py <png>", file=sys.stderr)
        return 2
    res = is_blank(sys.argv[1])
    if res is None:
        print("unknown")
        return 2
    print("blank" if res else "content")
    return 0 if res else 1


if __name__ == "__main__":
    sys.exit(main())
