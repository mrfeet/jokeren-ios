#!/usr/bin/env python3
"""Turns the raw screens of `capture.sh` into the pictures for the Asset Library in App Store Connect (macOS only).

Usage: python3 AppStore/make_assets.py <folder with raw screens> <output folder>
Needs Pillow. Sizes: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/
and .../creative-assets-specifications. Every picture is checked at the end.
"""
import math
import pathlib
import sys
from concurrent.futures import ProcessPoolExecutor

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

SERIF = "/System/Library/Fonts/NewYork.ttf"
FELT, FELT_DARK = (34, 128, 88), (6, 44, 29)
GOLD, PURPLE = (242, 194, 79), (107, 43, 181)

LANGUAGES = {"nl": "nl-NL", "en": "en-US"}
SHOTS = [
    ("table", "Zin in een\npotje Jokeren?", "Fancy a round\nof Jokeren?"),
    ("goDown", "Leg sets en rijen\nen kom uit", "Lay sets and runs\nto go down"),
    ("fits", "Zie meteen waar\nje kaart past", "See right away where\nyour card fits"),
    ("joker", "Ruil slim\nje jokers", "Swap jokers\nat the right time"),
    ("online", "Speel online\nvia Game Center", "Play online through\nGame Center"),
    ("setup", "Speel met\nje eigen regels", "Play by\nyour own rules"),
    ("rules", "Leer het spel\nmet voorbeelden", "Learn the game\nwith examples"),
    ("win", "Win en vier het\nmet vuurwerk", "Win and celebrate\nwith fireworks"),
]
# Folder, size, width of the device as part of the picture, corner radius and bezel (parts of the screen width).
DEVICES = {
    "iphone-6.3": ((1206, 2622), 0.80, 0.150, 0.026),
    "iphone-6.9": ((1320, 2868), 0.80, 0.143, 0.024),
    "ipad-13": ((2064, 2752), 0.83, 0.030, 0.028),
}
# Name, size, safe area (x, y, width, height) in which everything important has to be.
CREATIVE = [
    ("header-21x9", (3840, 1646), (1097, 493, 1646, 661)),
    ("search-results-3x2", (3840, 2560), (836, 765, 2168, 1030)),
    ("universal-16x9", (5244, 2950), (1921, 660, 1402, 962)),
]


def font(path, size, weight):
    f = ImageFont.truetype(path, size)
    axes = f.get_variation_axes()
    # A small optical size keeps the thin strokes readable in the small pictures of the store.
    f.set_variation_by_axes([{b"Weight": weight, b"Optical Size": 28}.get(a["name"], a["default"]) for a in axes])
    return f


def felt(size, center=(0.5, 0.3)):
    """Green felt with light from above."""
    small = Image.new("RGB", (240, max(1, 240 * size[1] // size[0])))
    w, h = small.size
    reach = math.hypot(w, h) * 0.75
    px = small.load()
    for y in range(h):
        for x in range(w):
            t = min(1, math.hypot(x - center[0] * w, y - center[1] * h) / reach)
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(FELT, FELT_DARK))
    big = small.resize(size, Image.Resampling.BICUBIC)
    # A little noise: otherwise the slow gradient shows bands.
    noise = Image.effect_noise(size, 3).convert("RGB")
    return ImageChops.add(big, noise, scale=1, offset=-128)


def rounded(size, radius):
    big = Image.new("L", (size[0] * 2, size[1] * 2), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size[0] * 2 - 1, size[1] * 2 - 1), radius * 2, fill=255)
    return big.resize(size, Image.Resampling.LANCZOS)


def shadow(canvas, mask, at, blur, offset, strength):
    layer = Image.new("L", canvas.size, 0)
    layer.paste(mask, (at[0], at[1] + offset))
    layer = layer.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: round(v * strength))
    canvas.paste((0, 0, 0), (0, 0), layer)


