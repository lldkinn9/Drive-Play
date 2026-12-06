"""Drive Play アプリアイコン生成スクリプト（Pillow 使用・無料）

使い方:
    python scripts/generate_app_icon.py [出力先PNGパス]
既定の出力先: DrivePlay/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png

- 1024x1024 / RGB（App Icon はアルファ不可）
- 2048 で描画して LANCZOS で縮小（アンチエイリアス）
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

FINAL = 1024
S = 2048  # 作業解像度


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def diagonal_gradient(size, c1, c2):
    """左上 c1 → 右下 c2 の対角グラデーション"""
    w, h = size
    small = Image.new("RGB", (256, 256))
    px = small.load()
    for y in range(256):
        for x in range(256):
            t = (x + y) / (2 * 255)
            px[x, y] = lerp(c1, c2, t)
    return small.resize((w, h), Image.BICUBIC)


def rounded_triangle_mask(size, points, radius):
    """角丸三角形のマスク（多角形を内側に縮めて太線で角を丸める）"""
    mask = Image.new("L", size, 0)
    d = ImageDraw.Draw(mask)
    cx = sum(p[0] for p in points) / 3
    cy = sum(p[1] for p in points) / 3
    # 角丸半径の分だけ重心方向へ縮小した三角形
    inner = []
    for (x, y) in points:
        dx, dy = x - cx, y - cy
        dist = math.hypot(dx, dy)
        k = (dist - radius * 2.0) / dist
        inner.append((cx + dx * k, cy + dy * k))
    d.polygon(inner, fill=255)
    d.line(inner + [inner[0]], fill=255, width=int(radius * 2), joint="curve")
    for (x, y) in inner:
        d.ellipse([x - radius, y - radius, x + radius, y + radius], fill=255)
    return mask


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    default_out = os.path.join(
        root, "DrivePlay", "Resources", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png"
    )
    out_path = sys.argv[1] if len(sys.argv) > 1 else default_out

    # 背景: 深いネイビー → インディゴ
    img = diagonal_gradient((S, S), (10, 14, 32), (36, 28, 92))

    # 背景の柔らかな光
    glow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(glow).ellipse([S * 0.18, S * 0.12, S * 0.92, S * 0.86], fill=150)
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.12))
    img = Image.composite(diagonal_gradient((S, S), (40, 90, 200), (120, 60, 220)), img, glow)

    # 外周リング（ディスク/ドライブを想起）
    ring = Image.new("L", (S, S), 0)
    rd = ImageDraw.Draw(ring)
    m = S * 0.16
    rd.ellipse([m, m, S - m, S - m], outline=255, width=int(S * 0.028))
    ring = ring.filter(ImageFilter.GaussianBlur(2))
    ring_color = Image.new("RGB", (S, S), (150, 200, 255))
    img = Image.composite(ring_color, img, ring.point(lambda v: int(v * 0.45)))

    # 再生ボタン（角丸三角形・シアン→バイオレットのグラデーション）
    cx, cy = S * 0.535, S * 0.5
    r = S * 0.25
    pts = [
        (cx - r * 0.62, cy - r),
        (cx - r * 0.62, cy + r),
        (cx + r * 1.0, cy),
    ]
    tri_mask = rounded_triangle_mask((S, S), pts, S * 0.035)

    # ドロップシャドウ
    shadow = tri_mask.filter(ImageFilter.GaussianBlur(S * 0.02))
    shadow = shadow.transform((S, S), Image.AFFINE, (1, 0, 0, 0, 1, -S * 0.012))
    img = Image.composite(Image.new("RGB", (S, S), (5, 6, 18)), img, shadow.point(lambda v: int(v * 0.6)))

    tri_fill = diagonal_gradient((S, S), (90, 230, 255), (170, 110, 255))
    img = Image.composite(tri_fill, img, tri_mask)

    final = img.resize((FINAL, FINAL), Image.LANCZOS).convert("RGB")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    final.save(out_path, "PNG", optimize=True)
    print(f"saved: {out_path} ({final.size[0]}x{final.size[1]}, mode={final.mode})")


if __name__ == "__main__":
    main()
