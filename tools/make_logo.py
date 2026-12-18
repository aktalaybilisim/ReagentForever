"""Reagent Forever logo in the Forever family style (matching Bag, Portal, Docks and Navigator Forever):
REAGENT above, the glowing blue / gold medallion with a mortar full of crafting materials in the center, and FOREVER
below. A roll of cloth, a blue crystal, a herb and a bar of metal rise from the mortar. Drawn purely in code (PIL).

    python tools/make_logo.py

Outputs:
    media/ReagentForever_logo.png       800x800 full logo
    media/ReagentForever_logo-400.png   400x400 logo
    ReagentForever/Media/Logo.tga       128x128 in-game icon (emblem only)
    media/icon_preview.png              256x256 zoomed icon preview
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "media")
S = 4
W = 400 * S
FONTS = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts")
CX, CY, R = 200, 206, 104


def P(v):
    return v * S


def font(name, size):
    path = os.path.join(FONTS, name)
    if not os.path.exists(path):
        path = os.path.join(FONTS, "georgia.ttf")
    return ImageFont.truetype(path, P(size))


def solid(color):
    return Image.new("RGB", (W, W), color)


def vgrad(stops, top, bottom):
    img = Image.new("RGB", (1, W))
    for y in range(W):
        t = 0.0 if y <= top else 1.0 if y >= bottom else (y - top) / (bottom - top)
        for i in range(len(stops) - 1):
            p0, c0 = stops[i]
            p1, c1 = stops[i + 1]
            if p0 <= t <= p1:
                k = (t - p0) / (p1 - p0) if p1 > p0 else 0
                img.putpixel((0, y), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)))
                break
    return img.resize((W, W), Image.NEAREST)


def radial(center, radius, inner, outer, power=1.0):
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    cx, cy, rr = center[0] / 400 * small, center[1] / 400 * small, radius / 400 * small
    for y in range(small):
        for x in range(small):
            t = min(1.0, math.hypot(x - cx, y - cy) / rr) ** power
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(inner, outer))
    return img.resize((W, W), Image.BICUBIC)


def blank():
    return Image.new("L", (W, W), 0)


def circle(r, cx=CX, cy=CY):
    m = blank()
    ImageDraw.Draw(m).ellipse((P(cx - r), P(cy - r), P(cx + r), P(cy + r)), fill=255)
    return m


def ell(x0, y0, x1, y1):
    m = blank()
    ImageDraw.Draw(m).ellipse((P(x0), P(y0), P(x1), P(y1)), fill=255)
    return m


def rrect(x0, y0, x1, y1, r):
    m = blank()
    ImageDraw.Draw(m).rounded_rectangle((P(x0), P(y0), P(x1), P(y1)), radius=P(r), fill=255)
    return m


def poly(points):
    m = blank()
    ImageDraw.Draw(m).polygon([(P(x), P(y)) for x, y in points], fill=255)
    return m


def rot_rect(p0, p1, hw):
    (x0, y0), (x1, y1) = p0, p1
    n = math.hypot(x1 - x0, y1 - y0)
    nx, ny = -(y1 - y0) / n * hw, (x1 - x0) / n * hw
    return poly([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)])


def union(*masks):
    out = masks[0]
    for m in masks[1:]:
        out = ImageChops.lighter(out, m)
    return out


def inter(a, b):
    return ImageChops.multiply(a, b)


def minus(a, b):
    return ImageChops.subtract(a, b)


def ring(r_out, r_in, cx=CX, cy=CY):
    return minus(circle(r_out, cx, cy), circle(r_in, cx, cy))


def grow(mask, px):
    return (
        mask.filter(ImageFilter.GaussianBlur(P(px) / 2))
        .point(lambda v: 255 if v > 24 else 0)
        .filter(ImageFilter.GaussianBlur(S / 2))
    )


def blur(mask, px):
    return mask.filter(ImageFilter.GaussianBlur(P(px)))


def put(base, mask, fill, opacity=255):
    if opacity < 255:
        mask = mask.point(lambda v: v * opacity // 255)
    base.paste(fill if isinstance(fill, Image.Image) else solid(fill), (0, 0), mask)


def glow(base, mask, color, strength=1.0):
    layer = Image.new("RGB", (W, W), (0, 0, 0))
    layer.paste(solid(color), (0, 0), mask.point(lambda v: min(255, int(v * strength))))
    return ImageChops.screen(base, layer)


def drop_shadow(base, mask, dy=4, size=5, opacity=190):
    sh = ImageChops.offset(blur(mask, size), 0, round(P(dy)))
    put(base, sh, (0, 0, 0), opacity)


GOLD_EDGE = [(0, (255, 232, 150)), (1, (136, 86, 24))]

# ---------------- background & Forever medallion ----------------
img = radial((200, 190), 300, (40, 36, 48), (6, 6, 9), power=1.2)
img = glow(img, blur(circle(R + 30), 26), (20, 75, 155), 0.55)

drop_shadow(img, circle(R + 2), dy=6, size=8, opacity=200)
img = glow(img, blur(ring(R + 6, R - 8), 7), (80, 185, 255), 1.0)
put(img, circle(R + 1), (10, 18, 34))
put(img, ring(R + 1, R - 2), vgrad([(0, (255, 238, 176)), (1, (140, 92, 26))], P(CY - R), P(CY + R)))
put(img, ring(R - 2, R - 15), vgrad([(0, (200, 236, 255)), (0.4, (92, 160, 236)), (1, (22, 52, 118))], P(CY - R), P(CY + R)))
img = glow(img, blur(ring(R - 4, R - 13), 2), (90, 190, 255), 0.6)

dots = blank()
dd = ImageDraw.Draw(dots)
for i in range(16):
    a = math.radians(i * 22.5)
    x, y = CX + (R - 8.5) * math.cos(a), CY + (R - 8.5) * math.sin(a)
    big = 3.4 if i % 4 == 0 else 2.2
    dd.polygon(
        [
            (P(x + big * math.cos(a)), P(y + big * math.sin(a))),
            (P(x - big * 0.6 * math.sin(a)), P(y + big * 0.6 * math.cos(a))),
            (P(x - big * math.cos(a)), P(y - big * math.sin(a))),
            (P(x + big * 0.6 * math.sin(a)), P(y - big * 0.6 * math.cos(a))),
        ],
        fill=255,
    )
put(img, grow(dots, 1), (40, 24, 6))
put(img, dots, vgrad([(0, (255, 240, 180)), (1, (196, 140, 50))], P(CY - R), P(CY + R)))
put(img, ring(R - 15, R - 19), vgrad([(0, (255, 236, 170)), (1, (150, 100, 30))], P(CY - R), P(CY + R)))
put(img, circle(R - 19), radial((CX, CY - 16), R - 10, (55, 128, 225), (10, 24, 64), power=0.95))
img = glow(img, blur(ring(R - 19, R - 27), 3), (110, 200, 255), 0.7)


# ---------------- the mortar and its materials ----------------
BX = CX
MOUTH_Y = 196
UPPER = rrect(-10, -10, 410, MOUTH_Y, 0)
LOWER = rrect(-10, MOUTH_Y, 410, 410, 0)

img = glow(img, blur(circle(78, BX, CY), 18), (240, 175, 60), 0.5)

mouth_out = ell(BX - 78, MOUTH_Y - 17, BX + 78, MOUTH_Y + 17)
mouth_in = ell(BX - 67, MOUTH_Y - 11, BX + 67, MOUTH_Y + 11)
drop_shadow(img, mouth_out, dy=3, size=4, opacity=200)
put(img, grow(mouth_out, 2.4), (28, 20, 10))
put(img, inter(minus(mouth_out, mouth_in), UPPER), vgrad([(0, (236, 190, 88)), (1, (140, 90, 28))], P(MOUTH_Y - 17), P(MOUTH_Y)))
put(img, mouth_in, radial((BX, MOUTH_Y + 8), 66, (8, 7, 10), (44, 36, 34), power=0.8))
CLIP = union(UPPER, mouth_in)  # what rises out of the mortar is cut off where it goes in


def shape(base, mask, fill, rim=(24, 16, 8), width=1.8):
    drop_shadow(base, mask, dy=2, size=2.5, opacity=170)
    put(base, grow(mask, width), rim)
    put(base, mask, fill)


# the pestle, leaning out to the right
p0, p1 = (BX + 18, 202), (BX + 78, 108)
pestle = inter(union(rot_rect(p0, p1, 7.5), circle(12.5, p1[0], p1[1])), CLIP)
shape(img, pestle, vgrad([(0, (255, 236, 160)), (0.5, (226, 166, 62)), (1, (130, 80, 22))], P(96), P(200)), (44, 24, 6), 2.2)
put(img, inter(rot_rect((p0[0] - 3, p0[1] - 2), (p1[0] - 3, p1[1] - 2), 1.7), pestle), (255, 252, 224), 170)

# a roll of cloth (back left)
c0, c1 = (BX - 30, 206), (BX - 60, 134)
cloth = inter(rot_rect(c0, c1, 15), CLIP)
end = ell(c1[0] - 16, c1[1] - 11, c1[0] + 16, c1[1] + 11)
shape(img, union(cloth, end), vgrad([(0, (206, 120, 232)), (1, (84, 30, 122))], P(122), P(204)), (34, 8, 48))
put(img, inter(rot_rect((c0[0] - 7, c0[1]), (c1[0] - 7, c1[1]), 2.2), cloth), (240, 190, 255), 120)
put(img, end, radial((c1[0] - 4, c1[1] - 3), 20, (236, 176, 250), (126, 56, 164)))
for k, rr in enumerate((0.72, 0.44, 0.18)):
    o = ell(c1[0] - 16 * rr, c1[1] - 11 * rr, c1[0] + 16 * rr, c1[1] + 11 * rr)
    i = ell(c1[0] - 16 * rr + 1.5, c1[1] - 11 * rr + 1.3, c1[0] + 16 * rr - 1.5, c1[1] + 11 * rr - 1.3)
    put(img, minus(o, i) if k < 2 else o, (84, 28, 116), 230)
band = inter(rot_rect((c1[0] + 11, c1[1] + 26), (c1[0] + 15, c1[1] + 36), 16.5), CLIP)
put(img, grow(band, 0.8), (70, 40, 8))
put(img, band, vgrad(GOLD_EDGE, P(156), P(176)))

# a bar of metal (front right)
bar_top = inter(poly([(BX + 16, 176), (BX + 48, 162), (BX + 64, 172), (BX + 32, 187)]), CLIP)
bar_front = inter(poly([(BX + 16, 176), (BX + 32, 187), (BX + 36, 214), (BX + 14, 206)]), CLIP)
bar_side = inter(poly([(BX + 32, 187), (BX + 64, 172), (BX + 70, 196), (BX + 36, 214)]), CLIP)
bar = union(bar_top, bar_front, bar_side)
shape(img, bar, (150, 164, 178), (22, 26, 32))
put(img, bar_top, vgrad([(0, (248, 252, 255)), (1, (182, 198, 212))], P(162), P(187)))
put(img, bar_front, vgrad([(0, (170, 186, 200)), (1, (84, 98, 114))], P(176), P(208)))
put(img, bar_side, vgrad([(0, (128, 144, 160)), (1, (58, 70, 86))], P(172), P(208)))

# a blue crystal (middle, the tallest)
g = [(BX + 2, 104), (BX + 19, 128), (BX + 16, 204), (BX - 14, 204), (BX - 16, 130)]
crystal = inter(poly(g), CLIP)
shape(img, crystal, vgrad([(0, (214, 250, 255)), (0.5, (84, 178, 250)), (1, (22, 74, 190))], P(104), P(200)), (10, 28, 72), 2.2)
put(img, inter(poly([(BX + 2, 104), (BX + 19, 128), (BX + 16, 204), (BX + 6, 204), (BX + 6, 134)]), CLIP), (14, 60, 170), 110)
put(img, inter(poly([(BX + 2, 104), (BX - 16, 130), (BX - 4, 135)]), CLIP), (255, 255, 255), 130)
put(img, inter(rot_rect((BX - 4, 136), (BX - 3, 200), 1.1), crystal), (236, 252, 255), 170)
img = glow(img, blur(crystal, 5), (90, 190, 255), 0.5)


# a herb: two leaves and a bud in front of the cloth
def leaf(base, x0, y0, x1, y1, w):
    n = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / n, (y1 - y0) / n
    left, right = [], []
    for k in range(25):
        t = k / 24
        b = math.sin(math.pi * t ** 0.8) * w
        px, py = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
        left.append((px - uy * b, py + ux * b))
        right.append((px + uy * b, py - ux * b))
    m = inter(poly(left + right[::-1]), CLIP)
    shape(base, m, vgrad([(0, (206, 250, 120)), (1, (36, 120, 40))], P(min(y0, y1)), P(max(y0, y1))), (12, 44, 14), 1.7)
    put(base, inter(rot_rect((x0, y0), (x0 + (x1 - x0) * 0.88, y0 + (y1 - y0) * 0.88), 0.9), m), (232, 255, 190), 190)


leaf(img, BX - 24, 206, BX - 30, 146, 10)
leaf(img, BX - 34, 206, BX - 72, 168, 9.5)
leaf(img, BX - 14, 206, BX - 8, 160, 8)

# the bowl, its foot and its rim
foot = union(rrect(BX - 42, 282, BX + 42, 300, 7), poly([(BX - 24, 264), (BX + 24, 264), (BX + 34, 288), (BX - 34, 288)]))
drop_shadow(img, foot, dy=5, size=6, opacity=230)
put(img, grow(foot, 3.0), (28, 18, 8))
put(img, grow(foot, 1.6), vgrad(GOLD_EDGE, P(264), P(300)))
put(img, foot, vgrad([(0, (108, 92, 84)), (1, (44, 34, 32))], P(264), P(300)))
bowl = union(inter(ell(BX - 78, 110, BX + 78, 282), LOWER), inter(mouth_out, LOWER))
bowl = minus(bowl, inter(mouth_in, LOWER))
drop_shadow(img, bowl, dy=6, size=7, opacity=235)
put(img, grow(bowl, 3.2), (28, 18, 8))
put(img, grow(bowl, 1.8), vgrad(GOLD_EDGE, P(MOUTH_Y), P(284)))
put(img, bowl, vgrad([(0, (150, 132, 122)), (0.5, (98, 82, 76)), (1, (44, 34, 34))], P(MOUTH_Y), P(284)))
put(img, bowl, radial((BX - 30, 216), 84, (206, 188, 174), (52, 42, 42), power=1.1), 120)
lip_front = inter(minus(mouth_out, mouth_in), LOWER)
put(img, lip_front, vgrad([(0, (255, 232, 142)), (1, (176, 116, 34))], P(MOUTH_Y), P(MOUTH_Y + 17)))
belt = inter(minus(ell(BX - 86, 190, BX + 86, 250), ell(BX - 86, 180, BX + 86, 240)), inter(ell(BX - 78, 110, BX + 78, 282), LOWER))
put(img, grow(belt, 0.9), (40, 22, 6))
put(img, belt, vgrad(GOLD_EDGE, P(214), P(250)))

# the sapphire of the Forever emblems
seat = circle(15, BX, 246)
drop_shadow(img, seat, dy=3, size=3, opacity=220)
put(img, grow(seat, 1.9), (38, 20, 6))
put(img, seat, vgrad([(0, (255, 246, 194)), (0.5, (242, 192, 74)), (1, (146, 92, 22))], P(231), P(261)))
gem = poly([(BX, 235.5), (BX + 10.5, 246), (BX, 256.5), (BX - 10.5, 246)])
put(img, grow(gem, 1.3), (20, 40, 82))
put(img, gem, radial((BX - 2, 243), 12, (226, 252, 255), (36, 122, 245), power=0.9))
img = glow(img, blur(gem, 3.4), (110, 225, 255), 1.1)

# sparkles
spark = blank()
sp = ImageDraw.Draw(spark)
for (x, y, r) in [(BX - 34, 122, 1.6), (BX + 30, 118, 1.4), (BX + 46, 146, 1.2), (BX - 88, 156, 1.3), (BX + 2, 108, 1.6),
                  (BX + 92, 176, 1.4), (BX + 24, 148, 1.0)]:
    sp.ellipse((P(x - r), P(y - r), P(x + r), P(y + r)), fill=255)
img = glow(img, blur(spark, 1.6), (200, 236, 255), 1.5)
img = glow(img, spark, (255, 255, 255), 1.0)

emblem = img.copy()


# ---------------- Forever typography ----------------
TITLE_FONT = "FELIXTI.TTF"
WEIGHT = 1.2
SPACING = 3


def title(base, word, baseline, big, small, max_width=372):
    stroke = round(P(WEIGHT))
    while True:
        fb, fs = font(TITLE_FONT, big), font(TITLE_FONT, small)
        width = fb.getlength(word[0]) + fs.getlength(word[1:]) + P(SPACING) * (len(word) - 1) + 2 * stroke
        if width <= P(max_width):
            break
        big, small = big * 0.97, small * 0.97
    m = blank()
    d = ImageDraw.Draw(m)
    x = (W - width) / 2 + stroke
    for i, ch in enumerate(word):
        f = fb if i == 0 else fs
        d.text((x, P(baseline)), ch, font=f, fill=255, anchor="ls", stroke_width=stroke, stroke_fill=255)
        x += f.getlength(ch) + P(SPACING)
    cap_top = P(baseline) + fb.getbbox(word[0], anchor="ls")[1]
    outer = grow(m, 5)
    drop_shadow(base, outer, dy=4, size=4, opacity=230)
    put(base, outer, (26, 14, 4))
    put(base, grow(m, 2.2), vgrad([(0, (255, 226, 140)), (1, (120, 74, 18))], cap_top, P(baseline)))
    fill = vgrad(
        [(0, (255, 252, 226)), (0.42, (250, 214, 110)), (0.55, (214, 156, 52)), (1, (150, 90, 22))],
        cap_top,
        P(baseline),
    )
    put(base, m, fill)
    shine = ImageChops.subtract(m, ImageChops.offset(m, 0, round(P(1.6))))
    put(base, shine, (255, 255, 240), 150)


title(img, "REAGENT", 92, 62, 54)
title(img, "FOREVER", 362, 62, 54)

os.makedirs(MEDIA, exist_ok=True)
img.resize((800, 800), Image.LANCZOS).save(os.path.join(MEDIA, "ReagentForever_logo.png"), optimize=True)
img.resize((400, 400), Image.LANCZOS).save(os.path.join(MEDIA, "ReagentForever_logo-400.png"), optimize=True)


def write_tga(path, image):
    rgba = image.convert("RGBA")
    w, h = rgba.size
    header = bytearray(18)
    header[2] = 2
    header[12:14] = w.to_bytes(2, "little")
    header[14:16] = h.to_bytes(2, "little")
    header[16] = 32
    header[17] = 0x28
    r, g, b, a = rgba.split()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(bytes(header) + Image.merge("RGBA", (b, g, r, a)).tobytes())


half = R + 16
box = tuple(round(P(v)) for v in (CX - half, CY - half - 4, CX + half, CY + half - 4))
icon = emblem.crop(box).resize((128, 128), Image.LANCZOS)
write_tga(os.path.join(ROOT, "ReagentForever", "Media", "Logo.tga"), icon)
icon.resize((256, 256), Image.NEAREST).save(os.path.join(MEDIA, "icon_preview.png"))
