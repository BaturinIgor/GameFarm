#!/usr/bin/env python3
"""Скриншоты App Store с подписями: крупная подпись сверху, под ней кадр игры, фон-градиент.

Кадры - снимки игры 1290x2796 (android.yml, вход store_langs: shots/store/<язык>/<имя>.png).
Что, в каком порядке и с какой подписью - в store_shots.json:
  {"shots": [{"file": "2_walk", "color": "#3f8f3a", "en": "Build your cozy farm", "ru": "..."}, ...]}
Результат: <out>/<locale>/01_<имя>.png, 1290x2796, порядок - как в списке. en -> en-US, ru -> ru.
Нужен Pillow: python3 -m pip install pillow
Запуск: python3 make_store_shots.py <папка со снимками по языкам> <out> [--data store_shots.json]
"""
import argparse, json, os, sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
FONT = os.path.join(ROOT, "godot", "fonts", "Nunito-900.ttf")
W, H = 1290, 2796
SHOT_W = 1080
SHOT_TOP = 600
RADIUS = 64
LOCALE = {"en": "en-US", "ru": "ru"}


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def gradient(top, bottom):
    g = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1)
        g.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize((W, H))


def wrap(draw, text, font, max_w):
    words, lines, cur = text.split(), [], ""
    for w in words:
        test = (cur + " " + w).strip()
        if draw.textlength(test, font=font) <= max_w or not cur:
            cur = test
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def caption_font(draw, text, max_w):
    # Самый крупный кегль, при котором подпись влезает в 2 строки
    for size in range(132, 70, -4):
        font = ImageFont.truetype(FONT, size)
        lines = wrap(draw, text, font, max_w)
        if len(lines) <= 2 and all(draw.textlength(l, font=font) <= max_w for l in lines):
            return font, lines
    return font, lines


def compose(shot_path, text, color):
    base = hex_rgb(color)
    top = tuple(max(0, int(c * 0.55)) for c in base)
    img = gradient(top, base).convert("RGBA")
    draw = ImageDraw.Draw(img)

    # Подпись: белым, с мягкой тенью, по центру над кадром
    font, lines = caption_font(draw, text, W - 140)
    asc, desc = font.getmetrics()
    line_h = asc + desc + 8
    block_h = line_h * len(lines)
    y0 = (SHOT_TOP - block_h) // 2 + 10
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    for i, line in enumerate(lines):
        x = (W - draw.textlength(line, font=font)) / 2
        sd.text((x, y0 + i * line_h + 8), line, font=font, fill=(0, 0, 0, 140))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(10)))
    for i, line in enumerate(lines):
        x = (W - draw.textlength(line, font=font)) / 2
        draw.text((x, y0 + i * line_h), line, font=font, fill=(255, 255, 255, 255))

    # Кадр игры: скруглённые углы, светлая рамка, тень; низ уходит за край
    shot = Image.open(shot_path).convert("RGBA")
    sh = int(shot.height * SHOT_W / shot.width)
    shot = shot.resize((SHOT_W, sh), Image.LANCZOS)
    mask = Image.new("L", (SHOT_W, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, SHOT_W - 1, sh - 1), RADIUS, fill=255)
    x = (W - SHOT_W) // 2
    frame = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    fd = ImageDraw.Draw(frame)
    fd.rounded_rectangle((x - 14, SHOT_TOP - 14, x + SHOT_W + 13, SHOT_TOP + sh + 13), RADIUS + 14, fill=(0, 0, 0, 110))
    img.alpha_composite(frame.filter(ImageFilter.GaussianBlur(22)))
    border = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle((x - 10, SHOT_TOP - 10, x + SHOT_W + 9, SHOT_TOP + sh + 9),
                                             RADIUS + 10, fill=(255, 248, 230, 255))
    img.alpha_composite(border)
    img.paste(shot, (x, SHOT_TOP), mask)
    return img.convert("RGB")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--data", default=os.path.join(HERE, "store_shots.json"))
    a = ap.parse_args()
    data = json.load(open(a.data, encoding="utf-8"))
    for lang, locale in LOCALE.items():
        out_dir = os.path.join(a.out, locale)
        os.makedirs(out_dir, exist_ok=True)
        for n, s in enumerate(data["shots"], 1):
            src = os.path.join(a.src, lang, s["file"] + ".png")
            if not os.path.exists(src):
                sys.exit(f"Нет снимка {src}")
            img = compose(src, s[lang], s["color"])
            img.save(os.path.join(out_dir, f"{n:02d}_{s['file']}.png"), optimize=True)
            print(f"{locale} {n:02d} {s['file']}")


if __name__ == "__main__":
    main()
