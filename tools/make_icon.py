#!/usr/bin/env python3
"""生成 NodeDeck 应用图标（1024x1024，不透明 RGB，符合 App Store 图标要求）。

用法：python3 tools/make_icon.py
输出：ios/NodeDeck/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "ios" / "NodeDeck" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"

S = 1024
SS = 2  # 超采样倍数
W = S * SS


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (1, size), top)
    px = img.load()
    for y in range(size):
        px[0, y] = lerp(top, bottom, y / max(1, size - 1))
    return img.resize((size, size), Image.BICUBIC)


def radial_glow(size, color, cx, cy, radius):
    """在 RGBA 透明图上画一个径向渐变光斑（中心不透明度 1 → 边缘 0）。"""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = layer.load()
    r = int(radius)
    x0, y0 = max(0, int(cx - r)), max(0, int(cy - r))
    x1, y1 = min(size, int(cx + r)), min(size, int(cy + r))
    cx_i, cy_i = int(cx), int(cy)
    for y in range(y0, y1):
        dy = y - cy_i
        for x in range(x0, x1):
            dx = x - cx_i
            d = (dx * dx + dy * dy) ** 0.5
            if d >= r:
                continue
            t = 1.0 - d / r
            a = int(255 * (t ** 2.2))
            if a > 0:
                px[x, y] = (color[0], color[1], color[2], a)
    return layer


def main():
    # 1. 深色渐变底
    base = vertical_gradient(W, (8, 12, 38), (22, 33, 96)).convert("RGBA")

    # 2. 两处光晕（右上是青色，左下是紫罗兰）
    g1 = radial_glow(W, (50, 190, 240), W * 0.80, W * 0.18, W * 0.62)
    g2 = radial_glow(W, (132, 96, 255), W * 0.16, W * 0.86, W * 0.66)
    base = Image.alpha_composite(base, g1)
    base = Image.alpha_composite(base, g2)

    # 3. 玻璃面板（圆角方形，带微弱高光渐变）
    panel = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    pd = ImageDraw.Draw(panel)
    m = int(W * 0.115)
    pbox = (m, m, W - m, W - m)
    pr = int(W * 0.185)
    pd.rounded_rectangle(pbox, radius=pr, fill=(255, 255, 255, 22))

    sheen = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    spx = sheen.load()
    for y in range(W):
        t = y / (W - 1)
        alpha = int(52 * (1.0 - t) ** 2.0)
        for x in range(W):
            spx[x, y] = (255, 255, 255, alpha)
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).rounded_rectangle(pbox, radius=pr, fill=255)
    panel = Image.composite(Image.alpha_composite(panel, sheen), panel, mask)

    # 顶部高光描边：先画整圈细描边，再叠加左上弧线高光
    stroke = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(stroke).rounded_rectangle(pbox, radius=pr, outline=(255, 255, 255, 96), width=max(2, int(W * 0.0035)))
    panel = Image.alpha_composite(panel, stroke)
    base = Image.alpha_composite(base, panel)

    # 4. 面板内三条「服务行」
    rows = [
        # (y 中心比例, 状态点颜色, 标题条宽度比例, 副标题条宽度比例, 右侧徽标占比)
        (0.355, (52, 211, 138), 0.34, 0.19, 0.64),
        (0.500, (56, 200, 238), 0.27, 0.22, 0.50),
        (0.645, (156, 107, 255), 0.31, 0.16, 0.42),
    ]
    row_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    glow_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    rd = ImageDraw.Draw(row_layer)
    gd = ImageDraw.Draw(glow_layer)

    rx0, rx1 = int(W * 0.205), int(W * 0.795)
    rh = int(W * 0.112)
    rr = int(rh * 0.34)
    for cy, color, w_title, w_sub, bar_frac in rows:
        y0 = int(W * cy - rh / 2)
        y1 = y0 + rh
        rd.rounded_rectangle((rx0, y0, rx1, y1), radius=rr, fill=(255, 255, 255, 20), outline=(255, 255, 255, 42), width=max(2, int(W * 0.002)))
        # 状态点（带光晕）
        dot_r = int(rh * 0.16)
        dcx = rx0 + int(rh * 0.56)
        dcy = int(W * cy)
        gd.ellipse((dcx - dot_r * 2, dcy - dot_r * 2, dcx + dot_r * 2, dcy + dot_r * 2), fill=(color[0], color[1], color[2], 130))
        rd.ellipse((dcx - dot_r, dcy - dot_r, dcx + dot_r, dcy + dot_r), fill=(color[0], color[1], color[2], 255))
        rd.ellipse((dcx - dot_r // 3, dcy - dot_r // 3, dcx - dot_r // 8, dcy - dot_r // 8), fill=(255, 255, 255, 200))
        # 标题/副标题条
        tx = rx0 + int(rh * 0.95)
        th = int(rh * 0.20)
        rd.rounded_rectangle((tx, dcy - int(rh * 0.26), tx + int((rx1 - rx0) * w_title), dcy - int(rh * 0.26) + th), radius=th // 2, fill=(255, 255, 255, 220))
        sh = int(rh * 0.13)
        rd.rounded_rectangle((tx, dcy + int(rh * 0.08), tx + int((rx1 - rx0) * w_sub), dcy + int(rh * 0.08) + sh), radius=sh // 2, fill=(255, 255, 255, 96))
        # 右侧进度胶囊
        bw = int((rx1 - rx0) * 0.20)
        bx1 = rx1 - int(rh * 0.36)
        bx0 = bx1 - bw
        bh = int(rh * 0.11)
        by = dcy - bh // 2
        rd.rounded_rectangle((bx0, by, bx1, by + bh), radius=bh // 2, fill=(255, 255, 255, 52))
        rd.rounded_rectangle((bx0, by, bx0 + int(bw * bar_frac), by + bh), radius=bh // 2, fill=(color[0], color[1], color[2], 235))

    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=W * 0.012))
    base = Image.alpha_composite(base, glow_layer)
    base = Image.alpha_composite(base, row_layer)

    # 5. 输出（不透明 RGB）
    final = base.convert("RGB").resize((S, S), Image.LANCZOS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    final.save(OUT, format="PNG", optimize=True)
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
