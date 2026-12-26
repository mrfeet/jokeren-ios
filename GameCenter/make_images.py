#!/usr/bin/env python3
"""Draws the pictures of the achievements as SVG and turns them into JPEG files of 1024 x 1024 (macOS only).

Usage: python3 GameCenter/make_images.py
Game Center shows a picture as a circle, so everything important stays inside the gold ring.
"""
import math
import pathlib
import subprocess
import tempfile

OUT = pathlib.Path(__file__).parent / "images"
GOLD, DARK_GOLD, RED, INK, PURPLE = "#F2C14E", "#C8922A", "#C62828", "#1E1E1E", "#7B3FA0"
HEART = "M0 34C-52 -4 -38 -40 -16 -40C-4 -40 0 -28 0 -22C0 -28 4 -40 16 -40C38 -40 52 -4 0 34Z"
SPADE = "M0 -42C52 0 36 28 14 26C8 25 4 20 3 16C4 30 8 36 14 40L-14 40C-8 36 -4 30 -3 16C-4 20 -8 25 -14 26C-36 28 -52 0 0 -42Z"


def text(x, y, size, value, fill=INK):
    return (f'<text x="{x}" y="{y}" font-family="Georgia" font-weight="bold" font-size="{size}" '
            f'text-anchor="middle" fill="{fill}">{value}</text>')


def star(x, y, r, fill=GOLD, inner=0.42):
    points = [(x + (r if i % 2 == 0 else r * inner) * math.sin(i * math.pi / 5),
               y - (r if i % 2 == 0 else r * inner) * math.cos(i * math.pi / 5)) for i in range(10)]
    return f'<polygon points="{" ".join(f"{a:.1f},{b:.1f}" for a, b in points)}" fill="{fill}"/>'


def card(x, y, angle=0, scale=1.0, rank="A", suit="heart", pivot=0):
    """A card of 200 x 284 around (x, y), turned around a point `pivot` below its center."""
    if suit == "joker":
        face = star(0, 6, 82, PURPLE) + star(-70, -108, 20, PURPLE) + star(70, 108, 20, PURPLE)
    else:
        color = RED if suit == "heart" else INK
        path = HEART if suit == "heart" else SPADE
        face = (text(-62, -82, 62, rank, color) + f'<path d="{path}" transform="translate(-62 -40) scale(.55)" fill="{color}"/>'
                + f'<path d="{path}" transform="translate(16 40) scale(1.7)" fill="{color}"/>')
    return (f'<g transform="translate({x} {y}) rotate({angle} 0 {pivot}) scale({scale})">'
            f'<rect x="-94" y="-134" width="200" height="284" rx="24" fill="#000" opacity=".28"/>'
            f'<rect x="-100" y="-142" width="200" height="284" rx="24" fill="#FFFDF6" stroke="#CFC8B4" stroke-width="3"/>{face}</g>')


def fan(ranks, spread, x=512, y=470, scale=1.25, pivot=420, suit="heart"):
    middle = (len(ranks) - 1) / 2
    return "".join(card(x, y, (i - middle) * spread, scale, rank, suit, pivot) for i, rank in enumerate(ranks))


BOLT = f'<polygon points="590,190 370,560 500,560 430,840 680,440 545,440" fill="{GOLD}" stroke="#7A5310" stroke-width="12" stroke-linejoin="round"/>'
CUP = (f'<path d="M330 330C210 320 230 520 400 530M694 330C814 320 794 520 624 530" fill="none" stroke="{DARK_GOLD}" stroke-width="34"/>'
       f'<path d="M330 270H694C694 480 640 590 548 612V700H640V760H384V700H476V612C384 590 330 480 330 270Z" fill="{GOLD}"/>'
       + star(512, 420, 84, "#FFF6DC"))
CROWN = (f'<path d="M262 690L222 370L390 510L512 290L634 510L802 370L762 690Z" fill="{GOLD}"/>'
         f'<rect x="262" y="710" width="500" height="60" rx="16" fill="{DARK_GOLD}"/>'
         + "".join(f'<circle cx="{x}" cy="{y}" r="34" fill="#FFF6DC"/>' for x, y in [(222, 352), (512, 268), (802, 352)])
         + f'<path d="{HEART}" transform="translate(512 610) scale(1.5)" fill="{RED}"/>')
TABLE = (f'<circle cx="512" cy="512" r="190" fill="#6B3F1D"/><circle cx="512" cy="512" r="160" fill="#8A5528"/>'
         + "".join(f'<g transform="rotate({a} 512 512)"><circle cx="512" cy="232" r="62" fill="{GOLD}"/>'
                   f'<rect x="474" y="376" width="34" height="50" rx="6" fill="#FFFDF6"/>'
                   f'<rect x="516" y="376" width="34" height="50" rx="6" fill="#FFFDF6"/></g>' for a in (0, 90, 180, 270))
         + star(512, 512, 56))