def screenshot(job):
    raw, out, device, lang, number = job
    name, dutch, english = SHOTS[number]
    size, part, radius, bezel = DEVICES[device]
    w, h = size
    canvas = felt(size)

    screen = Image.open(raw / f"{device}-{lang}-{name}.png").convert("RGB")
    assert screen.size == size, (screen.size, size)
    if device.startswith("iphone"):
        # The simulator does not always draw the Dynamic Island; on a phone it is always there.
        middle = w // 2
        ImageDraw.Draw(screen).rounded_rectangle((middle - 142, 42, middle + 141, 151), 55, fill=(0, 0, 0))
    else:
        # Under a sheet iPadOS still shows the resize handle of the window; the other corner is the same without it.
        corner = screen.crop((0, h - 64, 72, h)).transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        screen.paste(corner, (w - 72, h - 64))
    sw = round(w * part)
    sh = round(sw * h / w)
    edge = round(sw * bezel)
    margin = round(h * 0.026)
    left, top = (w - sw) // 2, h - margin - edge - sh
    outer = rounded((sw + 2 * edge, sh + 2 * edge), round(sw * radius) + edge)
    shadow(canvas, outer, (left - edge, top - edge), w // 40, w // 60, 0.55)
    canvas.paste((92, 98, 96), (left - edge, top - edge), outer)
    rim = max(3, w // 400)
    inner = rounded((sw + 2 * (edge - rim), sh + 2 * (edge - rim)), round(sw * radius) + edge - rim)
    canvas.paste((10, 11, 11), (left - edge + rim, top - edge + rim), inner)
    canvas.paste(screen.resize((sw, sh), Image.Resampling.LANCZOS), (left, top), rounded((sw, sh), round(sw * radius)))

    text = dutch if lang == "nl" else english
    space = top - edge
    draw = ImageDraw.Draw(canvas)
    points = round(space * (0.27 if device.startswith("iphone") else 0.29))
    while True:
        f = font(SERIF, points, 700)
        box = draw.multiline_textbbox((0, 0), text, font=f, align="center", spacing=points * 0.16)
        if box[2] - box[0] <= w * 0.9:
            break
        points -= 2
    # From the baselines and not from the box, so that the headings line up in all pictures.
    for line, words in enumerate(text.split("\n")):
        y = space * 0.56 + (line - 0.5) * points * 1.2 + points * 0.33
        draw.text((w / 2, y), words, font=f, fill=GOLD, anchor="ms")

    target = out / LANGUAGES[lang] / device
    target.mkdir(parents=True, exist_ok=True)
    canvas.save(target / f"{number + 1:02}-{name}-{device}-{lang}.jpg", quality=94, subsampling=0)


def joker(art):
    """The joker of the app icon, with a star."""
    card = Image.open(art / "card-joker.png").convert("RGBA")
    w, h = card.size
    # Cover the picture in the middle with the color of the card at that height.
    colors = card.crop((w // 8, 0, w // 8 + 1, h)).resize((round(w * 0.6), h))
    box = (0, round(h * 0.25), colors.width, round(h * 0.8))
    card.paste(colors.crop(box), (round(w * 0.2), box[1]))
    big = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    draw = ImageDraw.Draw(big)
    for dx, dy, color in ((8, 16, PURPLE), (0, 0, GOLD)):
        r, cx, cy = w * 0.62, w * 1.02 + dx, h * 1.12 + dy
        draw.polygon([(cx + (r if i % 2 == 0 else r * 0.4) * math.sin(i * math.pi / 5),
                       cy - (r if i % 2 == 0 else r * 0.4) * math.cos(i * math.pi / 5)) for i in range(10)], fill=color)
    card.alpha_composite(big.resize((w, h), Image.Resampling.LANCZOS))
    return card


def lay(canvas, card, center, height, angle, dim=0.0, blur=0):
    """Puts a card on the felt, turned, with its shadow."""
    card = card.resize((round(card.width * height / card.height), round(height)), Image.Resampling.LANCZOS)
    if dim:
        card = Image.merge("RGBA", (*[c.point(lambda v: round(v * (1 - dim))) for c in card.split()[:3]], card.getchannel("A")))
    # Premultiplied, so that no dark or light edge appears while turning.
    turned = card.convert("RGBa").rotate(-angle, Image.Resampling.BICUBIC, expand=True)
    if blur:
        pad = Image.new("RGBa", (turned.width + 6 * blur, turned.height + 6 * blur))
        pad.paste(turned, (3 * blur, 3 * blur))
        turned = pad.filter(ImageFilter.GaussianBlur(blur))
    turned = turned.convert("RGBA")
    at = (round(center[0] - turned.width / 2), round(center[1] - turned.height / 2))
    shadow(canvas, turned.getchannel("A"), at, round(height / 28), round(height / 45), 0.5)
    canvas.paste(turned, at, turned)


def creative(job):
    raw, out, number = job
    name, size, (x, y, sw, sh) = CREATIVE[number]
    art = raw / "art"
    load = lambda n: Image.open(art / f"{n}.png").convert("RGBA")
    cx, cy = x + sw / 2, y + sh / 2
    canvas = felt(size, (cx / size[0], cy / size[1]))
    w, h = size

    # Around it: cards that may be cut off or covered.
    unit = min(h * 0.42, w * 0.2)
    for card, px, py, angle in [
        ("back-classic", 0.02, 0.16, -24), ("card-AS", 0.075, 0.80, -20), ("card-AD", 0.155, 0.90, -6),
        ("back-waves", 0.21, 0.05, 14), ("back-jokerStar", 0.80, 0.03, -12), ("card-AC", 0.86, 0.90, 12),
        ("back-classic", 0.94, 0.78, 28), ("back-diamonds", 0.985, 0.20, 18),
    ]:
        lay(canvas, load(card), (px * w, py * h), unit, angle, dim=0.42, blur=max(2, w // 640))

    # In the safe area: a run in which the joker is the ten.
    cards = [load("card-7H"), load("card-8H"), load("card-9H"), joker(art)]
    step = 13
    # A fan turns around a point below the cards; the height follows from the space there is.
    ratio = cards[0].width / cards[0].height
    pivot = 1.55
    outer = math.radians(1.5 * step)
    low = pivot * math.cos(outer) - 0.5 * math.cos(outer) - ratio / 2 * math.sin(outer)
    high = pivot + 0.5
    height = min(sh / (high - low), sw / (2 * ((pivot + 0.5) * math.sin(outer) + ratio / 2 * math.cos(outer)))) * 0.98
    base = cy + (high + low) / 2 * height
    for i, card in enumerate(cards):
        a = (i - 1.5) * step
        lay(canvas, card, (cx + math.sin(math.radians(a)) * pivot * height, base - math.cos(math.radians(a)) * pivot * height),
            height, a)
    for lang, folder in LANGUAGES.items():
        target = out / folder / "creative"
        target.mkdir(parents=True, exist_ok=True)
        canvas.save(target / f"{name}-{lang}.png", optimize=False)


def check(out):
    wanted = {f"{folder}/{device}/{i + 1:02}-{shot[0]}-{device}-{lang}.jpg": DEVICES[device][0]
              for lang, folder in LANGUAGES.items() for device in DEVICES for i, shot in enumerate(SHOTS)}
    wanted |= {f"{folder}/creative/{name}-{lang}.png": size for lang, folder in LANGUAGES.items() for name, size, _ in CREATIVE}
    for path, size in wanted.items():
        with Image.open(out / path) as im:
            im.load()
            assert im.size == size and im.mode == "RGB", (path, im.size, im.mode)
    print(f"{len(wanted)} pictures, all with the right size and without transparency")


def main():
    raw, out = map(pathlib.Path, sys.argv[1:3])
    with ProcessPoolExecutor(4) as pool:
        list(pool.map(screenshot, [(raw, out, d, l, n) for d in DEVICES for l in LANGUAGES for n in range(len(SHOTS))]))
        list(pool.map(creative, [(raw, out, n) for n in range(len(CREATIVE))]))
    check(out)


if __name__ == "__main__":
    main()