MASK = ('<path d="M262 452C340 400 440 410 512 452C584 410 684 400 762 452C770 560 700 620 630 600C570 585 540 550 512 530'
        'C484 550 454 585 394 600C324 620 254 560 262 452Z" fill="#17171C"/>'
        '<ellipse cx="402" cy="505" rx="56" ry="32" fill="#FFFDF6"/><ellipse cx="622" cy="505" rx="56" ry="32" fill="#FFFDF6"/>'
        '<circle cx="414" cy="505" r="18" fill="#17171C"/><circle cx="634" cy="505" r="18" fill="#17171C"/>')
COIN = (f'<ellipse cx="512" cy="700" rx="230" ry="70" fill="{DARK_GOLD}"/><ellipse cx="512" cy="670" rx="230" ry="70" fill="{GOLD}"/>'
        f'<circle cx="512" cy="450" r="226" fill="{DARK_GOLD}"/><circle cx="512" cy="450" r="196" fill="{GOLD}"/>'
        + text(512, 528, 220, "51", "#5C3B07"))
SLATE = ('<rect x="262" y="272" width="500" height="480" rx="28" fill="#8A5528"/>'
         '<rect x="302" y="312" width="420" height="400" rx="10" fill="#22302B"/>' + text(512, 600, 330, "0", "#F4F4EC"))
TALLY = "".join(f'<g transform="translate({x} {y})">' + "".join(f'<path d="M{i * 34} 0V130" stroke="#FFF6DC" stroke-width="15" stroke-linecap="round"/>'
                                                                 for i in range(4))
                + f'<path d="M-20 108L122 22" stroke="{GOLD}" stroke-width="15" stroke-linecap="round"/></g>'
                for x, y in [(300, 250), (461, 250), (622, 250)])
WATCH = (f'<rect x="472" y="196" width="80" height="70" rx="14" fill="{DARK_GOLD}"/>'
         f'<rect x="700" y="280" width="70" height="50" rx="12" transform="rotate(45 735 305)" fill="{DARK_GOLD}"/>'
         f'<circle cx="512" cy="532" r="280" fill="{DARK_GOLD}"/><circle cx="512" cy="532" r="240" fill="#FFFDF6"/>'
         + "".join(f'<path d="M512 312V346" stroke="{INK}" stroke-width="12" transform="rotate({a} 512 532)"/>' for a in range(0, 360, 30))
         + text(512, 590, 170, "100", RED))

MOTIFS = {
    "wentDown": fan(["7", "8", "9"], 20, scale=1.45),
    "firstWin": CUP,
    "onlineGame": TABLE,
    "jokerThief": card(512, 512, 0, 1.75, suit="joker") + MASK,
    "longRun": fan(["4", "5", "6", "7", "8", "9", "10"], 12, y=460, scale=1.05, pivot=420, suit="spade"),
    "withoutJoker": card(512, 512, 0, 1.6, suit="joker")
                    + f'<circle cx="512" cy="512" r="262" fill="none" stroke="{RED}" stroke-width="54"/>'
                    f'<path d="M327 327L697 697" stroke="{RED}" stroke-width="54"/>',
    "highStakes": COIN,
    "allAtOnce": fan(["A", "2", "3"], 24, scale=1.35, suit="spade") + BOLT,
    "cleanSlate": SLATE,
    "threeInARow": star(290, 560, 130) + star(734, 560, 130) + star(512, 440, 170),
    "regular": TALLY + text(512, 690, 250, "100", GOLD),
    "champion": CROWN,
    "fullHand": fan(["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "A", "2", "3"], 8.5, y=450, scale=.9, pivot=360),
    "falseStart": WATCH,
}


def svg(motif):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            '<defs><radialGradient id="felt" cx=".5" cy=".4" r=".75"><stop offset="0" stop-color="#23814F"/>'
            '<stop offset="1" stop-color="#0B3B24"/></radialGradient></defs>'
            '<rect width="1024" height="1024" fill="url(#felt)"/>'
            f'<circle cx="512" cy="512" r="470" fill="none" stroke="{GOLD}" stroke-width="22"/>{motif}</svg>')


OUT.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory() as folder:
    for name, motif in MOTIFS.items():
        source = pathlib.Path(folder) / f"{name}.svg"
        source.write_text(svg(motif))
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "92", str(source), "--out", str(OUT / f"{name}.jpg")],
                       check=True, stdout=subprocess.DEVNULL)
