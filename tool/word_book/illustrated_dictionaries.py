#!/usr/bin/env python3
"""絵つきの内蔵単語帳を描いて .asodict にまとめる。

    python3 tool/word_book/illustrated_dictionaries.py

assets/words/ に 8 冊書く。

    prefectures_hiragana.asodict   とどうふけん（ひらがな） 47 語
    animals_hiragana.asodict       どうぶつ（ひらがな）
    animals_katakana.asodict       どうぶつ（カタカナ）   同じ絵
    body_hiragana.asodict          からだのなまえ（ひらがな）
    foods_hiragana.asodict         たべもの（ひらがな） 40 語
    foods_katakana.asodict         たべもの（カタカナ） 40 語
    countries_katakana.asodict     せかいのくに（カタカナ） 40 語
    colors_shapes_hiragana.asodict いろとかたち（ひらがな） 24 語

絵はぜんぶこのファイルの中で SVG として描く。既存のイラストは
写していない。都道府県の特色は、下の表に書いた文字の説明
（「りんご」「たこやき」など）から、その場で形を起こしている。
都道府県の輪郭だけは事実なので、Natural Earth（public domain）の
境界を間引いたものを使う（prefecture_shapes.py）。

.asodict の組み方は lib/word/word_book_export.dart と同じ
（words.yaml ＋ images/ の zip）。pack.dart はフォルダから
まとめる道具で、こちらは絵を描くところから持っているので、
zip までここで閉じる。YAML の書き方（引用符の付け方）は
あちらと揃えてある。直したら両方見ること。
"""

import re
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from prefecture_shapes import SHAPES  # noqa: E402
from country_shapes import SHAPES as COUNTRY_SHAPES  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "words"

INK = "#5b4636"  # 輪郭の茶色。真っ黒より幼児向けの絵に合う


# ---------------------------------------------------------------- SVG 部品

def svg(body: str, bg: str) -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400">'
        f'<rect width="400" height="400" fill="{bg}"/>'
        f"{body}</svg>"
    )


def circle(cx, cy, r, fill, stroke=INK, sw=6):
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}"{s}/>'


def ellipse(cx, cy, rx, ry, fill, stroke=INK, sw=6, rotate=0):
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    t = f' transform="rotate({rotate} {cx} {cy})"' if rotate else ""
    return f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{fill}"{s}{t}/>'


def path(d, fill="none", stroke=INK, sw=6, cap="round", join="round", extra=""):
    s = (
        f' stroke="{stroke}" stroke-width="{sw}" stroke-linecap="{cap}"'
        f' stroke-linejoin="{join}"'
        if stroke
        else ""
    )
    return f'<path d="{d}" fill="{fill}"{s}{extra}/>'


def line(x1, y1, x2, y2, stroke=INK, sw=6):
    return path(f"M{x1} {y1} L{x2} {y2}", stroke=stroke, sw=sw)


def rect(x, y, w, h, fill, rx=10, stroke=INK, sw=6):
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}"{s}/>'


def poly(points, fill, stroke=INK, sw=6):
    pts = " ".join(f"{x},{y}" for x, y in points)
    s = (
        f' stroke="{stroke}" stroke-width="{sw}" stroke-linejoin="round"'
        if stroke
        else ""
    )
    return f'<polygon points="{pts}" fill="{fill}"{s}/>'


def eyes(cx=200, cy=205, gap=42, r=9):
    return circle(cx - gap, cy, r, INK, stroke=None) + circle(
        cx + gap, cy, r, INK, stroke=None
    )


def cheeks(cx=200, cy=240, gap=72):
    return ellipse(cx - gap, cy, 17, 11, "#ffb3a7", stroke=None) + ellipse(
        cx + gap, cy, 17, 11, "#ffb3a7", stroke=None
    )


def smile(cx=200, cy=238, w=26):
    return path(f"M{cx - w} {cy} Q{cx} {cy + w * 0.9} {cx + w} {cy}", sw=6)


def leaf(cx, cy, rotate=-30, fill="#58b368"):
    return path(
        f"M{cx} {cy} Q{cx + 26} {cy - 24} {cx + 44} {cy - 6} "
        f"Q{cx + 22} {cy + 12} {cx} {cy} Z",
        fill=fill,
        extra=f' transform="rotate({rotate} {cx} {cy})"',
    )


# ------------------------------------------------- 都道府県の特色の絵
# どれも中心 (0,0) のまわり、だいたい -52..52 に描く。
# 表の説明文から起こした形で、既存の絵は見ていない。

def _fruit(color, stem=True):
    s = circle(0, 12, 40, color)
    if stem:
        s += path("M0 -26 Q4 -44 16 -50", sw=7) + leaf(4, -34)
    return s


def _citrus(color):
    return (
        circle(0, 10, 40, color)
        + circle(0, -32, 9, color)
        + leaf(6, -38)
        + circle(-14, 2, 5, "#ffffff", stroke=None)
        + circle(12, 20, 5, "#ffffff", stroke=None)
    )


def _grapes(color):
    pts = [(-24, -6), (0, -14), (24, -6), (-30, 18), (-8, 12), (16, 14),
           (34, 22), (-16, 36), (8, 38), (-2, 54)]
    s = path("M0 -30 Q2 -46 14 -52", sw=7) + leaf(2, -40)
    s += "".join(circle(x, y, 16, color) for x, y in pts)
    return s


def _bowl(top, bowl="#e4572e", chopsticks=True):
    s = ellipse(0, -8, 48, 17, top)
    s += path("M-50 -6 A50 50 0 0 0 50 -6 Z", fill=bowl)
    s += rect(-24, 40, 48, 10, bowl, rx=4)
    if chopsticks:
        s += line(8, -14, 46, -52, sw=6) + line(22, -12, 56, -42, sw=6)
    return s


def _fish(color, belly="#ffffff"):
    return (
        path("M-52 0 Q-16 -34 30 -22 Q52 -14 52 0 Q52 14 30 22 "
             "Q-16 34 -52 0 Z", fill=color)
        + poly([(-46, 0), (-66, -24), (-62, 0), (-66, 24)], color)
        + path("M-30 14 Q6 26 40 8 Q20 24 -8 22 Q-24 20 -30 14 Z",
               fill=belly, stroke=None)
        + circle(34, -6, 6, INK, stroke=None)
        + path("M16 -20 Q10 0 16 20", sw=5)
    )


def _mountain(color="#7fb3d5", snow=True):
    s = poly([(-56, 44), (0, -48), (56, 44)], color)
    if snow:
        s += poly([(-19, -18), (0, -48), (19, -18), (8, -26), (0, -16),
                   (-9, -27)], "#ffffff", stroke=None)
    return s


def _tower(color):
    return (
        poly([(-26, 52), (-7, -34), (7, -34), (26, 52)], color)
        + line(-17, 22, 17, 22, sw=5) + line(-12, -4, 12, -4, sw=5)
        + line(-20, 52, 12, -4, sw=4) + line(20, 52, -12, -4, sw=4)
        + line(0, -34, 0, -56, sw=6) + circle(0, -58, 5, color)
    )


def icon(name: str) -> str:
    """特色の絵。名前は下の表の説明に対応する。"""
    if name == "snowflake":  # ゆきの結晶
        s = ""
        for a in range(0, 360, 60):
            s += (f'<g transform="rotate({a})">'
                  + line(0, 0, 0, -46, stroke="#4a90d9", sw=8)
                  + line(0, -30, -13, -42, stroke="#4a90d9", sw=7)
                  + line(0, -30, 13, -42, stroke="#4a90d9", sw=7) + "</g>")
        return s + circle(0, 0, 8, "#bfe0f7")
    if name == "apple":
        return _fruit("#e64545")
    if name == "soba":  # わんこそば。小さい椀を重ねる
        s = _bowl("#f3e2c2", bowl="#8a5a3b", chopsticks=False)
        s += path("M-32 -14 q10 -10 20 0 q10 10 20 0 q10 -10 20 0",
                  stroke="#c9a37e", sw=7)
        s += path("M-38 30 h76 M-32 44 h64", stroke="#6b4a35", sw=7)
        return s
    if name == "crescent":  # 伊達の三日月
        return path("M38 -46 A52 52 0 1 0 38 46 A40 40 0 1 1 38 -46 Z",
                    fill="#f2c14e")
    if name == "kiritanpo":  # きりたんぽ。串に巻いたごはん
        s = line(0, 56, 0, -56, stroke="#a9744f", sw=7)
        for y in (-34, -4, 26):
            s += rect(-17, y - 14, 34, 28, "#f3e2c2", rx=13)
        return s
    if name == "cherry":
        return (path("M-22 6 Q-6 -34 26 -48 M24 14 Q22 -22 26 -48", sw=6)
                + leaf(24, -46) + circle(-24, 24, 26, "#e64545")
                + circle(26, 32, 26, "#d93a3a")
                + circle(-33, 15, 6, "#ffffff", stroke=None)
                + circle(17, 23, 6, "#ffffff", stroke=None))
    if name == "peach":
        return (_fruit("#ffb3a7")
                + path("M0 -24 Q-14 8 0 48", stroke="#e07856", sw=5))
    if name == "natto":  # なっとう。糸を引く豆
        s = _bowl("#e8dcc0", bowl="#4a6fa5", chopsticks=False)
        for x, y in [(-26, -12), (-6, -18), (16, -14), (30, -6), (-16, -2)]:
            s += ellipse(x, y, 11, 8, "#d9b380")
        s += (path("M-10 -16 Q6 -44 30 -50", stroke="#ffffff", sw=5)
              + line(28, -52, 52, -30, sw=6))
        return s
    if name == "strawberry":
        s = path("M0 52 Q-44 14 -40 -16 Q-36 -38 0 -36 Q36 -38 40 -16 "
                 "Q44 14 0 52 Z", fill="#e64545")
        for x, y in [(-18, -8), (0, -14), (18, -8), (-12, 14), (12, 14),
                     (0, 30)]:
            s += ellipse(x, y, 4, 6, "#ffe9a8", stroke=None)
        s += poly([(-30, -32), (-12, -46), (0, -34), (12, -46), (30, -32),
                   (12, -26), (-12, -26)], "#58b368")
        return s
    if name == "daruma":  # だるま
        return (circle(0, 4, 46, "#e64545")
                + ellipse(0, 2, 30, 32, "#ffe3c2")
                + circle(-13, -8, 7, "#ffffff") + circle(13, -8, 7, "#ffffff")
                + circle(-13, -8, 3.5, INK, stroke=None)
                + circle(13, -8, 3.5, INK, stroke=None)
                + path("M-22 -20 Q-13 -28 -4 -20 M4 -20 Q13 -28 22 -20", sw=6)
                + path("M-10 16 Q0 22 10 16", sw=5))
    if name == "sweetpotato":
        return (ellipse(0, 6, 26, 46, "#a55eea", rotate=24)
                + ellipse(-6, 0, 15, 34, "#f7d774", stroke=None, rotate=24))
    if name == "peanut":
        s = (ellipse(-8, -24, 27, 30, "#e8c39e", rotate=18)
             + ellipse(8, 26, 29, 32, "#e8c39e", rotate=18))
        for x, y in [(-10, -26), (8, -18), (-14, -2), (12, 6), (-8, 22),
                     (6, 34)]:
            s += circle(x, y, 4, "#c99a68", stroke=None)
        return s
    if name == "skytree":
        return _tower("#7fb3d5")
    if name == "ship":  # 港のふね
        return (poly([(-52, 18), (52, 18), (36, 46), (-36, 46)], "#e4572e")
                + rect(-30, -14, 52, 32, "#ffffff", rx=5)
                + rect(24, -34, 16, 52, "#4a6fa5", rx=4)
                + circle(-16, 2, 6, "#7fb3d5") + circle(2, 2, 6, "#7fb3d5")
                + path("M-56 56 q12 -10 24 0 q12 10 24 0 q12 -10 24 0 "
                       "q12 10 24 0", stroke="#4a90d9", sw=6))
    if name == "onigiri":
        return (path("M0 -48 Q8 -48 34 22 Q40 40 24 42 L-24 42 "
                     "Q-40 40 -34 22 Q-8 -48 0 -48 Z", fill="#ffffff")
                + rect(-16, 12, 32, 30, "#2f4f4f", rx=5))
    if name == "squid":  # ほたるいか
        s = path("M0 -52 Q30 -20 24 18 Q12 34 0 34 Q-12 34 -24 18 "
                 "Q-30 -20 0 -52 Z", fill="#f2a7bb")
        s += poly([(-20, -34), (-44, -52), (-30, -16)], "#e0789a")
        s += poly([(20, -34), (44, -52), (30, -16)], "#e0789a")
        for x in (-16, -6, 6, 16):
            s += path(f"M{x} 30 q{x // 2} 16 {x} 24", stroke="#e0789a", sw=6)
        s += circle(-10, 6, 5, INK, stroke=None) + circle(10, 6, 5, INK,
                                                           stroke=None)
        for x, y in [(-14, -24), (10, -34), (16, -12)]:
            s += circle(x, y, 4, "#bfe0f7", stroke=None)
        return s
    if name == "lantern":  # ことじとうろう。足が二本の石灯籠
        return (circle(0, -52, 8, "#8d99ae")
                + poly([(-46, -26), (0, -50), (46, -26)], "#8d99ae")
                + rect(-24, -26, 48, 34, "#f2c14e", rx=4)
                + circle(0, -9, 11, "#fff3c4", stroke=None)
                + path("M-10 8 L-34 54 M12 8 L30 54", stroke="#8d99ae", sw=12)
                + line(-40, 54, 36, 54, stroke="#8d99ae", sw=8))
    if name == "dinosaur":  # 横向き。長い尾と背中のとげ
        return (path("M-58 34 Q-30 6 -6 -8 L14 -34 Q24 -46 38 -40 "
                     "L54 -24 Q58 -14 46 -10 L34 -6 Q44 12 40 34 L24 34 "
                     "L20 14 L-2 16 L-4 34 L-20 34 L-18 12 Q-40 22 -58 34 Z",
                     fill="#58b368")
                + circle(36, -28, 5, INK, stroke=None)
                + path("M40 -12 q8 2 12 -2", sw=5)
                + poly([(2, -26), (12, -42), (18, -22)], "#f2c14e")
                + poly([(-20, -12), (-8, -28), (0, -8)], "#f2c14e")
                + poly([(-40, 2), (-28, -12), (-20, 6)], "#f2c14e"))
    if name == "grapes":
        return _grapes("#7d5ba6")
    if name == "alps":
        return (_mountain("#8d99ae")
                + poly([(-56, 44), (-22, -8), (12, 44)], "#6c7a89"))
    if name == "ayu":  # あゆ
        return _fish("#a8c686", belly="#eef3d8")
    if name == "fuji":
        s = path("M-58 44 Q-24 -18 -12 -34 L12 -34 Q24 -18 58 44 Z",
                 fill="#5b8dd9")
        s += path("M-16 -26 L-12 -34 L12 -34 L16 -26 Q8 -18 0 -24 "
                  "Q-8 -18 -16 -26 Z", fill="#ffffff", stroke=None)
        return s
    if name == "shachihoko":  # しゃちほこ。頭は下、尾は上へ反る魚
        return (path("M-38 44 Q-48 2 -22 -22 Q2 -44 34 -40 Q18 -24 22 -6 "
                     "Q40 8 30 32 Q16 52 -12 48 Q-28 52 -38 44 Z",
                     fill="#f2c14e")
                + poly([(28, -42), (56, -58), (50, -24)], "#f2c14e")
                + poly([(-40, 34), (-58, 52), (-30, 54)], "#f2c14e")
                + circle(-18, 22, 7, INK, stroke=None)
                + path("M-34 38 q12 6 24 2", sw=5)
                + path("M-26 -6 q16 -8 30 -2 M-30 12 q16 -8 30 -2",
                       stroke="#d99a26", sw=5))
    if name == "lobster":  # いせえび
        s = ellipse(0, 14, 20, 36, "#e4572e")
        s += circle(-34, -30, 18, "#e4572e") + circle(34, -30, 18, "#e4572e")
        s += path("M-20 -6 Q-40 -16 -34 -30 M20 -6 Q40 -16 34 -30", sw=8,
                  stroke="#e4572e")
        s += path("M-6 -18 Q-24 -52 -46 -56 M6 -18 Q24 -52 46 -56",
                  stroke="#c7431f", sw=5)
        for y in (2, 18, 34):
            s += path(f"M-18 {y} Q0 {y + 8} 18 {y}", stroke="#c7431f", sw=5)
        s += poly([(-16, 44), (0, 60), (16, 44)], "#e4572e")
        return s
    if name == "lake":  # びわこ
        return (path("M-14 -52 Q22 -54 30 -22 Q52 2 30 26 Q8 52 -24 42 "
                     "Q-50 30 -42 -2 Q-52 -34 -14 -52 Z", fill="#7fc8e8")
                + poly([(-16, 8), (18, 8), (10, 22), (-8, 22)], "#e4572e")
                + poly([(0, -22), (0, 6), (16, 6)], "#ffffff"))
    if name == "pagoda":  # ごじゅうのとう
        s = line(0, -58, 0, -44, sw=6) + circle(0, -58, 5, "#f2c14e")
        for i, w in enumerate((26, 32, 38, 44, 50)):
            y = -44 + i * 20
            s += poly([(-w, y + 8), (0, y - 6), (w, y + 8)], "#8a5a3b")
            s += rect(-w + 12, y + 8, (w - 12) * 2, 12, "#f3e2c2", rx=2)
        return s
    if name == "takoyaki":
        s = ""
        for x, y in [(-28, 6), (0, -12), (28, 6), (-14, 32), (16, 32)]:
            s += circle(x, y, 21, "#e8a34e")
            s += path(f"M{x - 12} {y - 8} q12 -8 24 0", stroke="#8a5a3b",
                      sw=5)
            s += circle(x + 4, y + 4, 4, "#58b368", stroke=None)
        return s
    if name == "castle":  # 白いお城。石垣の上に屋根が重なる
        s = poly([(-46, 54), (-34, 22), (34, 22), (46, 54)], "#b8c4ce")
        s += rect(-34, -2, 68, 28, "#ffffff", rx=4)
        s += rect(-24, -24, 48, 32, "#ffffff", rx=4)
        s += poly([(-40, 8), (0, -14), (40, 8)], "#4a6fa5")
        s += poly([(-30, -22), (0, -48), (30, -22)], "#4a6fa5")
        s += rect(-8, 2, 16, 24, "#8a5a3b", rx=6)
        s += circle(-14, -8, 5, "#7fb3d5") + circle(14, -8, 5, "#7fb3d5")
        return s
    if name == "deer":
        s = ""
        for sx in (-1, 1):
            s += path(f"M{sx * 18} -34 Q{sx * 34} -56 {sx * 30} -62 "
                      f"M{sx * 26} -48 Q{sx * 40} -50 {sx * 44} -60",
                      stroke="#a9744f", sw=7)
            s += ellipse(sx * 34, -18, 16, 9, "#c98d5e", rotate=sx * 30)
        s += ellipse(0, 8, 34, 42, "#d9a066")
        s += ellipse(0, 30, 19, 17, "#f7e3c2", stroke=None)
        s += eyes(0, 0, gap=15, r=5) + ellipse(0, 22, 8, 6, "#8a5a3b",
                                                stroke=None)
        s += smile(0, 34, 10)
        return s
    if name == "mikan":
        return _citrus("#f59b23")
    if name == "pear":  # なし。下がふくらむ
        return (path("M0 -34 Q20 -32 24 -8 Q44 10 38 32 Q30 52 0 52 "
                     "Q-30 52 -38 32 Q-44 10 -24 -8 Q-20 -32 0 -34 Z",
                     fill="#cfe08a")
                + path("M0 -30 Q2 -46 12 -52", sw=7) + leaf(4, -40)
                + circle(-14, 6, 4, "#a8c686", stroke=None)
                + circle(14, 22, 4, "#a8c686", stroke=None))
    if name == "shrine":  # 大きなしめ縄の神社
        s = poly([(-52, -22), (0, -54), (52, -22)], "#8a5a3b")
        s += rect(-38, -22, 76, 66, "#f3e2c2", rx=4)
        s += path("M-36 -12 Q0 20 36 -12 L32 6 Q0 34 -32 6 Z", fill="#d9b380")
        for x in (-20, 0, 20):
            s += line(x, 14, x, 34, stroke="#c9a37e", sw=10)
        s += rect(-10, 30, 20, 14, "#8a5a3b", rx=3)
        return s
    if name == "muscat":
        return _grapes("#a8d97c")
    if name == "maple":  # もみじ
        pts = [(0, -56), (12, -26), (38, -40), (30, -12), (54, -8),
               (32, 8), (42, 30), (16, 20), (10, 44), (0, 28),
               (-10, 44), (-16, 20), (-42, 30), (-32, 8), (-54, -8),
               (-30, -12), (-38, -40), (-12, -26)]
        return poly(pts, "#e4572e") + line(0, 42, 0, 58, stroke="#8a5a3b",
                                           sw=6)
    if name == "puffer":  # ふぐ
        s = circle(0, 4, 44, "#f2d06b")
        for a in range(0, 360, 36):
            s += (f'<g transform="rotate({a} 0 4)">'
                  + line(0, -40, 0, -52, stroke="#d99a26", sw=7) + "</g>")
        s += eyes(0, -8, gap=16, r=6)
        s += ellipse(0, 14, 12, 9, "#ffffff")
        s += cheeks(0, 10, gap=28)
        return s
    if name == "dance_hat":  # あわおどりの編み笠
        return (path("M-56 6 Q0 -58 56 6 Q28 22 0 22 Q-28 22 -56 6 Z",
                     fill="#e8c39e")
                + path("M-40 -8 Q0 -34 40 -8 M-24 -24 Q0 -40 24 -24",
                       stroke="#c99a68", sw=5)
                + ellipse(0, 34, 20, 18, "#ffe3c2")
                + eyes(0, 30, gap=9, r=4) + smile(0, 40, 8))
    if name == "udon":
        s = _bowl("#ffffff", bowl="#4a6fa5", chopsticks=False)
        s += path("M-34 -18 q11 -14 22 0 q11 14 22 0 q11 -14 22 0",
                  stroke="#f3e2c2", sw=11)
        s += path("M6 -24 q4 -22 22 -34 M20 -20 q10 -20 28 -28",
                  stroke="#f3e2c2", sw=9)
        s += line(26, -56, 54, -30, sw=6) + line(40, -50, 58, -22, sw=6)
        s += circle(-26, -20, 11, "#58b368")
        return s
    if name == "train":  # 坊っちゃん列車のような小さい機関車
        s = rect(-48, -6, 62, 34, "#58b368", rx=6)
        s += rect(8, -34, 34, 62, "#3f9151", rx=6)
        s += rect(16, -26, 18, 18, "#bfe0f7", rx=3)
        s += rect(-42, -30, 14, 26, "#5b4636", rx=3)
        s += circle(-34, -38, 10, "#ffffff") + circle(-20, -48, 13, "#ffffff")
        for x in (-32, 2, 28):
            s += circle(x, 36, 13, "#5b4636") + circle(x, 36, 5, "#f2c14e",
                                                        stroke=None)
        return s
    if name == "katsuo":  # かつお
        return _fish("#4a6fa5", belly="#dbe9f7")
    if name == "mentaiko":
        s = ""
        for dx, rot in ((-16, -18), (16, 14)):
            s += (f'<g transform="translate({dx} 4) rotate({rot})">'
                  + ellipse(0, 0, 17, 42, "#e86a7a")
                  + path("M0 -40 Q6 0 0 40", stroke="#c7435a", sw=5)
                  + "</g>")
        s += leaf(-4, -44)
        return s
    if name == "vase":  # 有田焼のつぼ
        return (path("M-16 -46 L16 -46 L14 -30 Q40 -12 36 20 Q32 50 0 50 "
                     "Q-32 50 -36 20 Q-40 -12 -14 -30 Z", fill="#ffffff")
                + path("M-34 6 q17 -14 34 0 q17 14 34 0", stroke="#4a6fa5",
                       sw=6)
                + circle(0, 28, 10, "#7fb3d5")
                + path("M-16 -46 h32", stroke="#4a6fa5", sw=7))
    if name == "castella":  # かすてら
        return (poly([(-42, 34), (-42, -18), (30, -34), (30, 18)],
                     "#f2c14e")
                + poly([(-42, -18), (30, -34), (46, -18), (-26, -2)],
                       "#a9744f")
                + poly([(30, -34), (46, -18), (46, 34), (30, 18)], "#e8a34e"))
    if name == "watermelon":
        s = path("M-52 -8 A52 52 0 0 0 52 -8 Z", fill="#58b368")
        s += path("M-44 -8 A44 44 0 0 0 44 -8 Z", fill="#e64545", stroke=None)
        for x, y in [(-24, 12), (0, 22), (24, 12), (-12, 30), (14, 32)]:
            s += ellipse(x, y, 4, 6, INK, stroke=None)
        return s
    if name == "onsen":  # おんせん。湯気と桶
        s = path("M-24 -52 q-12 14 0 26 q12 12 0 24 M4 -56 q-12 14 0 26 "
                 "q12 12 0 24 M30 -50 q-12 14 0 24", stroke="#7fb3d5", sw=7)
        s += path("M-50 14 L50 14 L40 52 L-40 52 Z", fill="#c98d5e")
        s += ellipse(0, 14, 50, 13, "#bfe0f7")
        s += path("M-46 32 h92", stroke="#a9744f", sw=6)
        return s
    if name == "mango":
        return (ellipse(0, 8, 36, 44, "#f59b23", rotate=16)
                + ellipse(14, 20, 20, 28, "#e86a7a", stroke=None, rotate=16)
                + ellipse(-14, -10, 14, 22, "#f7d774", stroke=None, rotate=16)
                + leaf(8, -36))
    if name == "volcano":  # さくらじま
        s = _mountain("#8d99ae", snow=False)
        s += ellipse(0, -44, 17, 8, "#5b4636")
        s += circle(-10, -60, 12, "#cfd8dc") + circle(14, -66, 15, "#cfd8dc")
        s += path("M-6 -40 q4 22 -4 40 M10 -40 q-2 20 6 36",
                  stroke="#e4572e", sw=7)
        return s
    if name == "hibiscus":
        s = ""
        for a in range(0, 360, 72):
            s += (f'<g transform="rotate({a})">'
                  + ellipse(0, -30, 19, 30, "#ef6aa5") + "</g>")
        s += circle(0, 0, 13, "#f7d774")
        s += path("M4 4 Q26 22 34 40", stroke="#f2c14e", sw=7)
        s += circle(36, 42, 7, "#e4572e")
        return s
    raise ValueError(f"知らない特色の絵: {name}")


# ------------------------------------------------------- 都道府県

# (JIS コード, ことば, 地方タグ, 背景, 形の色, 特色の絵, 特色の説明)
# ことばは都・府・県を除いた名前をひらがなで書く。北海道の「道」は
# 名前の一部なので除かず「ほっかいどう」。東京は「とうきょう」、
# 京都は「きょうと」。
PREFECTURES = [
    (1, "ほっかいどう", "ほっかいどう", "#e3f0fb", "#a8cdea", "snowflake", "ゆき"),
    (2, "あおもり", "とうほく", "#e6f4e3", "#a8d5a2", "apple", "りんご"),
    (3, "いわて", "とうほく", "#e6f4e3", "#a8d5a2", "soba", "わんこそば"),
    (4, "みやぎ", "とうほく", "#e6f4e3", "#a8d5a2", "crescent", "だての三日月"),
    (5, "あきた", "とうほく", "#e6f4e3", "#a8d5a2", "kiritanpo", "きりたんぽ"),
    (6, "やまがた", "とうほく", "#e6f4e3", "#a8d5a2", "cherry", "さくらんぼ"),
    (7, "ふくしま", "とうほく", "#e6f4e3", "#a8d5a2", "peach", "もも"),
    (8, "いばらき", "かんとう", "#fdf0dc", "#f7c98b", "natto", "なっとう"),
    (9, "とちぎ", "かんとう", "#fdf0dc", "#f7c98b", "strawberry", "いちご"),
    (10, "ぐんま", "かんとう", "#fdf0dc", "#f7c98b", "daruma", "だるま"),
    (11, "さいたま", "かんとう", "#fdf0dc", "#f7c98b", "sweetpotato", "さつまいも"),
    (12, "ちば", "かんとう", "#fdf0dc", "#f7c98b", "peanut", "らっかせい"),
    (13, "とうきょう", "かんとう", "#fdf0dc", "#f7c98b", "skytree", "たかいとう"),
    (14, "かながわ", "かんとう", "#fdf0dc", "#f7c98b", "ship", "みなとのふね"),
    (15, "にいがた", "ちゅうぶ", "#e0f2f1", "#93cfc9", "onigiri", "おこめのおにぎり"),
    (16, "とやま", "ちゅうぶ", "#e0f2f1", "#93cfc9", "squid", "ほたるいか"),
    (17, "いしかわ", "ちゅうぶ", "#e0f2f1", "#93cfc9", "lantern", "ことじとうろう"),
    (18, "ふくい", "ちゅうぶ", "#e0f2f1", "#93cfc9", "dinosaur", "きょうりゅう"),
    (19, "やまなし", "ちゅうぶ", "#e0f2f1", "#93cfc9", "grapes", "ぶどう"),
    (20, "ながの", "ちゅうぶ", "#e0f2f1", "#93cfc9", "alps", "たかいやま"),
    (21, "ぎふ", "ちゅうぶ", "#e0f2f1", "#93cfc9", "ayu", "あゆ"),
    (22, "しずおか", "ちゅうぶ", "#e0f2f1", "#93cfc9", "fuji", "ふじさん"),
    (23, "あいち", "ちゅうぶ", "#e0f2f1", "#93cfc9", "shachihoko", "しゃちほこ"),
    (24, "みえ", "ちゅうぶ", "#e0f2f1", "#93cfc9", "lobster", "いせえび"),
    (25, "しが", "きんき", "#fde8ef", "#f4a9c0", "lake", "びわこ"),
    (26, "きょうと", "きんき", "#fde8ef", "#f4a9c0", "pagoda", "ごじゅうのとう"),
    (27, "おおさか", "きんき", "#fde8ef", "#f4a9c0", "takoyaki", "たこやき"),
    (28, "ひょうご", "きんき", "#fde8ef", "#f4a9c0", "castle", "しろいおしろ"),
    (29, "なら", "きんき", "#fde8ef", "#f4a9c0", "deer", "しか"),
    (30, "わかやま", "きんき", "#fde8ef", "#f4a9c0", "mikan", "みかん"),
    (31, "とっとり", "ちゅうごく", "#efe7fb", "#c3a6e8", "pear", "なし"),
    (32, "しまね", "ちゅうごく", "#efe7fb", "#c3a6e8", "shrine", "おおきなしめなわのじんじゃ"),
    (33, "おかやま", "ちゅうごく", "#efe7fb", "#c3a6e8", "muscat", "ますかっと"),
    (34, "ひろしま", "ちゅうごく", "#efe7fb", "#c3a6e8", "maple", "もみじ"),
    (35, "やまぐち", "ちゅうごく", "#efe7fb", "#c3a6e8", "puffer", "ふぐ"),
    (36, "とくしま", "しこく", "#eef7dc", "#b5d97c", "dance_hat", "あわおどりのかさ"),
    (37, "かがわ", "しこく", "#eef7dc", "#b5d97c", "udon", "うどん"),
    (38, "えひめ", "しこく", "#eef7dc", "#b5d97c", "train", "ちいさいきかんしゃ"),
    (39, "こうち", "しこく", "#eef7dc", "#b5d97c", "katsuo", "かつお"),
    (40, "ふくおか", "きゅうしゅう", "#fde6e0", "#f4a08a", "mentaiko", "めんたいこ"),
    (41, "さが", "きゅうしゅう", "#fde6e0", "#f4a08a", "vase", "やきもののつぼ"),
    (42, "ながさき", "きゅうしゅう", "#fde6e0", "#f4a08a", "castella", "かすてら"),
    (43, "くまもと", "きゅうしゅう", "#fde6e0", "#f4a08a", "watermelon", "すいか"),
    (44, "おおいた", "きゅうしゅう", "#fde6e0", "#f4a08a", "onsen", "おんせん"),
    (45, "みやざき", "きゅうしゅう", "#fde6e0", "#f4a08a", "mango", "まんご"),
    (46, "かごしま", "きゅうしゅう", "#fde6e0", "#f4a08a", "volcano", "さくらじま"),
    (47, "おきなわ", "きゅうしゅう", "#dcf5f7", "#8fd8de", "hibiscus", "はいびすかす"),
]


def prefecture_svg(code, bg, fill, icon_name):
    body = ""
    for points in SHAPES[code]:
        body += (f'<polygon points="{points}" fill="{fill}" stroke="{INK}" '
                 f'stroke-width="5" stroke-linejoin="round"/>')
    if code == 25:
        # びわこ。県の境界は湖を含んでいるので、湖を青く描き足す。
        body += path(
            "M168 84 Q206 78 216 112 Q232 148 208 182 Q186 210 160 196 "
            "Q138 182 146 142 Q138 104 168 84 Z",
            fill="#7fc8e8", sw=5)
    # 特色は右下の丸の中に大きく。形と重なっても読めるように白地にする。
    body += circle(306, 306, 66, "#ffffff", sw=6)
    body += f'<g transform="translate(306 306) scale(0.92)">{icon(icon_name)}</g>'
    return svg(body, bg)


# ------------------------------------------------------- どうぶつ

# (絵の名前, ひらがな, タグ)
ANIMALS = [
    ("cat", "ねこ", "いえ"),
    ("dog", "いぬ", "いえ"),
    ("rabbit", "うさぎ", "いえ"),
    ("bear", "くま", "もり"),
    ("panda", "ぱんだ", "もり"),
    ("monkey", "さる", "もり"),
    ("pig", "ぶた", "のうじょう"),
    ("cow", "うし", "のうじょう"),
    ("horse", "うま", "のうじょう"),
    ("sheep", "ひつじ", "のうじょう"),
    ("goat", "やぎ", "のうじょう"),
    ("deer", "しか", "もり"),
    ("fox", "きつね", "もり"),
    ("tanuki", "たぬき", "もり"),
    ("squirrel", "りす", "もり"),
    ("mouse", "ねずみ", "いえ"),
    ("elephant", "ぞう", "さばんな"),
    ("giraffe", "きりん", "さばんな"),
    ("lion", "らいおん", "さばんな"),
    ("tiger", "とら", "もり"),
    ("frog", "かえる", "みずべ"),
    ("turtle", "かめ", "うみ"),
    ("snake", "へび", "もり"),
    ("crocodile", "わに", "みずべ"),
    ("fish", "さかな", "うみ"),
    ("dolphin", "いるか", "うみ"),
    ("whale", "くじら", "うみ"),
    ("octopus", "たこ", "うみ"),
    ("squid", "いか", "うみ"),
    ("crab", "かに", "うみ"),
    ("shrimp", "えび", "うみ"),
    ("penguin", "ぺんぎん", "うみ"),
    ("owl", "ふくろう", "とり"),
    ("duck", "あひる", "とり"),
    ("chicken", "にわとり", "とり"),
    ("chick", "ひよこ", "とり"),
    ("butterfly", "ちょう", "むし"),
    ("bee", "はち", "むし"),
]

ANIMAL_BG = ["#fdf0dc", "#e6f4e3", "#fde8ef", "#e3f0fb", "#efe7fb", "#e0f2f1"]


def _ears(kind, fur, inner):
    if kind == "pointy":
        return (poly([(118, 150), (104, 62), (176, 104)], fur)
                + poly([(282, 150), (296, 62), (224, 104)], fur)
                + poly([(126, 132), (120, 88), (156, 110)], inner, stroke=None)
                + poly([(274, 132), (280, 88), (244, 110)], inner, stroke=None))
    if kind == "round":
        return (circle(116, 118, 42, fur) + circle(284, 118, 42, fur)
                + circle(116, 118, 22, inner, stroke=None)
                + circle(284, 118, 22, inner, stroke=None))
    if kind == "biground":
        return (circle(104, 108, 52, fur) + circle(296, 108, 52, fur)
                + circle(104, 108, 32, inner, stroke=None)
                + circle(296, 108, 32, inner, stroke=None))
    if kind == "long":
        return (ellipse(140, 78, 30, 72, fur, rotate=-12)
                + ellipse(260, 78, 30, 72, fur, rotate=12)
                + ellipse(140, 84, 15, 50, inner, stroke=None, rotate=-12)
                + ellipse(260, 84, 15, 50, inner, stroke=None, rotate=12))
    if kind == "floppy":
        return (ellipse(102, 200, 34, 74, fur, rotate=14)
                + ellipse(298, 200, 34, 74, fur, rotate=-14))
    if kind == "side":
        return (circle(92, 205, 34, fur) + circle(308, 205, 34, fur)
                + circle(92, 205, 18, inner, stroke=None)
                + circle(308, 205, 18, inner, stroke=None))
    if kind == "horn":
        return (path("M126 128 Q92 96 104 58 Q132 84 150 104 Z", fill="#f3e2c2")
                + path("M274 128 Q308 96 296 58 Q268 84 250 104 Z",
                       fill="#f3e2c2")
                + ellipse(104, 168, 30, 16, fur, rotate=32)
                + ellipse(296, 168, 30, 16, fur, rotate=-32))
    if kind == "antler":
        s = ""
        for sx in (-1, 1):
            x = 200 + sx * 62
            s += path(f"M{x} 126 Q{x + sx * 30} 74 {x + sx * 22} 34 "
                      f"M{x + sx * 24} 84 Q{x + sx * 52} 78 {x + sx * 58} 54 "
                      f"M{x + sx * 26} 58 Q{x + sx * 6} 44 {x + sx * 2} 26",
                      stroke="#a9744f", sw=11)
            s += ellipse(200 + sx * 104, 150, 34, 18, fur, rotate=sx * 34)
        return s
    return ""


def _mammal(bg, fur, ear="round", inner="#ffb3a7", muzzle="#fff6ea",
            nose="#e86a7a", pattern="", behind="", front="",
            face_rx=106, face_ry=96, face_cy=218):
    s = behind + _ears(ear, fur, inner)
    s += ellipse(200, face_cy, face_rx, face_ry, fur)
    if pattern == "stripes":
        for x in (162, 200, 238):
            s += path(f"M{x} {face_cy - face_ry + 6} q6 26 0 44",
                      stroke=INK, sw=9)
        for sx in (-1, 1):
            s += path(f"M{200 + sx * (face_rx - 6)} {face_cy + 26} "
                      f"q{-sx * 28} 8 {-sx * 42} 2", stroke=INK, sw=8)
            s += path(f"M{200 + sx * (face_rx - 16)} {face_cy + 58} "
                      f"q{-sx * 24} 6 {-sx * 36} 0", stroke=INK, sw=8)
    elif pattern == "spots":
        for x, y, r in [(138, 168, 17), (262, 160, 14), (286, 226, 18),
                        (120, 238, 13), (200, 138, 12)]:
            s += circle(x, y, r, "#8a5a3b", stroke=None)
    elif pattern == "patch":
        s += ellipse(262, 196, 38, 44, "#8a5a3b", stroke=None, rotate=18)
    elif pattern == "mask":
        s += path("M104 196 Q200 158 296 196 Q300 246 252 252 Q200 232 "
                  "148 252 Q100 246 104 196 Z", fill="#6b4a35", stroke=None)
    elif pattern == "panda":
        s += ellipse(156, 202, 27, 36, INK, stroke=None, rotate=-18)
        s += ellipse(244, 202, 27, 36, INK, stroke=None, rotate=18)
    s += ellipse(200, face_cy + 42, 52, 38, muzzle, stroke=None)
    s += eyes(200, face_cy - 14, gap=44, r=10)
    s += cheeks(200, face_cy + 30, gap=76)
    s += ellipse(200, face_cy + 30, 15, 11, nose, stroke=None)
    s += path(f"M200 {face_cy + 40} v10 M200 {face_cy + 50} "
              f"q-14 14 -30 6 M200 {face_cy + 50} q14 14 30 6", sw=6)
    return svg(s + front, bg)


def animal_svg(key: str, index: int) -> str:
    bg = ANIMAL_BG[index % len(ANIMAL_BG)]
    if key == "cat":
        whiskers = "".join(
            line(200 + sx * 58, 252 + dy, 200 + sx * 112, 244 + dy * 2, sw=5)
            for sx in (-1, 1) for dy in (-12, 4))
        stripes = "".join(
            path(f"M{x} 128 q4 20 0 34", stroke="#d98a4e", sw=8)
            for x in (168, 200, 232))
        return _mammal(bg, "#f7b26a", ear="pointy", front=stripes + whiskers)
    if key == "dog":
        tongue = path("M186 282 h28 v22 q-14 12 -28 0 Z", fill="#f28ba8")
        return _mammal(bg, "#e8c39e", ear="floppy", nose="#5b4636",
                       pattern="patch", front=tongue)
    if key == "rabbit":
        teeth = rect(186, 282, 28, 24, "#ffffff", rx=4) + line(200, 282, 200, 306, sw=4)
        return _mammal(bg, "#ffffff", ear="long", inner="#ffc7d6",
                       muzzle="#fff0f4", front=teeth)
    if key == "bear":
        return _mammal(bg, "#b07a4f", ear="round", inner="#e8c39e",
                       nose="#5b4636")
    if key == "panda":
        ears = circle(114, 116, 44, INK) + circle(286, 116, 44, INK)
        return _mammal(bg, "#ffffff", ear="none", nose="#5b4636",
                       pattern="panda", behind=ears)
    if key == "monkey":
        # 顔の真ん中だけ明るい。目と口はその上に描き直す
        face = (ellipse(200, 222, 80, 78, "#f7dcc0", stroke=None)
                + eyes(200, 204, gap=44, r=10) + cheeks(200, 248, gap=62)
                + ellipse(200, 262, 46, 32, "#fbe8d2", stroke=None)
                + ellipse(200, 248, 13, 9, "#c98d5e", stroke=None)
                + path("M200 258 v8 M200 266 q-14 12 -28 5 "
                       "M200 266 q14 12 28 5", sw=6))
        return _mammal(bg, "#a9744f", ear="side", inner="#f7dcc0",
                       muzzle="#f7dcc0", nose="#c98d5e", front=face)
    if key == "pig":
        snout = (ellipse(200, 256, 34, 26, "#ffb3c2")
                 + circle(188, 256, 6, "#e86a7a", stroke=None)
                 + circle(212, 256, 6, "#e86a7a", stroke=None))
        return _mammal(bg, "#ffc7d6", ear="floppy", inner="#ff9fb6",
                       muzzle="#ffd9e2", nose="#ffb3c2", front=snout)
    if key == "cow":
        muzzle = (ellipse(200, 268, 62, 40, "#ffb3c2")
                  + circle(176, 268, 8, "#c95a72", stroke=None)
                  + circle(224, 268, 8, "#c95a72", stroke=None)
                  + circle(200, 316, 15, "#f2c14e"))
        return _mammal(bg, "#ffffff", ear="horn", muzzle="#ffffff",
                       nose="#ffb3c2", pattern="spots", front=muzzle)
    if key == "horse":
        mane = path("M200 96 Q268 110 262 210 Q286 150 250 108 "
                    "Q224 84 186 96 Q150 110 146 160 Q160 112 200 96 Z",
                    fill="#6b4a35")
        fringe = path("M138 168 Q140 92 200 84 Q262 92 264 170 "
                      "Q244 118 216 128 Q232 104 200 100 Q164 104 176 130 "
                      "Q150 122 138 168 Z", fill="#6b4a35")
        fringe += path("M262 150 Q292 220 268 300 Q252 220 244 168 Z",
                       fill="#6b4a35")
        nostrils = (ellipse(176, 294, 9, 12, "#8a5a3b", stroke=None)
                    + ellipse(224, 294, 9, 12, "#8a5a3b", stroke=None))
        return _mammal(bg, "#c98d5e", ear="pointy", inner="#e8c39e",
                       muzzle="#e8c39e", nose="#c98d5e", behind=mane,
                       front=fringe + nostrils,
                       face_rx=88, face_ry=116, face_cy=226)
    if key == "sheep":
        wool = "".join(circle(x, y, 40, "#ffffff")
                       for x, y in [(116, 150), (158, 112), (210, 100),
                                    (258, 118), (288, 158), (292, 212),
                                    (108, 212)])
        return _mammal(bg, "#f7dcc0", ear="side", inner="#f7dcc0",
                       nose="#c98d5e", behind=wool, face_rx=82, face_ry=88)
    if key == "goat":
        beard = (circle(182, 308, 20, "#ffffff") + circle(200, 326, 22, "#ffffff")
                 + circle(218, 308, 20, "#ffffff"))
        horns = (path("M146 128 Q96 124 84 72", stroke="#d9c8a8", sw=22)
                 + path("M254 128 Q304 124 316 72", stroke="#d9c8a8", sw=22))
        return _mammal(bg, "#f3e2c2", ear="side", inner="#f3e2c2",
                       muzzle="#ffffff", nose="#c98d5e",
                       behind=horns, front=beard)
    if key == "deer":
        return _mammal(bg, "#d9a066", ear="antler", muzzle="#f7e3c2",
                       nose="#8a5a3b", pattern="spots")
    if key == "fox":
        cheeks_w = (path("M100 220 Q130 306 200 312 Q140 268 128 206 Z",
                         fill="#ffffff", stroke=None)
                    + path("M300 220 Q270 306 200 312 Q260 268 272 206 Z",
                           fill="#ffffff", stroke=None))
        return _mammal(bg, "#f28c4b", ear="pointy", inner="#5b4636",
                       muzzle="#ffffff", nose="#5b4636", front=cheeks_w)
    if key == "tanuki":
        return _mammal(bg, "#c9a37e", ear="round", inner="#8a5a3b",
                       muzzle="#f7e3c2", nose="#5b4636", pattern="mask")
    if key == "squirrel":
        tail = path("M292 330 Q386 300 372 180 Q364 84 292 66 Q340 140 "
                    "316 226 Q300 286 258 306 Z", fill="#d98a4e")
        teeth = rect(188, 284, 24, 22, "#ffffff", rx=4)
        return _mammal(bg, "#e8a34e", ear="pointy", inner="#f7dcc0",
                       behind=tail, front=teeth)
    if key == "mouse":
        tail = path("M296 300 Q372 316 366 238", stroke="#f2a7bb", sw=10)
        whiskers = "".join(
            line(200 + sx * 52, 254 + dy, 200 + sx * 116, 246 + dy * 2, sw=4)
            for sx in (-1, 1) for dy in (-10, 6))
        return _mammal(bg, "#cfd8dc", ear="biground", inner="#ffc7d6",
                       muzzle="#ffffff", behind=tail, front=whiskers)
    if key == "elephant":
        ears = (ellipse(96, 214, 52, 76, "#a8cdea", rotate=14)
                + ellipse(304, 214, 52, 76, "#a8cdea", rotate=-14)
                + ellipse(104, 220, 32, 54, "#ffc7d6", stroke=None, rotate=14)
                + ellipse(296, 220, 32, 54, "#ffc7d6", stroke=None, rotate=-14))
        trunk = (path("M172 240 Q168 340 216 358 Q252 368 256 332 "
                      "L228 324 Q226 344 208 334 Q194 324 196 244 Z",
                      fill="#a8cdea")
                 + poly([(146, 286), (162, 286), (150, 322)], "#ffffff")
                 + poly([(238, 286), (254, 286), (250, 322)], "#ffffff"))
        return _mammal(bg, "#bcd7f2", ear="none", muzzle="#bcd7f2",
                       nose="#bcd7f2", behind=ears, front=trunk)
    if key == "giraffe":
        neck = rect(156, 220, 88, 164, "#f7c948", rx=26)
        spots = "".join(circle(x, y, r, "#c97b3d", stroke=None)
                        for x, y, r in [(186, 286, 16), (224, 322, 14),
                                        (190, 348, 12)])
        horns = (line(158, 128, 146, 84, stroke="#c97b3d", sw=12)
                 + line(242, 128, 254, 84, stroke="#c97b3d", sw=12)
                 + circle(146, 80, 15, "#c97b3d") + circle(254, 80, 15, "#c97b3d"))
        return _mammal(bg, "#f7d774", ear="side", inner="#f7d774",
                       muzzle="#fbeec2", nose="#c97b3d", pattern="spots",
                       behind=neck + spots + horns, face_cy=182, face_ry=84)
    if key == "lion":
        mane = ""
        for a in range(0, 360, 24):
            mane += (f'<g transform="rotate({a} 200 214)">'
                     + ellipse(200, 92, 34, 52, "#e8873a") + "</g>")
        return _mammal(bg, "#f7c948", ear="round", inner="#f7c948",
                       muzzle="#fbeec2", nose="#c95a72", behind=mane,
                       face_rx=94, face_ry=90)
    if key == "tiger":
        return _mammal(bg, "#f7a83c", ear="round", inner="#ffffff",
                       nose="#c95a72", pattern="stripes")
    if key == "frog":
        s = (circle(132, 128, 40, "#7ed37e") + circle(268, 128, 40, "#7ed37e")
             + circle(132, 128, 26, "#ffffff") + circle(268, 128, 26, "#ffffff")
             + circle(132, 132, 13, INK, stroke=None)
             + circle(268, 132, 13, INK, stroke=None)
             + ellipse(200, 232, 122, 96, "#8fe08f")
             + ellipse(200, 272, 72, 46, "#eef7dc", stroke=None)
             + path("M128 238 Q200 292 272 238", sw=7)
             + cheeks(200, 248, gap=88))
        return svg(s, bg)
    if key == "turtle":
        s = (ellipse(200, 238, 128, 92, "#58b368")
             + ellipse(200, 238, 94, 64, "#7ed37e")
             + poly([(200, 182), (248, 210), (232, 262), (168, 262),
                     (152, 210)], "#a8d97c")
             + circle(200, 116, 44, "#a8d97c")
             + eyes(200, 108, gap=17, r=6) + smile(200, 126, 14)
             + cheeks(200, 124, gap=30)
             + ellipse(86, 322, 34, 18, "#a8d97c", rotate=24)
             + ellipse(314, 322, 34, 18, "#a8d97c", rotate=-24))
        return svg(s, bg)
    if key == "snake":
        s = (ellipse(200, 316, 128, 44, "#7ed37e")
             + ellipse(200, 272, 100, 40, "#8fe08f")
             + path("M200 272 Q200 196 200 168", stroke="#7ed37e", sw=58)
             + ellipse(200, 140, 62, 52, "#8fe08f")
             + eyes(200, 132, gap=26, r=8) + cheeks(200, 156, gap=42)
             + path("M200 168 v18 M200 186 l-12 14 M200 186 l12 14",
                    stroke="#e64545", sw=6)
             + "".join(circle(x, y, 9, "#58b368", stroke=None)
                       for x, y in [(132, 316), (268, 308), (168, 272),
                                    (238, 268)]))
        return svg(s, bg)
    if key == "crocodile":
        s = (path("M84 268 Q84 176 168 158 L252 158 Q330 176 330 238 "
                  "Q330 300 252 312 L150 312 Q84 306 84 268 Z", fill="#7fb069")
             + circle(148, 146, 30, "#7fb069") + circle(224, 146, 30, "#7fb069")
             + circle(148, 142, 18, "#ffffff") + circle(224, 142, 18, "#ffffff")
             + circle(148, 146, 9, INK, stroke=None)
             + circle(224, 146, 9, INK, stroke=None)
             + path("M96 252 Q210 286 326 240", sw=7))
        for x in range(126, 320, 34):
            s += poly([(x, 262), (x + 14, 262), (x + 7, 282)], "#ffffff")
        s += circle(306, 214, 7, "#58b368", stroke=None) + cheeks(200, 226, gap=92)
        return svg(s, bg)
    if key == "fish":
        s = ('<g transform="translate(200 210) scale(2.6)">'
             + _fish("#f28c4b", belly="#ffe3c2") + "</g>"
             + circle(96, 104, 16, "#bfe0f7") + circle(128, 72, 11, "#bfe0f7")
             + circle(310, 96, 13, "#bfe0f7"))
        return svg(s, bg)
    if key == "dolphin":
        s = (path("M64 246 Q110 140 238 128 Q310 124 336 162 L358 184 "
                  "L330 196 Q306 190 296 206 Q300 258 226 292 Q140 326 "
                  "84 282 Q104 262 64 246 Z", fill="#7fb3d5")
             + poly([(196, 132), (228, 92), (240, 136)], "#5b8dd9")
             + poly([(84, 282), (44, 322), (96, 324)], "#5b8dd9")
             + path("M120 262 Q200 306 282 238 Q240 300 160 300 "
                    "Q124 292 120 262 Z", fill="#e3f0fb", stroke=None)
             + circle(286, 188, 9, INK, stroke=None)
             + path("M306 214 q18 8 30 -2", sw=6) + cheeks(262, 216, gap=0))
        return svg(s, bg)
    if key == "whale":
        s = (path("M62 238 Q70 140 196 128 Q318 140 338 232 Q344 300 "
                  "262 324 L128 324 Q64 312 62 238 Z", fill="#5b8dd9")
             + poly([(330, 220), (378, 176), (374, 244)], "#4a6fa5")
             + path("M76 272 Q200 322 330 262 Q320 324 220 330 L140 330 "
                    "Q84 322 76 272 Z", fill="#e3f0fb", stroke=None)
             + path("M170 128 q-16 -44 -44 -52 M196 124 q0 -48 -22 -64 "
                    "M222 128 q14 -44 42 -52", stroke="#7fc8e8", sw=9)
             + circle(128, 224, 10, INK, stroke=None)
             + path("M92 258 q24 16 52 8", sw=6) + cheeks(164, 250, gap=0))
        return svg(s, bg)
    if key == "octopus":
        s = path("M104 236 Q96 108 200 100 Q304 108 296 236 "
                 "Q272 262 248 236 Q224 264 200 238 Q176 264 152 236 "
                 "Q128 262 104 236 Z", fill="#f28ba8")
        for x in (118, 158, 200, 242, 282):
            s += path(f"M{x} 240 q-10 58 12 84", stroke="#f28ba8", sw=34)
            s += circle(x + 2, 292, 7, "#ffd9e2", stroke=None)
        s += eyes(200, 196, gap=42, r=10) + cheeks(200, 226, gap=70)
        s += ellipse(200, 226, 14, 10, "#c95a72", stroke=None)
        return svg(s, bg)
    if key == "squid":
        s = (poly([(154, 122), (112, 78), (138, 168)], "#e0789a")
             + poly([(246, 122), (288, 78), (262, 168)], "#e0789a")
             + path("M200 52 Q268 128 254 232 Q232 276 200 276 "
                    "Q168 276 146 232 Q132 128 200 52 Z", fill="#f2a7bb")
             + eyes(200, 216, gap=36, r=10) + cheeks(200, 244, gap=58)
             + smile(200, 240, 16))
        for x in (158, 182, 206, 230, 250):
            s += path(f"M{x} 268 q-6 42 8 62", stroke="#e0789a", sw=17)
        for x, y in [(176, 120), (224, 96), (238, 156)]:
            s += circle(x, y, 9, "#bfe0f7", stroke=None)
        return svg(s, bg)
    if key == "crab":
        s = (ellipse(200, 238, 104, 74, "#f2715c")
             + circle(84, 142, 44, "#f2715c") + circle(316, 142, 44, "#f2715c")
             + poly([(84, 142), (52, 104), (104, 112)], "#fde6e0")
             + poly([(316, 142), (348, 104), (296, 112)], "#fde6e0")
             + line(160, 190, 156, 146, stroke="#f2715c", sw=12)
             + line(240, 190, 244, 146, stroke="#f2715c", sw=12)
             + circle(156, 138, 20, "#ffffff") + circle(244, 138, 20, "#ffffff")
             + circle(156, 140, 10, INK, stroke=None)
             + circle(244, 140, 10, INK, stroke=None)
             + smile(200, 248, 26) + cheeks(200, 244, gap=66))
        for sx in (-1, 1):
            for i, y in enumerate((268, 298, 326)):
                s += path(f"M{200 + sx * 92} {y - 24} q{sx * 44} 6 {sx * 52} 34",
                          stroke="#f2715c", sw=13)
        return svg(s, bg)
    if key == "shrimp":
        s = path("M128 300 Q76 210 140 128 Q206 48 300 84 Q356 108 340 176 "
                 "Q326 232 258 228 Q316 196 292 140 Q268 92 206 116 "
                 "Q140 142 148 224 Q152 276 196 300 Z", fill="#f7a08a")
        for d in ("M150 168 q44 26 92 12", "M142 224 q48 30 100 16",
                  "M176 276 q40 18 78 4"):
            s += path(d, stroke="#e07856", sw=7)
        s += poly([(128, 300), (76, 340), (140, 344)], "#f2715c")
        s += poly([(150, 306), (122, 356), (178, 338)], "#f2715c")
        s += path("M292 96 Q340 52 376 58 M306 116 Q356 92 382 108",
                  stroke="#e07856", sw=7)
        s += circle(292, 142, 11, INK, stroke=None) + cheeks(262, 172, gap=0)
        return svg(s, bg)
    if key == "penguin":
        s = (ellipse(104, 238, 30, 66, "#3d5a73", rotate=18)
             + ellipse(296, 238, 30, 66, "#3d5a73", rotate=-18)
             + ellipse(200, 222, 104, 128, "#466a86")
             + ellipse(200, 256, 72, 92, "#ffffff", stroke=None)
             + eyes(200, 176, gap=38, r=10) + cheeks(200, 208, gap=64)
             + poly([(182, 198), (218, 198), (200, 222)], "#f59b23")
             + ellipse(158, 356, 34, 14, "#f59b23")
             + ellipse(242, 356, 34, 14, "#f59b23"))
        return svg(s, bg)
    if key == "owl":
        s = (poly([(116, 132), (104, 66), (168, 104)], "#a9744f")
             + poly([(284, 132), (296, 66), (232, 104)], "#a9744f")
             + ellipse(200, 224, 112, 122, "#b07a4f")
             + ellipse(200, 278, 70, 62, "#f7e3c2", stroke=None)
             + circle(156, 190, 40, "#ffffff") + circle(244, 190, 40, "#ffffff")
             + circle(156, 192, 17, INK, stroke=None)
             + circle(244, 192, 17, INK, stroke=None)
             + poly([(186, 224), (214, 224), (200, 244)], "#f59b23")
             + cheeks(200, 238, gap=84))
        for x, y in [(168, 272), (200, 286), (232, 272), (184, 306), (216, 306)]:
            s += path(f"M{x - 12} {y} q12 10 24 0", stroke="#c98d5e", sw=6)
        return svg(s, bg)
    if key == "duck":
        s = (ellipse(200, 252, 118, 88, "#ffffff")
             + circle(238, 146, 66, "#ffffff")
             + ellipse(282, 162, 42, 24, "#f59b23")
             + circle(248, 132, 10, INK, stroke=None)
             + cheeks(220, 168, gap=0)
             + path("M128 238 Q190 200 238 248 Q190 300 128 272 Z",
                    fill="#eef3f7")
             + poly([(96, 226), (52, 196), (70, 252)], "#ffffff"))
        return svg(s, bg)
    if key == "chicken":
        s = (ellipse(196, 262, 112, 86, "#ffffff")
             + circle(252, 152, 62, "#ffffff")
             + circle(224, 94, 20, "#e64545") + circle(252, 82, 23, "#e64545")
             + circle(280, 94, 20, "#e64545")
             + poly([(300, 146), (344, 162), (300, 180)], "#f59b23")
             + ellipse(292, 196, 15, 24, "#e64545")
             + circle(262, 140, 10, INK, stroke=None)
             + path("M126 244 Q188 206 236 254 Q188 306 126 278 Z",
                    fill="#f7ead2")
             + poly([(100, 232), (48, 182), (62, 256)], "#ffffff")
             + line(176, 344, 176, 368, stroke="#f59b23", sw=8)
             + line(224, 344, 224, 368, stroke="#f59b23", sw=8))
        return svg(s, bg)
    if key == "chick":
        s = (circle(200, 226, 108, "#f7d774")
             + path("M200 120 q-6 -34 -30 -44 M206 118 q8 -34 34 -40",
                    stroke="#e8a34e", sw=9)
             + eyes(200, 204, gap=42, r=10) + cheeks(200, 242, gap=72)
             + poly([(182, 232), (218, 232), (200, 256)], "#f59b23")
             + ellipse(104, 262, 26, 44, "#f2c14e", rotate=24)
             + ellipse(296, 262, 26, 44, "#f2c14e", rotate=-24)
             + line(172, 330, 172, 356, stroke="#f59b23", sw=8)
             + line(228, 330, 228, 356, stroke="#f59b23", sw=8))
        return svg(s, bg)
    if key == "butterfly":
        s = ""
        for sx in (-1, 1):
            s += ellipse(200 + sx * 82, 168, 76, 58, "#a55eea", rotate=sx * -24)
            s += ellipse(200 + sx * 74, 272, 62, 50, "#ef6aa5", rotate=sx * 24)
            s += circle(200 + sx * 92, 158, 17, "#f7d774", stroke=None)
            s += circle(200 + sx * 72, 278, 13, "#ffffff", stroke=None)
            s += path(f"M200 116 Q{200 + sx * 44} 66 {200 + sx * 76} 62",
                      sw=7)
            s += circle(200 + sx * 80, 62, 11, "#f2c14e")
        s += ellipse(200, 224, 30, 104, "#6b4a8a")
        s += eyes(200, 150, gap=13, r=6) + smile(200, 166, 11)
        s += cheeks(200, 166, gap=22)
        return svg(s, bg)
    if key == "bee":
        s = (ellipse(138, 138, 58, 34, "#dff3fb", rotate=-28)
             + ellipse(262, 138, 58, 34, "#dff3fb", rotate=28)
             + ellipse(200, 238, 104, 96, "#f7d774")
             + path("M120 252 Q200 284 280 252 L274 278 Q200 308 126 278 Z",
                    fill=INK, stroke=None)
             + path("M140 302 Q200 326 260 302 L246 326 Q200 342 154 326 Z",
                    fill=INK, stroke=None)
             + poly([(188, 330), (212, 330), (200, 366)], INK)
             + eyes(200, 206, gap=40, r=10) + cheeks(200, 238, gap=68)
             + smile(200, 232, 20))
        return svg(s, bg)
    raise ValueError(f"知らない動物: {key}")


# ------------------------------------------------------- からだ

# (絵の名前, ことば, タグ)
BODY = [
    ("hair", "かみ", "かお"),
    ("head", "あたま", "かお"),
    ("face", "かお", "かお"),
    ("eye", "め", "かお"),
    ("ear", "みみ", "かお"),
    ("nose", "はな", "かお"),
    ("cheek", "ほっぺ", "かお"),
    ("mouth", "くち", "かお"),
    ("tooth", "は", "かお"),
    ("tongue", "した", "かお"),
    ("neck", "くび", "からだ"),
    ("shoulder", "かた", "からだ"),
    ("arm", "うで", "からだ"),
    ("hand", "て", "からだ"),
    ("finger", "ゆび", "からだ"),
    ("chest", "むね", "からだ"),
    ("belly", "おなか", "からだ"),
    ("navel", "へそ", "からだ"),
    ("back", "せなか", "からだ"),
    ("bottom", "おしり", "からだ"),
    ("leg", "あし", "からだ"),
    ("knee", "ひざ", "からだ"),
    ("toe", "つまさき", "からだ"),
    ("heel", "かかと", "からだ"),
]

SKIN = "#ffe3c2"
HAIR = "#6b4a35"
ACCENT = "#e64545"


def _ring(cx, cy, rx, ry=None):
    ry = rx if ry is None else ry
    return (f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="none" '
            f'stroke="{ACCENT}" stroke-width="8" stroke-dasharray="14 10" '
            f'stroke-linecap="round"/>')


def body_svg(key: str) -> str:
    """同じ子の絵で、ことばの場所だけ赤く囲む。せなか・おしりは後ろ姿。"""
    back = key in ("back", "bottom")
    hair = ACCENT if key == "hair" else HAIR
    s = ""
    # あしとくつ
    for sx in (-1, 1):
        x = 200 + sx * 38
        leg_fill = ACCENT if key == "leg" and sx < 0 else SKIN
        s += rect(x - 20, 300, 40, 58, leg_fill, rx=16)
        shoe = SKIN if key in ("toe", "heel") else "#4a90d9"
        s += ellipse(x + sx * 4, 366, 34, 17, shoe)
    # うでとて
    for sx in (-1, 1):
        arm_fill = ACCENT if key == "arm" and sx < 0 else SKIN
        arm = (f"M{200 + sx * 62} 212 Q{200 + sx * 104} 252 "
               f"{200 + sx * 100} 306")
        s += path(arm, stroke=INK, sw=40)
        s += path(arm, stroke=arm_fill, sw=30)
        hand_fill = ACCENT if key == "hand" and sx < 0 else SKIN
        s += circle(200 + sx * 100, 314, 24, hand_fill)
    if key == "finger":
        # 左手のゆびを 1 本だけ赤く、長く描く
        for i, dx in enumerate((-17, -6, 6, 17)):
            top = 258 - (12 if i in (1, 2) else 0)
            s += line(100 + dx, 302, 100 + dx, top, stroke=INK, sw=16)
            s += line(100 + dx, 302, 100 + dx, top,
                      stroke=ACCENT if i == 1 else SKIN, sw=10)
    # 体（シャツとズボン）
    s += path("M138 196 Q200 176 262 196 L272 286 Q200 306 128 286 Z",
              fill="#58b368")
    if key == "chest":
        s += path("M146 204 Q200 188 254 204 L258 252 Q200 268 142 252 Z",
                  fill=ACCENT)
    if key == "back":
        s += path("M146 204 Q200 188 254 204 L262 282 Q200 298 138 282 Z",
                  fill=ACCENT)
    if key == "belly":
        s += ellipse(200, 262, 46, 34, SKIN)
    if key == "navel":
        s += ellipse(200, 262, 46, 34, SKIN) + circle(200, 262, 8, ACCENT,
                                                       stroke=None)
    pants = ACCENT if key == "bottom" else "#4a6fa5"
    s += path("M132 282 L268 282 L262 330 L212 330 L200 306 L188 330 "
              "L138 330 Z", fill=pants)
    if key == "shoulder":
        s += circle(140, 204, 26, ACCENT, stroke=None)
    if key == "leg":
        s += rect(140, 284, 44, 74, ACCENT, rx=14)
    if key == "knee":
        s += circle(162, 344, 16, ACCENT, stroke=None)
    # くびと頭
    neck_fill = ACCENT if key == "neck" else SKIN
    s += rect(182, 168, 36, 36, neck_fill, rx=10)
    s += circle(200, 108, 74, SKIN)
    # みみ
    for sx in (-1, 1):
        ear_fill = ACCENT if key == "ear" and sx < 0 else SKIN
        s += circle(200 + sx * 72, 116, 18, ear_fill)
    # かみ
    if back:
        s += path("M126 108 Q126 30 200 30 Q274 30 274 108 Q274 168 240 178 "
                  "Q200 162 160 178 Q126 168 126 108 Z", fill=hair)
    else:
        s += path("M126 104 Q124 32 200 30 Q276 32 274 104 Q252 58 214 66 "
                  "Q236 44 200 40 Q150 44 140 84 Q132 96 126 104 Z", fill=hair)
    if not back:
        eye_r = 15 if key == "eye" else 8
        s += circle(168, 112, eye_r, ACCENT if key == "eye" else INK,
                    stroke=None)
        s += circle(232, 112, 8, INK, stroke=None)
        s += ellipse(146, 140, 16, 10,
                     ACCENT if key == "cheek" else "#ffb3a7", stroke=None)
        s += ellipse(254, 140, 16, 10, "#ffb3a7", stroke=None)
        if key == "nose":
            s += circle(200, 132, 15, ACCENT, stroke=None)
        else:
            s += path("M200 124 q8 10 0 16", sw=5)
        if key == "mouth":
            s += ellipse(200, 154, 26, 17, ACCENT)
        elif key == "tooth":
            s += (path("M176 146 Q200 168 224 146 Q200 156 176 146 Z",
                       fill="#8a3b3b")
                  + rect(188, 148, 24, 20, "#ffffff", rx=4)
                  + line(200, 148, 200, 168, sw=4))
        elif key == "tongue":
            s += (path("M176 146 Q200 168 224 146 Q200 156 176 146 Z",
                       fill="#8a3b3b")
                  + path("M186 156 h28 v16 q-14 12 -28 0 Z", fill="#f28ba8"))
        else:
            s += path("M182 148 Q200 164 218 148", sw=6)
    # 囲み。色だけでは分かりにくい場所に付ける。
    rings = {
        "head": (200, 108, 88), "face": (200, 116, 66, 60),
        "eye": (168, 112, 30), "ear": (128, 116, 32),
        "nose": (200, 132, 32), "cheek": (146, 140, 32, 24),
        "mouth": (200, 154, 42, 32), "tooth": (200, 158, 40, 32),
        "tongue": (200, 162, 40, 34), "neck": (200, 186, 40, 30),
        "shoulder": (140, 204, 42), "arm": (92, 262, 40, 58),
        "hand": (100, 314, 40), "finger": (95, 282, 42, 52),
        "chest": (200, 228, 62, 44), "belly": (200, 262, 62, 48),
        "navel": (200, 262, 44, 36), "back": (200, 238, 74, 58),
        "bottom": (200, 306, 76, 44), "leg": (162, 330, 40, 52),
        "knee": (162, 344, 34), "toe": (146, 366, 36, 28),
        "heel": (196, 366, 36, 28), "hair": (200, 66, 82, 52),
    }
    if key in ("toe", "heel"):
        # 正面からは つまさき・かかと が見分けにくいので、横向きの足を添える
        s += circle(296, 308, 72, "#ffffff", sw=6)
        s += path("M262 262 L262 322 Q262 340 282 340 L344 340 "
                  "Q362 340 358 326 Q354 312 330 308 L292 300 "
                  "Q272 294 262 262 Z", fill=SKIN)
        if key == "toe":
            s += circle(346, 326, 17, ACCENT, stroke=None)
            s += _ring(346, 326, 30, 26)
        else:
            s += circle(272, 328, 16, ACCENT, stroke=None)
            s += _ring(272, 328, 30, 26)
    elif key in rings:
        s += _ring(*rings[key])
    return svg(s, "#fdf6e9")



# ------------------------------------------------------- たべもの

# (絵の名前, ひらがな, カタカナ, 読み, タグ)
# ひらがな／カタカナが None の語は、その冊には入らない。
# カタカナが "*" の語は、ひらがなをそのままカタカナに直して両方に入れる。
# 「ケーキ」「カレー」のように長音符が要る語はひらがなでは書けない
# （ひらがなに「ー」は無い）ので、カタカナ版だけに入れる。逆に
# 「みそしる」「たこやき」のような和食はひらがな版だけにする。
# 両方とも 40 語で、くだもの・やさい・ごはん・おやつの順に並ぶ。
FOODS = [
    # くだもの
    ("apple", "りんご", "*", "りんご", "くだもの"),
    ("mikan", "みかん", "*", "みかん", "くだもの"),
    ("strawberry", "いちご", "*", "いちご", "くだもの"),
    ("banana", "ばなな", "*", "ばなな", "くだもの"),
    ("watermelon", "すいか", "*", "すいか", "くだもの"),
    ("peach", "もも", "*", "もも", "くだもの"),
    ("grapes", "ぶどう", "*", "ぶどう", "くだもの"),
    ("pear", "なし", None, "なし", "くだもの"),
    ("persimmon", "かき", None, "かき", "くだもの"),
    ("chestnut", "くり", None, "くり", "くだもの"),
    ("plum", "うめ", None, "うめ", "くだもの"),
    ("melon", None, "メロン", "めろん", "くだもの"),
    ("lemon", None, "レモン", "れもん", "くだもの"),
    ("kiwi", None, "キウイ", "きうい", "くだもの"),
    ("pineapple", None, "パイナップル", "ぱいなっぷる", "くだもの"),
    ("mango", None, "マンゴー", "まんごー", "くだもの"),
    # やさい
    ("tomato", "とまと", "*", "とまと", "やさい"),
    ("carrot", "にんじん", "*", "にんじん", "やさい"),
    ("potato", "じゃがいも", "*", "じゃがいも", "やさい"),
    ("corn", "とうもろこし", "*", "とうもろこし", "やさい"),
    ("cucumber", "きゅうり", None, "きゅうり", "やさい"),
    ("eggplant", "なす", None, "なす", "やさい"),
    ("pumpkin", "かぼちゃ", None, "かぼちゃ", "やさい"),
    ("onion", "たまねぎ", None, "たまねぎ", "やさい"),
    ("sweetpotato", "さつまいも", None, "さつまいも", "やさい"),
    ("shiitake", "しいたけ", None, "しいたけ", "やさい"),
    ("bellpepper", None, "ピーマン", "ぴーまん", "やさい"),
    ("broccoli", None, "ブロッコリー", "ぶろっこりー", "やさい"),
    ("cabbage", None, "キャベツ", "きゃべつ", "やさい"),
    # ごはん・おかず
    ("rice", "ごはん", None, "ごはん", "ごはん"),
    ("onigiri", "おにぎり", "*", "おにぎり", "ごはん"),
    ("bread", "ぱん", "*", "ぱん", "ごはん"),
    ("udon", "うどん", "*", "うどん", "ごはん"),
    ("soba", "そば", None, "そば", "ごはん"),
    ("sushi", "すし", "*", "すし", "ごはん"),
    ("salmon", "さけ", "*", "さけ", "おかず"),
    ("egg", "たまご", "*", "たまご", "おかず"),
    ("misosoup", "みそしる", None, "みそしる", "おかず"),
    ("tofu", "とうふ", None, "とうふ", "おかず"),
    ("natto", "なっとう", None, "なっとう", "おかず"),
    ("takoyaki", "たこやき", None, "たこやき", "おかず"),
    ("curry", None, "カレー", "かれー", "ごはん"),
    ("ramen", None, "ラーメン", "らーめん", "ごはん"),
    ("pizza", None, "ピザ", "ぴざ", "ごはん"),
    ("hamburg", None, "ハンバーグ", "はんばーぐ", "おかず"),
    ("sandwich", None, "サンドイッチ", "さんどいっち", "ごはん"),
    # おやつ・のみもの
    ("mochi", "おもち", None, "おもち", "おやつ"),
    ("dango", "だんご", None, "だんご", "おやつ"),
    ("senbei", "せんべい", None, "せんべい", "おやつ"),
    ("tea", "おちゃ", None, "おちゃ", "のみもの"),
    ("pudding", "ぷりん", "*", "ぷりん", "おやつ"),
    ("icecream", "あいす", "*", "あいす", "おやつ"),
    ("milk", "ぎゅうにゅう", "*", "ぎゅうにゅう", "のみもの"),
    ("cheese", None, "チーズ", "ちーず", "おやつ"),
    ("yogurt", None, "ヨーグルト", "よーぐると", "おやつ"),
    ("cake", None, "ケーキ", "けーき", "おやつ"),
    ("cookie", None, "クッキー", "くっきー", "おやつ"),
    ("donut", None, "ドーナツ", "どーなつ", "おやつ"),
    ("chocolate", None, "チョコレート", "ちょこれーと", "おやつ"),
    ("juice", None, "ジュース", "じゅーす", "のみもの"),
]

FOOD_BG = ["#fdf0dc", "#fde8ef", "#e6f4e3", "#e3f0fb", "#efe7fb", "#e0f2f1"]


def _food_face(cx=200, cy=216, gap=34):
    """食べ物に付ける小さい顔。どうぶつと同じ「かわいい」寄せ方。"""
    return (eyes(cx, cy, gap=gap, r=8) + cheeks(cx, cy + 24, gap=gap + 26)
            + smile(cx, cy + 20, 16))


def _plate(cy=308, rx=132):
    return (ellipse(200, cy, rx, 34, "#ffffff")
            + ellipse(200, cy - 4, rx - 34, 22, "#eef3f7", stroke=None))


def _big_icon(name, face_cy=None):
    """都道府県の特色の絵を大きくして、顔を足す。"""
    s = f'<g transform="translate(200 204) scale(2.65)">{icon(name)}</g>'
    if face_cy is not None:
        s += _food_face(200, face_cy)
    return s


def food_svg(key: str, index: int) -> str:
    bg = FOOD_BG[index % len(FOOD_BG)]
    # 特色の絵と共通のものは大きくして顔を付ける
    reused = {
        "apple": 232, "mikan": 238, "strawberry": 224, "peach": 238,
        "grapes": 252, "pear": 244, "mango": 238, "onigiri": 196,
    }
    if key in reused:
        return svg(_big_icon(key, face_cy=reused[key]), bg)
    if key == "watermelon":
        return svg(_big_icon("watermelon") + _food_face(200, 262, gap=40), bg)
    if key in ("udon", "soba", "natto"):
        return svg(_big_icon(key) + _food_face(200, 264, gap=36), bg)
    if key == "takoyaki":
        return svg(_plate(330) + _big_icon("takoyaki"), bg)

    if key == "banana":
        s = (path("M104 84 Q84 268 228 336 Q312 368 356 322 "
                  "Q268 330 186 262 Q100 190 138 76 Z", fill="#f7d774")
             + path("M138 96 Q122 232 224 300", stroke="#e8a34e", sw=8)
             + rect(118, 48, 30, 44, "#8a5a3b", rx=11)
             + _food_face(206, 244, gap=32))
        return svg(s, bg)
    if key == "persimmon":
        s = (circle(200, 232, 104, "#f28c4b")
             + poly([(140, 148), (200, 122), (260, 148), (232, 168),
                     (168, 168)], "#58b368")
             + rect(190, 96, 20, 34, "#6b4a35", rx=8)
             + _food_face(200, 226))
        return svg(s, bg)
    if key == "chestnut":
        s = (path("M200 84 Q292 150 292 238 Q292 326 200 326 "
                  "Q108 326 108 238 Q108 150 200 84 Z", fill="#a9744f")
             + path("M116 262 Q200 306 284 262 Q280 326 200 326 "
                    "Q120 326 116 262 Z", fill="#e8c39e")
             + _food_face(200, 208))
        return svg(s, bg)
    if key == "plum":
        s = (circle(200, 228, 100, "#a8d97c")
             + path("M200 132 Q186 228 200 322", stroke="#7fb069", sw=7)
             + path("M200 128 Q204 96 228 82", sw=9)
             + leaf(206, 104)
             + _food_face(200, 222))
        return svg(s, bg)
    if key == "melon":
        s = (circle(200, 224, 112, "#a8d97c")
             + path("M200 112 Q206 84 232 72", stroke="#58b368", sw=11))
        for d in ("M128 150 Q104 224 128 298", "M272 150 Q296 224 272 298",
                  "M108 196 Q200 226 292 196", "M112 258 Q200 286 288 258"):
            s += path(d, stroke="#eef7dc", sw=7)
        return svg(s + _food_face(200, 220), bg)
    if key == "lemon":
        s = (ellipse(200, 224, 118, 88, "#f7d774", rotate=-18)
             + circle(96, 262, 24, "#f7d774") + circle(304, 186, 24, "#f7d774")
             + leaf(238, 118)
             + _food_face(200, 218))
        return svg(s, bg)
    if key == "kiwi":
        s = (circle(200, 216, 112, "#8a5a3b")
             + circle(200, 216, 96, "#a8d97c", stroke=None)
             + ellipse(200, 216, 40, 34, "#eef7dc", stroke=None))
        for a in range(0, 360, 30):
            s += (f'<g transform="rotate({a} 200 216)">'
                  + ellipse(200, 156, 6, 11, INK, stroke=None) + "</g>")
        return svg(s + _food_face(200, 216, gap=26), bg)
    if key == "pineapple":
        s = ""
        for dx, rot in ((-44, -28), (0, 0), (44, 28)):
            s += ellipse(200 + dx, 92, 24, 62, "#58b368", rotate=rot)
        s += ellipse(200, 238, 92, 104, "#f2c14e")
        for d in ("M140 168 L260 308", "M260 168 L140 308",
                  "M116 224 L284 224", "M200 140 L200 336"):
            s += path(d, stroke="#d99a26", sw=6)
        return svg(s + _food_face(200, 234), bg)
    if key == "tomato":
        s = (circle(200, 234, 106, "#e64545")
             + poly([(128, 156), (172, 176), (188, 132), (212, 172),
                     (240, 132), (244, 178), (276, 158), (252, 196),
                     (148, 196)], "#58b368")
             + _food_face(200, 238))
        return svg(s, bg)
    if key == "carrot":
        s = ""
        for dx, rot in ((-36, -24), (0, 0), (36, 24)):
            s += ellipse(200 + dx, 96, 20, 58, "#58b368", rotate=rot)
        s += path("M142 156 Q200 132 258 156 Q246 262 200 344 "
                  "Q154 262 142 156 Z", fill="#f28c4b")
        s += path("M168 216 h44 M182 272 h36", stroke="#d97a36", sw=8)
        return svg(s + _food_face(200, 196, gap=30), bg)
    if key == "potato":
        s = (ellipse(200, 224, 116, 92, "#e8c39e", rotate=-12)
             + "".join(circle(x, y, 9, "#c99a68", stroke=None)
                       for x, y in [(140, 186), (262, 176), (282, 258),
                                    (128, 272)])
             + _food_face(200, 220))
        return svg(s, bg)
    if key == "corn":
        s = (path("M128 330 Q96 210 148 150 Q150 262 196 330 Z", fill="#7ed37e")
             + path("M272 330 Q304 210 252 150 Q250 262 204 330 Z",
                    fill="#58b368")
             + rect(148, 76, 104, 252, "#f7d774", rx=48))
        for x in (176, 200, 224):
            s += line(x, 92, x, 312, stroke="#e8a34e", sw=6)
        for y in (132, 176, 220, 264):
            s += line(154, y, 246, y, stroke="#e8a34e", sw=6)
        return svg(s + _food_face(200, 196, gap=28), bg)
    if key == "cucumber":
        s = (rect(64, 156, 240, 92, "#58b368", rx=46)
             + circle(316, 202, 44, "#a8d97c")
             + circle(316, 202, 27, "#eef7dc", stroke=None)
             + path("M96 182 h176 M96 224 h176", stroke="#3f9151", sw=8)
             + _food_face(176, 196, gap=32))
        return svg(s, bg)
    if key == "eggplant":
        s = (path("M252 118 Q330 190 300 282 Q272 352 186 340 "
                  "Q104 328 108 244 Q112 168 196 138 Q228 128 252 118 Z",
                  fill="#7d5ba6")
             + poly([(196, 146), (232, 96), (262, 138), (300, 116),
                     (282, 168), (220, 176)], "#58b368")
             + ellipse(168, 224, 26, 58, "#a98fd0", stroke=None, rotate=18)
             + _food_face(212, 240))
        return svg(s, bg)
    if key == "pumpkin":
        s = (ellipse(200, 238, 122, 96, "#58b368")
             + ellipse(200, 238, 76, 96, "#6fbf73")
             + ellipse(200, 238, 34, 96, "#7ed37e")
             + rect(186, 104, 28, 44, "#3f9151", rx=10)
             + _food_face(200, 232))
        return svg(s, bg)
    if key == "onion":
        s = (path("M200 96 Q292 168 292 248 Q292 334 200 334 "
                  "Q108 334 108 248 Q108 168 200 96 Z", fill="#f3e2c2")
             + path("M200 110 Q150 200 152 326 M200 110 Q250 200 248 326",
                    stroke="#d9b380", sw=7)
             + path("M200 96 q-4 -30 -24 -44 M204 96 q10 -28 34 -38",
                    stroke="#a8d97c", sw=10)
             + _food_face(200, 238))
        return svg(s, bg)
    if key == "sweetpotato":
        s = (ellipse(200, 224, 78, 122, "#a55eea", rotate=24)
             + ellipse(172, 196, 30, 66, "#c39bd8", stroke=None, rotate=24)
             + _food_face(200, 228, gap=32))
        return svg(s, bg)
    if key == "shiitake":
        s = (path("M76 218 Q84 106 200 100 Q316 106 324 218 "
                  "Q262 246 200 246 Q138 246 76 218 Z", fill="#a9744f")
             + rect(168, 238, 64, 78, "#f3e2c2", rx=22)
             + circle(150, 164, 15, "#e8c39e", stroke=None)
             + circle(248, 150, 12, "#e8c39e", stroke=None)
             + _food_face(200, 196, gap=38))
        return svg(s, bg)
    if key == "bellpepper":
        s = (path("M128 162 Q104 300 160 330 Q200 348 240 330 "
                  "Q296 300 272 162 Q236 138 200 152 Q164 138 128 162 Z",
                  fill="#58b368")
             + path("M164 160 Q152 252 168 324 M236 160 Q248 252 232 324",
                    stroke="#3f9151", sw=7)
             + rect(184, 96, 32, 52, "#3f9151", rx=12)
             + _food_face(200, 238))
        return svg(s, bg)
    if key == "broccoli":
        s = (path("M172 330 L186 238 L214 238 L228 330 Z", fill="#a8d97c"))
        for x, y, r in [(128, 190, 56), (200, 142, 66), (272, 190, 56),
                        (158, 228, 48), (242, 228, 48)]:
            s += circle(x, y, r, "#3f9151")
        return svg(s + _food_face(200, 282, gap=24), bg)
    if key == "cabbage":
        s = (circle(200, 222, 112, "#a8d97c")
             + path("M112 190 Q150 140 214 132 Q160 176 158 250 "
                    "Q156 316 206 334", stroke="#7fb069", sw=8)
             + path("M288 190 Q250 140 190 132 Q244 180 244 252 "
                    "Q244 316 198 334", stroke="#7fb069", sw=8)
             + ellipse(200, 336, 34, 16, "#eef7dc")
             + _food_face(200, 228))
        return svg(s, bg)
    if key == "rice":
        s = (ellipse(200, 176, 104, 62, "#ffffff")
             + circle(152, 150, 42, "#ffffff") + circle(248, 150, 42, "#ffffff")
             + circle(200, 128, 48, "#ffffff")
             + path("M92 196 A108 108 0 0 0 308 196 Z", fill="#4a6fa5")
             + rect(156, 292, 88, 18, "#4a6fa5", rx=6)
             + _food_face(200, 238, gap=36))
        return svg(s, bg)
    if key == "bread":
        s = (path("M104 316 L104 196 Q104 104 200 104 Q296 104 296 196 "
                  "L296 316 Z", fill="#f2c14e")
             + path("M128 292 L128 202 Q128 128 200 128 Q272 128 272 202 "
                    "L272 292 Z", fill="#fbeec2", stroke=None)
             + _food_face(200, 222))
        return svg(s, bg)
    if key == "sushi":
        s = _plate(330, rx=150)
        for dx, top in ((-88, "#f28c4b"), (0, "#e64545"), (88, "#f2a7bb")):
            s += ellipse(200 + dx, 258, 60, 58, "#ffffff")
            s += path(f"M{200 + dx - 58} 240 Q{200 + dx} 178 {200 + dx + 58} 240 "
                      f"Q{200 + dx} 270 {200 + dx - 58} 240 Z", fill=top)
        s += _food_face(200, 266, gap=28)
        return svg(s, bg)
    if key == "salmon":
        s = _plate(330, rx=148)
        s += (path("M84 250 Q88 168 190 152 L292 168 Q330 190 322 252 "
                   "Q314 308 220 312 L140 306 Q88 300 84 250 Z",
                   fill="#f7a08a")
              + path("M92 282 Q200 308 318 278 Q312 310 220 314 L140 308 "
                     "Q96 304 92 282 Z", fill="#8d99ae")
              + path("M126 196 Q210 230 296 202 M122 246 Q210 278 300 248",
                     stroke="#ffffff", sw=12)
              + _food_face(204, 228, gap=38))
        return svg(s, bg)
    if key == "egg":
        s = (ellipse(200, 218, 96, 116, "#ffffff")
             + circle(200, 248, 52, "#f59b23")
             + _food_face(200, 248, gap=28))
        return svg(s, bg)
    if key == "misosoup":
        s = (ellipse(200, 188, 126, 40, "#d9a066")
             + rect(150, 178, 34, 30, "#ffffff", rx=6)
             + rect(224, 184, 30, 26, "#ffffff", rx=6)
             + circle(200, 186, 13, "#58b368", stroke=None)
             + path("M74 188 A126 126 0 0 0 326 188 Z", fill="#8a3b3b")
             + rect(150, 304, 100, 20, "#8a3b3b", rx=6)
             + path("M164 140 q-14 -24 0 -44 M216 140 q-14 -24 0 -44",
                    stroke="#b8c4ce", sw=9)
             + _food_face(200, 244, gap=40))
        return svg(s, bg)
    if key == "tofu":
        s = _plate(330)
        s += (rect(112, 148, 176, 160, "#ffffff", rx=18)
              + rect(112, 148, 176, 34, "#eef3f7", rx=16)
              + circle(200, 132, 22, "#58b368")
              + _food_face(200, 238))
        return svg(s, bg)
    if key == "curry":
        s = _plate(332, rx=152)
        s += (ellipse(200, 248, 140, 78, "#ffffff")
              + path("M200 178 Q326 192 334 258 Q326 320 212 324 "
                     "Q200 256 200 178 Z", fill="#c97b3d")
              + circle(252, 238, 17, "#e8a34e") + circle(282, 278, 14, "#f28c4b")
              + circle(232, 288, 13, "#a8d97c")
              + _food_face(148, 252, gap=26))
        return svg(s, bg)
    if key == "ramen":
        s = (ellipse(200, 190, 112, 38, "#f2c14e")
             + path("M118 182 q20 -18 40 0 q20 18 40 0 q20 -18 40 0 "
                    "q20 18 40 0", stroke="#fbeec2", sw=12)
             + circle(138, 176, 26, "#ffffff")
             + circle(138, 176, 13, "#f59b23", stroke=None)
             + circle(268, 180, 24, "#ffffff")
             + path("M268 164 a16 16 0 1 1 -12 26 a10 10 0 1 0 8 -16",
                    stroke="#ef6aa5", sw=7)
             + path("M88 190 A112 112 0 0 0 312 190 Z", fill="#e4572e")
             + rect(152, 292, 96, 18, "#e4572e", rx=6)
             + line(238, 160, 322, 76, sw=9) + line(262, 168, 338, 102, sw=9)
             + _food_face(200, 242, gap=36))
        return svg(s, bg)
    if key == "pizza":
        s = (poly([(96, 116), (304, 116), (200, 348)], "#f7d774")
             + path("M96 116 Q200 84 304 116 L292 148 Q200 122 108 148 Z",
                    fill="#e8a34e"))
        for x, y in [(162, 176), (238, 176), (200, 244)]:
            s += circle(x, y, 25, "#e64545")
        for x, y in [(200, 150), (150, 226), (252, 226)]:
            s += circle(x, y, 11, "#58b368", stroke=None)
        return svg(s + _food_face(200, 208, gap=30), bg)
    if key == "hamburg":
        s = _plate(322)
        s += (ellipse(200, 256, 116, 64, "#8a5a3b")
              + path("M104 240 Q200 196 296 240 Q296 272 252 262 "
                     "Q226 292 196 264 Q160 290 140 260 Q104 272 104 240 Z",
                    fill="#6b4a35")
              + circle(88, 286, 24, "#f28c4b") + circle(314, 286, 24, "#a8d97c")
              + _food_face(200, 258, gap=38))
        return svg(s, bg)
    if key == "sandwich":
        # 三角のサンドイッチを 2 つ。断面に具の層が見える
        s = _plate(338, rx=152)
        for dx in (-76, 76):
            cx = 200 + dx
            s += poly([(cx - 74, 312), (cx + 74, 312), (cx, 168)], "#fbeec2")
            s += path(f"M{cx - 52} 272 Q{cx} 252 {cx + 52} 272",
                      stroke="#a8d97c", sw=14)
            s += path(f"M{cx - 36} 238 Q{cx} 222 {cx + 36} 238",
                      stroke="#f28ba8", sw=13)
            s += path(f"M{cx - 74} 312 L{cx} 168 L{cx + 74} 312",
                      stroke="#e8a34e", sw=12)
        s += _food_face(200, 286, gap=30)
        return svg(s, bg)
    if key == "mochi":
        s = _plate(326)
        s += (ellipse(200, 256, 104, 72, "#ffffff")
              + ellipse(200, 208, 78, 52, "#ffffff")
              + circle(200, 158, 34, "#f28ba8")
              + _food_face(200, 262, gap=38))
        return svg(s, bg)
    if key == "dango":
        s = line(200, 356, 200, 84, stroke="#a9744f", sw=12)
        for y, color in [(128, "#f28ba8"), (208, "#ffffff"), (288, "#a8d97c")]:
            s += circle(200, y, 52, color)
        return svg(s + _food_face(200, 208, gap=26), bg)
    if key == "senbei":
        s = (circle(200, 216, 112, "#e8a34e")
             + "".join(circle(x, y, 8, "#c97b3d", stroke=None)
                       for x, y in [(140, 158), (258, 146), (292, 232),
                                    (128, 262), (200, 306)])
             + path("M118 216 Q200 188 282 216", stroke="#c97b3d", sw=8)
             + _food_face(200, 224))
        return svg(s, bg)
    if key == "tea":
        s = (path("M118 168 L282 168 L262 326 Q200 344 138 326 Z",
                  fill="#7fb3d5")
             + ellipse(200, 168, 82, 24, "#a8d97c")
             + path("M282 200 Q340 216 322 262 Q308 296 268 288", sw=14)
             + path("M168 124 q-14 -24 0 -44 M222 124 q-14 -24 0 -44",
                    stroke="#b8c4ce", sw=9)
             + _food_face(200, 246, gap=34))
        return svg(s, bg)
    if key == "pudding":
        s = _plate(330)
        s += (path("M128 316 L148 176 Q200 152 252 176 L272 316 Z",
                   fill="#f7d774")
              + path("M148 176 Q200 152 252 176 Q246 214 218 202 "
                     "Q200 228 178 204 Q152 216 148 176 Z", fill="#c97b3d")
              + circle(200, 140, 24, "#e64545")
              + _food_face(200, 262, gap=34))
        return svg(s, bg)
    if key == "icecream":
        s = (poly([(138, 216), (262, 216), (200, 356)], "#e8c39e")
             + path("M156 252 L232 322 M244 252 L176 330", stroke="#c99a68",
                    sw=7)
             + circle(200, 158, 78, "#f28ba8")
             + circle(146, 196, 44, "#f28ba8") + circle(254, 196, 44, "#f28ba8")
             + circle(200, 76, 22, "#e64545")
             + _food_face(200, 162, gap=32))
        return svg(s, bg)
    if key == "milk":
        s = (path("M156 118 L244 118 L256 336 Q200 352 144 336 Z",
                  fill="#ffffff")
             + rect(150, 78, 100, 44, "#4a90d9", rx=12)
             + rect(152, 196, 96, 92, "#bfe0f7", rx=10)
             + _food_face(200, 238, gap=26))
        return svg(s, bg)
    if key == "cheese":
        # 横から見たくさび形。穴が見える
        s = (poly([(76, 292), (324, 292), (324, 168)], "#f7d774")
             + poly([(76, 292), (324, 168), (292, 140), (76, 252)], "#fbeec2"))
        for x, y, r in [(168, 262, 22), (262, 262, 17), (282, 214, 14),
                        (214, 232, 12)]:
            s += circle(x, y, r, "#e8a34e", stroke=None)
        return svg(s + _food_face(220, 252, gap=30), bg)
    if key == "yogurt":
        s = (path("M124 164 L276 164 L258 330 Q200 346 142 330 Z",
                  fill="#ffffff")
             + ellipse(200, 164, 76, 24, "#f28ba8")
             + rect(132, 216, 136, 72, "#bfe0f7", rx=12)
             + circle(200, 132, 26, "#e64545") + leaf(206, 112)
             + _food_face(200, 252, gap=32))
        return svg(s, bg)
    if key == "cake":
        s = _plate(334)
        s += (rect(104, 216, 192, 104, "#ffffff", rx=14)
              + rect(104, 262, 192, 26, "#f28ba8", rx=10)
              + path("M104 230 Q136 258 168 230 Q200 258 232 230 "
                     "Q264 258 296 230 L296 216 L104 216 Z", fill="#ffffff")
              + circle(146, 192, 28, "#e64545") + circle(200, 178, 30, "#e64545")
              + circle(254, 192, 28, "#e64545")
              + _food_face(200, 286, gap=36))
        return svg(s, bg)
    if key == "cookie":
        s = (circle(200, 218, 112, "#e8c39e")
             + "".join(circle(x, y, 15, "#6b4a35", stroke=None)
                       for x, y in [(142, 164), (252, 150), (288, 240),
                                    (128, 262), (212, 300)])
             + _food_face(200, 222))
        return svg(s, bg)
    if key == "donut":
        s = (circle(200, 218, 114, "#e8c39e")
             + path("M96 196 Q120 116 200 110 Q292 116 304 204 "
                    "Q272 188 248 216 Q224 188 196 218 Q164 190 140 218 "
                    "Q116 192 96 196 Z", fill="#f28ba8")
             + circle(200, 218, 42, bg)
             + "".join(circle(x, y, 7, c, stroke=None)
                       for x, y, c in [(146, 156, "#ffffff"), (238, 142, "#7fb3d5"),
                                       (282, 190, "#f7d774"), (126, 196, "#a8d97c")])
             + _food_face(200, 292, gap=30))
        return svg(s, bg)
    if key == "chocolate":
        s = (rect(104, 96, 192, 232, "#8a5a3b", rx=18)
             + rect(104, 252, 192, 76, "#e64545", rx=16)
             + path("M104 252 L148 220 L192 252 L236 220 L296 252",
                    stroke="#e64545", sw=14))
        for x in (152, 200, 248):
            s += line(x, 112, x, 238, stroke="#6b4a35", sw=8)
        s += line(120, 160, 280, 160, stroke="#6b4a35", sw=8)
        return svg(s + _food_face(200, 182, gap=34), bg)
    if key == "juice":
        s = (path("M132 140 L268 140 L254 336 Q200 350 146 336 Z",
                  fill="#f59b23")
             + ellipse(200, 140, 68, 20, "#f7c948")
             + line(232, 132, 288, 52, stroke="#e64545", sw=16)
             + circle(200, 248, 48, "#ffffff", stroke=None)
             + _food_face(200, 244, gap=26))
        return svg(s, bg)
    raise ValueError(f"知らない食べ物: {key}")



# ------------------------------------------------------- せかいのくに

# (ISO, カタカナ, 読み, 地域, 特色の絵, 特色の文字説明)
# 特色の絵は ("icon", 名前) 都道府県の特色と共通 /
# ("animal", 名前) どうぶつの絵 / ("food", 名前) たべものの絵 /
# ("mini", 名前) ここで描く小さい絵。既存のイラストは写さず、
# 文字の説明から形を起こすのは都道府県と同じ。
# 輪郭は country_shapes.py (Natural Earth public domain)。
# ニッポン・カンコク・チュウゴクも、この冊はカタカナで書く。
COUNTRIES = [
    # アジア
    ("JPN", "ニッポン", "にっぽん", "あじあ", ("icon", "fuji"), "ふじさん"),
    ("KOR", "カンコク", "かんこく", "あじあ", ("mini", "kimchi"), "キムチのかめ"),
    ("CHN", "チュウゴク", "ちゅうごく", "あじあ", ("animal", "panda"), "ぱんだ"),
    ("MNG", "モンゴル", "もんごる", "あじあ", ("mini", "ger"), "まるいテント"),
    ("IND", "インド", "いんど", "あじあ", ("food", "curry"), "カレー"),
    ("THA", "タイ", "たい", "あじあ", ("animal", "elephant"), "ぞう"),
    ("VNM", "ベトナム", "べとなむ", "あじあ", ("mini", "conical_hat"), "とんがりぼうし"),
    ("IDN", "インドネシア", "いんどねしあ", "あじあ", ("icon", "volcano"), "かざん"),
    ("PHL", "フィリピン", "ふぃりぴん", "あじあ", ("food", "banana"), "ばなな"),
    ("MYS", "マレーシア", "まれーしあ", "あじあ", ("mini", "twin_towers"), "ふたごのとう"),
    ("NPL", "ネパール", "ねぱーる", "あじあ", ("icon", "alps"), "たかい山"),
    ("IRN", "イラン", "いらん", "あじあ", ("mini", "carpet"), "もようのじゅうたん"),
    ("TUR", "トルコ", "とるこ", "あじあ", ("mini", "mosque"), "まるいやねのたてもの"),
    # ヨーロッパ
    ("GBR", "イギリス", "いぎりす", "よーろっぱ", ("mini", "bus"), "2かいだてのバス"),
    ("FRA", "フランス", "ふらんす", "よーろっぱ", ("mini", "eiffel"), "てつのとう"),
    ("DEU", "ドイツ", "どいつ", "よーろっぱ", ("mini", "pretzel"), "プレッツェル"),
    ("ITA", "イタリア", "いたりあ", "よーろっぱ", ("food", "pizza"), "ピザ"),
    ("ESP", "スペイン", "すぺいん", "よーろっぱ", ("mini", "paella"), "大きななべのごはん"),
    ("NLD", "オランダ", "おらんだ", "よーろっぱ", ("mini", "windmill"), "ふうしゃ"),
    ("CHE", "スイス", "すいす", "よーろっぱ", ("food", "cheese"), "チーズ"),
    ("SWE", "スウェーデン", "すうぇーでん", "よーろっぱ", ("mini", "red_house"), "あかい家"),
    ("FIN", "フィンランド", "ふぃんらんど", "よーろっぱ", ("mini", "aurora"), "オーロラ"),
    ("ISL", "アイスランド", "あいすらんど", "よーろっぱ", ("mini", "geyser"), "ふきだすおんせん"),
    ("GRC", "ギリシャ", "ぎりしゃ", "よーろっぱ", ("mini", "temple"), "はしらのしんでん"),
    ("RUS", "ロシア", "ろしあ", "よーろっぱ", ("mini", "matryoshka"), "いれこのにんぎょう"),
    # アフリカ
    ("EGY", "エジプト", "えじぷと", "あふりか", ("mini", "pyramid"), "ピラミッド"),
    ("KEN", "ケニア", "けにあ", "あふりか", ("animal", "giraffe"), "きりん"),
    ("MAR", "モロッコ", "もろっこ", "あふりか", ("mini", "camel"), "らくだ"),
    ("NGA", "ナイジェリア", "ないじぇりあ", "あふりか", ("mini", "drum"), "たいこ"),
    ("MDG", "マダガスカル", "まだがすかる", "あふりか", ("mini", "baobab"), "ふとい木"),
    # アメリカ
    ("USA", "アメリカ", "あめりか", "あめりか", ("mini", "statue"), "じゆうのめがみ"),
    ("CAN", "カナダ", "かなだ", "あめりか", ("icon", "maple"), "かえでの葉"),
    ("MEX", "メキシコ", "めきしこ", "あめりか", ("mini", "cactus"), "サボテン"),
    ("BRA", "ブラジル", "ぶらじる", "あめりか", ("mini", "soccer"), "サッカーボール"),
    ("ARG", "アルゼンチン", "あるぜんちん", "あめりか", ("mini", "steak"), "ぎゅうにく"),
    ("PER", "ペルー", "ぺるー", "あめりか", ("mini", "ruins"), "山のいせき"),
    ("CHL", "チリ", "ちり", "あめりか", ("mini", "moai"), "大きな石の顔"),
    # オセアニア
    ("AUS", "オーストラリア", "おーすとらりあ", "おせあにあ", ("mini", "koala"), "こあら"),
    ("NZL", "ニュージーランド", "にゅーじーらんど", "おせあにあ", ("animal", "sheep"), "ひつじ"),
    ("FJI", "フィジー", "ふぃじー", "おせあにあ", ("mini", "palm"), "やしの木"),
]

REGION_STYLE = {
    "あじあ": ("#fdf0dc", "#f6c177"),
    "よーろっぱ": ("#e3f0fb", "#93b8dd"),
    "あふりか": ("#fdf6d8", "#f2d06b"),
    "あめりか": ("#fde8ef", "#f2a7bb"),
    "おせあにあ": ("#e0f2f1", "#7fc8bc"),
}


def _mini(name: str) -> str:
    """特色の小さい絵。-50..50 の範囲に描く (icon と同じ約束)。"""
    if name == "kimchi":
        return (path("M-30 -18 Q-38 30 0 42 Q38 30 30 -18 Z", fill="#a9744f")
                + ellipse(0, -20, 30, 11, "#e4572e")
                + path("M-18 -24 q10 -8 20 0 M2 -28 q10 -8 18 2",
                       stroke="#58b368", sw=6))
    if name == "ger":
        return (path("M-44 36 L-44 2 Q0 -34 44 2 L44 36 Z", fill="#ffffff")
                + rect(-12, 8, 24, 28, "#e4572e", rx=3)
                + line(-44, 2, 44, 2, sw=5) + circle(0, -26, 6, "#e4572e"))
    if name == "conical_hat":
        return (circle(0, 26, 20, "#fdebd0")
                + eyes(0, 24, gap=8, r=3) + smile(0, 32, 6)
                + poly([(-48, 14), (0, -40), (48, 14)], "#f2d492")
                + path("M-48 18 Q0 34 48 18", stroke="#d9a84e", sw=6)
                + path("M-24 -8 Q0 2 24 -8", stroke="#d9a84e", sw=5))
    if name == "twin_towers":
        s = ""
        for dx in (-24, 24):
            s += (poly([(dx - 15, 44), (dx - 11, -30), (dx, -46),
                        (dx + 11, -30), (dx + 15, 44)], "#b8c4ce"))
            s += path(f"M{dx - 12} -6 h24 M{dx - 13} 14 h26",
                      stroke="#7f8c99", sw=4)
        return s + line(-9, -2, 9, -2, sw=7)
    if name == "carpet":
        s = rect(-34, -44, 68, 88, "#c0392b", rx=6)
        s += rect(-24, -34, 48, 68, "#e67e22", rx=4)
        for y in (-18, 6, 30):
            s += poly([(0, y - 13), (15, y), (0, y + 13), (-15, y)], "#f7d774")
        return s
    if name == "mosque":
        return (path("M-30 44 L-30 6 Q-30 -26 0 -40 Q30 -26 30 6 L30 44 Z",
                     fill="#7fc8e8")
                + rect(-46, -34, 12, 78, "#b8c4ce", rx=4)
                + rect(34, -34, 12, 78, "#b8c4ce", rx=4)
                + poly([(-46, -34), (-40, -50), (-34, -34)], "#58b368")
                + poly([(34, -34), (40, -50), (46, -34)], "#58b368")
                + path("M-10 44 L-10 18 Q0 8 10 18 L10 44 Z", fill="#ffffff"))
    if name == "bus":
        s = (rect(-46, -38, 92, 72, "#e64545", rx=12)
             + rect(-38, -30, 76, 20, "#bfe0f7", rx=5)
             + rect(-38, 0, 76, 18, "#bfe0f7", rx=5))
        for x in (-26, 26):
            s += circle(x, 38, 11, INK) + circle(x, 38, 5, "#ffffff", stroke=None)
        return s
    if name == "eiffel":
        return (path("M0 -48 L10 0 Q18 30 34 44 L16 44 Q8 22 0 22 "
                     "Q-8 22 -16 44 L-34 44 Q-18 30 -10 0 Z", fill="#8a7f72")
                + line(-14, 8, 14, 8, sw=5) + line(-9, -18, 9, -18, sw=5)
                + line(0, -48, 0, -56, sw=5))
    if name == "pretzel":
        return (path("M0 34 Q-46 20 -42 -14 Q-38 -44 -12 -40 Q0 -38 0 -24 "
                     "Q0 -38 12 -40 Q38 -44 42 -14 Q46 20 0 34 Z",
                     stroke="#c97b3d", sw=17)
                + path("M-26 22 Q0 -6 26 22 M26 22 Q0 -6 -26 22",
                       stroke="#c97b3d", sw=14)
                + "".join(circle(x, y, 3.4, "#ffffff", stroke=None)
                          for x, y in [(-30, -22), (28, -26), (-8, 26),
                                       (14, 8), (-18, 2)]))
    if name == "paella":
        s = (ellipse(0, 14, 48, 24, "#4a4a4a")
             + ellipse(0, 8, 42, 19, "#f2c14e")
             + circle(-22, 4, 9, "#e4572e") + circle(20, 0, 9, "#e4572e")
             + circle(0, 14, 8, "#58b368")
             + line(-48, 10, -58, 2, sw=7) + line(48, 10, 58, 2, sw=7))
        return s
    if name == "windmill":
        s = poly([(-20, 46), (-12, -6), (12, -6), (20, 46)], "#e8c39e")
        s += rect(-8, 22, 16, 24, "#8a5a3b", rx=3)
        for a in (45, 135, 225, 315):
            s += (f'<g transform="rotate({a} 0 -16)">'
                  + rect(-6, -52, 12, 38, "#ffffff", rx=4) + "</g>")
        return s + circle(0, -16, 7, "#e4572e")
    if name == "red_house":
        return (rect(-32, -2, 64, 46, "#c0392b", rx=3)
                + poly([(-40, -2), (0, -38), (40, -2)], "#6b4a35")
                + rect(-9, 16, 18, 28, "#ffffff", rx=3)
                + rect(-26, 8, 14, 14, "#f7d774", rx=2)
                + rect(12, 8, 14, 14, "#f7d774", rx=2))
    if name == "aurora":
        s = ""
        for dx, color in ((-26, "#7ed37e"), (0, "#58d0a0"), (26, "#7fc8e8")):
            s += path(f"M{dx - 16} -46 Q{dx + 18} -10 {dx - 8} 30 "
                      f"Q{dx - 26} -8 {dx - 16} -46 Z", fill=color)
        s += poly([(-48, 46), (-20, 14), (4, 46)], "#4a6fa5")
        s += poly([(-6, 46), (24, 10), (48, 46)], "#5b7fa6")
        return s
    if name == "geyser":
        s = (path("M-44 46 Q0 26 44 46 L44 50 L-44 50 Z", fill="#b8c4ce")
             + ellipse(0, 34, 30, 10, "#7fc8e8"))
        for dx, h in ((-16, 34), (0, 52), (16, 34)):
            s += path(f"M{dx} 30 Q{dx - 6} {30 - h} {dx} {22 - h}",
                      stroke="#7fc8e8", sw=9)
        return s + circle(0, -34, 12, "#bfe0f7") + circle(-20, -18, 9, "#bfe0f7") \
            + circle(20, -18, 9, "#bfe0f7")
    if name == "temple":
        s = poly([(-48, -22), (0, -46), (48, -22)], "#e8c39e")
        s += rect(-46, -22, 92, 10, "#e8c39e")
        for x in (-36, -18, 0, 18, 36):
            s += rect(x - 5, -12, 10, 44, "#ffffff", rx=2)
        return s + rect(-46, 32, 92, 10, "#e8c39e")
    if name == "matryoshka":
        return (path("M0 -46 Q34 -30 36 8 Q38 44 0 46 Q-38 44 -36 8 "
                     "Q-34 -30 0 -46 Z", fill="#e4572e")
                + circle(0, -18, 17, "#fdebd0")
                + path("M-17 -24 Q0 -40 17 -24 Q8 -34 0 -34 Q-8 -34 -17 -24 Z",
                       fill="#f7d774")
                + eyes(0, -18, gap=7, r=2.6) + smile(0, -11, 5)
                + circle(0, 20, 13, "#f7d774")
                + circle(0, 20, 6, "#e64545", stroke=None))
    if name == "pyramid":
        return (poly([(-50, 42), (-6, -42), (38, 42)], "#f2d492")
                + poly([(-6, -42), (38, 42), (52, 42), (16, -20)], "#e0b96e")
                + circle(36, -36, 12, "#f59b23")
                + path("M-34 18 h44 M-22 -6 h34", stroke="#d9a84e", sw=5))
    if name == "camel":
        return (ellipse(-4, 6, 34, 20, "#e0b96e")
                + circle(-16, -16, 15, "#e0b96e") + circle(10, -18, 14, "#e0b96e")
                + path("M26 -2 Q40 -22 34 -38", stroke="#e0b96e", sw=15)
                + ellipse(36, -40, 13, 9, "#e0b96e")
                + line(-24, 22, -24, 46, sw=8) + line(16, 22, 16, 46, sw=8)
                + path("M-38 0 q-10 16 -4 30", stroke="#c99a4e", sw=6))
    if name == "drum":
        s = (path("M-36 -22 L36 -22 L28 42 L-28 42 Z", fill="#c97b3d")
             + ellipse(0, -22, 36, 12, "#fdebd0")
             + path("M-33 -4 L33 -4 M-30 16 L30 16", stroke="#8a5a3b", sw=5)
             + path("M-33 -4 L0 16 L33 -4 M-30 16 L0 36 L30 16",
                    stroke="#e4572e", sw=4)
             + line(-30, -44, -12, -26, sw=7) + line(30, -44, 12, -26, sw=7))
        return s
    if name == "baobab":
        s = path("M-14 46 L-10 -6 Q0 -16 10 -6 L14 46 Z", fill="#a9744f")
        for dx, dy in ((-34, -34), (-14, -46), (10, -48), (32, -36), (0, -30)):
            s += line(0, -8, dx, dy, stroke="#8a5a3b", sw=8)
            s += circle(dx, dy, 13, "#58b368")
        return s
    if name == "statue":
        return (path("M-14 46 L-8 -6 L-26 -30 L-14 -38 L-2 -16 L4 -34 "
                     "L16 -30 L12 -4 L18 46 Z", fill="#58b8a0")
                + circle(2, -40, 10, "#58b8a0")
                + path("M-12 -48 l4 -10 M0 -50 l2 -11 M12 -48 l8 -8",
                       stroke="#58b8a0", sw=5)
                + line(14, -28, 34, -44, sw=9)
                + circle(38, -48, 8, "#f59b23")
                + rect(-20, 40, 44, 10, "#b8c4ce"))
    if name == "cactus":
        return (rect(-13, -44, 26, 90, "#58b368", rx=13)
                + path("M-13 -6 Q-38 -6 -38 -30", stroke="#58b368", sw=17)
                + path("M13 10 Q38 10 38 -16", stroke="#58b368", sw=17)
                + circle(0, -50, 8, "#f28ba8")
                + path("M0 -36 v70", stroke="#3f9151", sw=5))
    if name == "soccer":
        s = circle(0, 0, 46, "#ffffff")
        s += poly([(0, -16), (15, -5), (9, 13), (-9, 13), (-15, -5)], INK)
        for a in range(0, 360, 72):
            s += (f'<g transform="rotate({a} 0 0)">'
                  + line(0, -16, 0, -44, sw=5) + "</g>")
        return s
    if name == "steak":
        return (path("M-44 10 Q-46 -34 2 -40 Q48 -42 46 -2 Q44 38 -4 40 "
                     "Q-42 40 -44 10 Z", fill="#c0392b")
                + path("M-30 8 Q-30 -22 4 -26 Q34 -26 32 0 Q30 26 -2 26 "
                       "Q-28 26 -30 8 Z", fill="#e4572e")
                + ellipse(2, 0, 15, 11, "#fdebd0")
                + path("M-24 -18 L-12 20 M24 -20 L12 18",
                       stroke="#8e2f24", sw=6))
    if name == "ruins":
        s = poly([(-50, 46), (-12, -30), (26, 46)], "#7fb069")
        s += poly([(0, 46), (30, -14), (52, 46)], "#58b368")
        for x, y, w in ((-24, 6, 26), (-18, -8, 20), (16, 16, 22)):
            s += rect(x, y, w, 11, "#d9c8a8", rx=2)
        return s + circle(-34, -36, 11, "#f59b23")
    if name == "moai":
        return (path("M-24 46 L-26 -20 Q-26 -46 0 -46 Q26 -46 26 -20 "
                     "L24 46 Z", fill="#9aa5b1")
                + path("M-26 -22 Q0 -34 26 -22", stroke="#7f8c99", sw=7)
                + line(-16, -8, -4, -8, sw=6) + line(4, -8, 16, -8, sw=6)
                + path("M0 -4 L-4 18 Q0 24 6 18", stroke="#7f8c99", sw=6)
                + line(-10, 34, 10, 34, sw=6))
    if name == "koala":
        s = (circle(-34, -26, 20, "#b8c4ce") + circle(34, -26, 20, "#b8c4ce")
             + circle(-34, -26, 11, "#f2d7e0", stroke=None)
             + circle(34, -26, 11, "#f2d7e0", stroke=None)
             + circle(0, 2, 40, "#cdd6df")
             + ellipse(0, 0, 12, 17, "#5b4636", stroke=None)
             + eyes(0, -8, gap=22, r=4.5) + smile(0, 24, 10)
             + ellipse(-26, 14, 8, 5, "#ffb3a7", stroke=None)
             + ellipse(26, 14, 8, 5, "#ffb3a7", stroke=None))
        return s
    if name == "palm":
        s = path("M-6 48 Q-2 6 10 -26", stroke="#a9744f", sw=13)
        for d in ("M10 -26 Q-26 -52 -48 -34", "M10 -26 Q-14 -58 -38 -52",
                  "M10 -26 Q16 -58 40 -54", "M10 -26 Q42 -48 52 -26",
                  "M10 -26 Q-30 -30 -44 -6"):
            s += path(d, stroke="#58b368", sw=9)
        return s + circle(2, -18, 8, "#8a5a3b") + circle(18, -16, 8, "#8a5a3b")
    raise ValueError(f"知らない小さい絵: {name}")


def country_svg(iso: str, region: str, specialty) -> str:
    bg, fill = REGION_STYLE[region]
    body = ""
    for points in COUNTRY_SHAPES[iso]:
        body += (f'<polygon points="{points}" fill="{fill}" stroke="{INK}" '
                 f'stroke-width="5" stroke-linejoin="round"/>')
    # 特色は右下の丸の中に。都道府県と同じ置き方。
    body += circle(306, 306, 66, "#ffffff", sw=6)
    kind, name = specialty
    if kind == "icon":
        body += f'<g transform="translate(306 306) scale(0.92)">{icon(name)}</g>'
    elif kind == "mini":
        body += f'<g transform="translate(306 306) scale(0.92)">{_mini(name)}</g>'
    elif kind == "animal":
        index = next(i for i, a in enumerate(ANIMALS) if a[0] == name)
        body += (f'<g transform="translate(246 246) scale(0.30)">'
                 + _inner(animal_svg(name, index)) + "</g>")
    elif kind == "food":
        index = next(i for i, f in enumerate(FOODS) if f[0] == name)
        body += (f'<g transform="translate(246 246) scale(0.30)">'
                 + _inner(food_svg(name, index)) + "</g>")
    else:
        raise ValueError(specialty)
    return svg(body, bg)


# ------------------------------------------------------- 表紙

# ------------------------------------------------- いろとかたち

# いろ 12・かたち 9・もよう 3。いろは絵の具のしずく、かたちは
# かたちそのもの、もようは布の見本に顔を付けた。
COLORS_SHAPES = [
    ("aka", "あか", "いろ", "#e64545"),
    ("daidai", "だいだい", "いろ", "#f08c2e"),
    ("kiiro", "きいろ", "いろ", "#f7c948"),
    ("midori", "みどり", "いろ", "#58b368"),
    ("mizuiro", "みずいろ", "いろ", "#6ec6e8"),
    ("ao", "あお", "いろ", "#3e7cb1"),
    ("murasaki", "むらさき", "いろ", "#9b7ed9"),
    ("pinku", "ぴんく", "いろ", "#f6a5c0"),
    ("chairo", "ちゃいろ", "いろ", "#a9744f"),
    ("haiiro", "はいいろ", "いろ", "#9aa0a6"),
    ("kuro", "くろ", "いろ", "#3a3a3a"),
    ("shiro", "しろ", "いろ", "#ffffff"),
    ("maru", "まる", "かたち", "circle"),
    ("sankaku", "さんかく", "かたち", "triangle"),
    ("shikaku", "しかく", "かたち", "square"),
    ("nagashikaku", "ながしかく", "かたち", "rectangle"),
    ("hishigata", "ひしがた", "かたち", "diamond"),
    ("daen", "だえん", "かたち", "ellipse"),
    ("rokkaku", "ろっかく", "かたち", "hexagon"),
    ("hoshi", "ほし", "かたち", "star"),
    ("hanbunmaru", "はんぶんまる", "かたち", "semicircle"),
    ("shimashima", "しましま", "もよう", "stripes"),
    ("mizutama", "みずたま", "もよう", "dots"),
    ("chekku", "ちぇっく", "もよう", "check"),
]

SHAPE_FILL = ["#f6a5c0", "#f7c948", "#8fd0a8", "#6ec6e8",
              "#c3aef0", "#f4a261", "#7fc8bc", "#ffd166", "#f2a7bb"]
SHAPE_BG = ["#fdf0dc", "#e6f4e3", "#fde8ef", "#e3f0fb",
            "#efe7fb", "#e0f2f1"]


def _face(cx=200, cy=205, light=False):
    eye = "#ffffff" if light else INK
    mouth = path(f"M{cx - 24} {cy + 30} Q{cx} {cy + 52} {cx + 24} {cy + 30}",
                 stroke=eye, sw=6)
    return (circle(cx - 40, cy, 9, eye, stroke=None)
            + circle(cx + 40, cy, 9, eye, stroke=None)
            + cheeks(cx, cy + 34, gap=70) + mouth)


def _paint_blob(color):
    # 絵の具を落とした形。半径をうねらせて閉じた曲線にする。
    import math
    radii = [118, 96, 122, 100, 126, 98, 120, 104, 124, 100, 116, 98]
    pts = []
    for i, r in enumerate(radii):
        a = math.radians(i * 30 - 90)
        pts.append((200 + r * math.cos(a), 205 + r * math.sin(a)))
    d = f"M{pts[0][0]:.0f} {pts[0][1]:.0f}"
    for i in range(len(pts)):
        x, y = pts[(i + 1) % len(pts)]
        mx, my = (pts[i][0] + x) / 2, (pts[i][1] + y) / 2
        d += f" Q{pts[i][0]:.0f} {pts[i][1]:.0f} {mx:.0f} {my:.0f}"
    body = path(d + " Z", fill=color, sw=6)
    # まわりに飛んだしずく
    for cx, cy, r in [(64, 84, 13), (336, 96, 10), (74, 322, 10),
                      (330, 318, 14), (200, 52, 9)]:
        body += circle(cx, cy, r, color)
    return body + _face(light=(color == "#3a3a3a"))


def _shape(kind, fill):
    import math
    if kind == "circle":
        body = circle(200, 205, 118, fill)
    elif kind == "triangle":
        body = poly([(200, 78), (322, 308), (78, 308)], fill)
        return body + _face(cy=238)
    elif kind == "square":
        body = rect(88, 93, 224, 224, fill, rx=18)
    elif kind == "rectangle":
        body = rect(58, 128, 284, 154, fill, rx=18)
    elif kind == "diamond":
        body = poly([(200, 72), (312, 205), (200, 338), (88, 205)], fill)
    elif kind == "ellipse":
        body = ellipse(200, 205, 142, 96, fill)
    elif kind == "hexagon":
        pts = [(200 + 126 * math.cos(math.radians(60 * i - 90)),
                205 + 126 * math.sin(math.radians(60 * i - 90)))
               for i in range(6)]
        body = poly([(round(x), round(y)) for x, y in pts], fill)
    elif kind == "star":
        pts = []
        for i in range(10):
            r = 132 if i % 2 == 0 else 58
            a = math.radians(36 * i - 90)
            pts.append((round(200 + r * math.cos(a)),
                        round(205 + r * math.sin(a))))
        body = poly(pts, fill)
    elif kind == "semicircle":
        body = path("M72 300 A128 128 0 0 1 328 300 Z", fill=fill, sw=6)
        return body + _face(cy=232)
    else:
        raise ValueError(kind)
    return body + _face()


def _pattern(kind):
    # 布の見本。切り抜きの中に模様を敷いて、顔は白い丸の上に置く。
    clip = ('<clipPath id="swatch"><rect x="82" y="87" width="236" '
            'height="236" rx="26"/></clipPath>')
    if kind == "stripes":
        inner = rect(82, 87, 236, 236, "#ffffff", stroke=None)
        for i in range(4):
            inner += rect(82, 87 + i * 62, 236, 31, "#e64545",
                          rx=0, stroke=None)
    elif kind == "dots":
        inner = rect(82, 87, 236, 236, "#6ec6e8", stroke=None)
        for row in range(4):
            for col in range(4):
                cx = 112 + col * 58 + (29 if row % 2 else 0)
                inner += circle(cx, 117 + row * 58, 15, "#ffffff",
                                stroke=None)
    elif kind == "check":
        inner = rect(82, 87, 236, 236, "#ffffff", stroke=None)
        for row in range(4):
            for col in range(4):
                if (row + col) % 2 == 0:
                    inner += rect(82 + col * 59, 87 + row * 59, 59, 59,
                                  "#f6a5c0", rx=0, stroke=None)
    else:
        raise ValueError(kind)
    body = clip + f'<g clip-path="url(#swatch)">{inner}</g>'
    body += rect(82, 87, 236, 236, "none", rx=26)
    body += circle(200, 205, 62, "#ffffff")
    return body + _face()


def color_shape_svg(key: str, index: int) -> str:
    _key, _text, tag, value = next(
        entry for entry in COLORS_SHAPES if entry[0] == key)
    if tag == "いろ":
        return svg(_paint_blob(value), "#fdf6e9")
    if tag == "かたち":
        shape_index = index - 12
        return svg(_shape(value, SHAPE_FILL[shape_index]),
                   SHAPE_BG[shape_index % len(SHAPE_BG)])
    return svg(_pattern(value), "#fdf6e9")


def _inner(svg_text: str) -> str:
    """svg() で包んだ絵から、背景の rect を除いた中身を取り出す。"""
    body = svg_text.split(">", 1)[1].rsplit("</svg>", 1)[0]
    return body.split("/>", 1)[1] if body.startswith("<rect") else body


def cover_svg(kind: str) -> str:
    if kind == "prefectures":
        body = ""
        for code, dx, dy, scale, fill in [(1, 6, 4, 0.52, "#a8cdea"),
                                          (23, 168, 120, 0.52, "#93cfc9"),
                                          (47, 40, 196, 0.52, "#8fd8de")]:
            for points in SHAPES[code]:
                body += (f'<g transform="translate({dx} {dy}) scale({scale})">'
                         f'<polygon points="{points}" fill="{fill}" '
                         f'stroke="{INK}" stroke-width="8" '
                         f'stroke-linejoin="round"/></g>')
        body += ('<g transform="translate(308 92) scale(0.9)">'
                 + icon("apple") + "</g>")
        body += ('<g transform="translate(316 300) scale(0.9)">'
                 + icon("takoyaki") + "</g>")
        return svg(body, "#e3f0fb")
    if kind in ("animals_hiragana", "animals_katakana"):
        # ひらがな版は ねこ＋ひよこ、カタカナ版は ぱんだ＋ぺんぎん。
        # 表紙が同じだと、字の読めない子が冊を見分けられない。
        pair = (("cat", 0), ("chick", 35)) if kind.endswith("hiragana") \
            else (("panda", 4), ("penguin", 31))
        body = ""
        for (key, index), dx in zip(pair, (0, 176)):
            body += (f'<g transform="translate({dx} 88) scale(0.56)">'
                     + _inner(animal_svg(key, index)) + "</g>")
        bg = "#fdf0dc" if kind.endswith("hiragana") else "#e3f0fb"
        return svg(body, bg)
    if kind in ("foods_hiragana", "foods_katakana"):
        # ひらがな版は りんご＋おにぎり、カタカナ版は ケーキ＋ばなな。
        pair = (("apple", 0), ("onigiri", 30)) if kind.endswith("hiragana") \
            else (("cake", 54), ("banana", 3))
        body = ""
        for (key, index), dx in zip(pair, (0, 176)):
            body += (f'<g transform="translate({dx} 88) scale(0.56)">'
                     + _inner(food_svg(key, index)) + "</g>")
        bg = "#fdf0dc" if kind.endswith("hiragana") else "#fde8ef"
        return svg(body, bg)
    if kind == "countries":
        body = ""
        for iso, dx, dy, scale, fill in [("JPN", 150, 6, 0.5, "#f6c177"),
                                         ("AUS", 8, 150, 0.5, "#7fc8bc"),
                                         ("BRA", 190, 190, 0.5, "#f2a7bb")]:
            for points in COUNTRY_SHAPES[iso]:
                body += (f'<g transform="translate({dx} {dy}) scale({scale})">'
                         f'<polygon points="{points}" fill="{fill}" '
                         f'stroke="{INK}" stroke-width="9" '
                         f'stroke-linejoin="round"/></g>')
        body += ('<g transform="translate(84 84) scale(0.95)">'
                 + _mini("eiffel") + "</g>")
        body += ('<g transform="translate(322 322) scale(0.95)">'
                 + _mini("pyramid") + "</g>")
        return svg(body, "#e3f0fb")
    if kind == "colors_shapes":
        body = ""
        for r, color in [(168, "#e64545"), (138, "#f7c948"),
                         (108, "#58b368"), (78, "#6ec6e8")]:
            body += path(f"M{200 - r} 252 A{r} {r} 0 0 1 {200 + r} 252",
                         stroke=color, sw=26)
        body += ('<g transform="translate(-58 196) scale(0.52)">'
                 + _inner(color_shape_svg("hoshi", 19)) + "</g>")
        body += ('<g transform="translate(92 216) scale(0.52)">'
                 + _inner(color_shape_svg("maru", 12)) + "</g>")
        body += ('<g transform="translate(238 196) scale(0.52)">'
                 + _inner(color_shape_svg("sankaku", 13)) + "</g>")
        return svg(body, "#fdf6e9")
    if kind == "body":
        return svg(_inner(body_svg("none")), "#fdf6e9")
    raise ValueError(kind)


# ------------------------------------------------------- 冊の組み立て

HIRAGANA = set(
    "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほ"
    "まみむめもやゆよらりるれろわをん"
    "がぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽぁぃぅぇぉっゃゅょ")
KATAKANA = set(
    "アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホ"
    "マミムメモヤユヨラリルレロワヲン"
    "ガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポヴ"
    "ァィゥェォッャュョー")

_HIRA_TO_KATA = str.maketrans(
    "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほ"
    "まみむめもやゆよらりるれろわをん"
    "がぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽぁぃぅぇぉっゃゅょ",
    "アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホ"
    "マミムメモヤユヨラリルレロワヲン"
    "ガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ"
    "ァィゥェォッャュョ")


def to_katakana(text: str) -> str:
    return text.translate(_HIRA_TO_KATA)


class Word:
    def __init__(self, text, reading, image, tags):
        self.text, self.reading, self.image, self.tags = (
            text, reading, image, tags)


class Book:
    def __init__(self, file_name, name, description, cover, words, images):
        self.file_name, self.name, self.description = file_name, name, description
        self.cover, self.words, self.images = cover, words, images


def build_books():
    books = []

    words, images = [], {}
    for code, text, region, bg, fill, icon_name, _desc in PREFECTURES:
        image = f"p{code:02d}.svg"
        images[image] = prefecture_svg(code, bg, fill, icon_name)
        words.append(Word(text, text, image, ["とどうふけん", region]))
    images["cover.svg"] = cover_svg("prefectures")
    books.append(Book(
        "prefectures_hiragana.asodict",
        "とどうふけん（ひらがな）",
        "都道府県の名前（都・府・県を除く。北海道は「ほっかいどう」）を"
        "ひらがなで書く。絵は県の形と、その土地の特色",
        "cover.svg", words, images))

    for kana in ("hiragana", "katakana"):
        words, images = [], {}
        for i, (key, text, tag) in enumerate(ANIMALS):
            image = f"{key}.svg"
            images[image] = animal_svg(key, i)
            shown = text if kana == "hiragana" else to_katakana(text)
            words.append(Word(shown, text, image, ["どうぶつ", tag]))
        images["cover.svg"] = cover_svg(f"animals_{kana}")
        label = "ひらがな" if kana == "hiragana" else "カタカナ"
        books.append(Book(
            f"animals_{kana}.asodict",
            f"どうぶつ（{label}）",
            f"動物の名前を{label}で書く。かわいい絵つき",
            "cover.svg", words, images))

    for kana in ("hiragana", "katakana"):
        words, images = [], {}
        for i, (key, hira, kata, reading, tag) in enumerate(FOODS):
            text = hira if kana == "hiragana" else kata
            if text is None:
                continue
            if text == "*":
                text = to_katakana(hira)
            image = f"{key}.svg"
            images[image] = food_svg(key, i)
            words.append(Word(text, reading, image, ["たべもの", tag]))
        images["cover.svg"] = cover_svg(f"foods_{kana}")
        label = "ひらがな" if kana == "hiragana" else "カタカナ"
        desc = (f"食べ物の名前を{label}で書く。"
                "くだもの・やさい・ごはん・おやつの絵つき")
        if kana == "katakana":
            desc += "。ケーキやカレーなど、長音符の要る語も入っている"
        books.append(Book(
            f"foods_{kana}.asodict",
            f"たべもの（{label}）",
            desc,
            "cover.svg", words, images))

    words, images = [], {}
    for iso, text, reading, region, specialty, _desc in COUNTRIES:
        image = f"{iso.lower()}.svg"
        images[image] = country_svg(iso, region, specialty)
        words.append(Word(text, reading, image, ["せかいのくに", region]))
    images["cover.svg"] = cover_svg("countries")
    books.append(Book(
        "countries_katakana.asodict",
        "せかいのくに（カタカナ）",
        "世界の国の名前をカタカナで書く。国の形と、右下の丸に特色の絵つき",
        "cover.svg", words, images))

    words, images = [], {}
    for i, (key, text, tag, _value) in enumerate(COLORS_SHAPES):
        image = f"{key}.svg"
        images[image] = color_shape_svg(key, i)
        words.append(Word(text, text, image, ["いろとかたち", tag]))
    images["cover.svg"] = cover_svg("colors_shapes")
    books.append(Book(
        "colors_shapes_hiragana.asodict",
        "いろとかたち（ひらがな）",
        "色と形と模様の名前をひらがなで書く。"
        "いろは絵の具のしずく、かたちは形そのものの絵つき",
        "cover.svg", words, images))

    words, images = [], {}
    for key, text, tag in BODY:
        image = f"{key}.svg"
        images[image] = body_svg(key)
        words.append(Word(text, text, image, ["からだ", tag]))
    images["cover.svg"] = cover_svg("body")
    books.append(Book(
        "body_hiragana.asodict",
        "からだのなまえ（ひらがな）",
        "体の部分の名前をひらがなで書く。絵は同じ子で、場所を赤く囲んである",
        "cover.svg", words, images))
    return books


def _scalar(value: str) -> str:
    """lib/word/word_book_export.dart の _scalar と同じ判定。"""
    plain = (
        value
        and not re.match(r"^[-+.0-9]", value)
        and not re.search(r"[:#\[\]{},&*!|>'\"%@`\n]", value)
        and value.strip() == value
        and value.lower() not in
        {"true", "false", "null", "yes", "no", "on", "off"})
    if plain:
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def encode_yaml(book: Book) -> str:
    out = ["version: 1", f"name: {_scalar(book.name)}", "author: sharkpp",
           f"description: {_scalar(book.description)}",
           f"cover: {_scalar(book.cover)}", "words:"]
    for word in book.words:
        out.append(f"  - text: {_scalar(word.text)}")
        out.append(f"    reading: {_scalar(word.reading)}")
        out.append(f"    image: {_scalar(word.image)}")
        out.append(f"    tags: [{', '.join(_scalar(t) for t in word.tags)}]")
    return "\n".join(out) + "\n"


def validate(book: Book):
    """書けない語・指す先の無い絵を、冊を書く前に落とす。"""
    kana = KATAKANA if "katakana" in book.file_name else HIRAGANA
    seen = set()
    for word in book.words:
        bad = [c for c in word.text if c not in kana]
        if bad:
            raise ValueError(f"{book.file_name}: 「{word.text}」に書けない字 {bad}")
        if word.text in seen:
            raise ValueError(f"{book.file_name}: 「{word.text}」が重なっている")
        seen.add(word.text)
        if word.image not in book.images:
            raise ValueError(f"{book.file_name}: 絵が無い {word.image}")
        # 読みはひらがな。長音符だけは読みにも出る（けーき）。
        if not set(word.reading) <= HIRAGANA | {"ー"}:
            raise ValueError(f"{book.file_name}: 読みがひらがなでない {word.reading}")
    for name, data in book.images.items():
        size = len(data.encode())
        if size > 512 * 1024:
            raise ValueError(f"{book.file_name}: 絵が大きすぎる {name} {size}")


def write_book(book: Book, out_dir: Path) -> Path:
    validate(book)
    out = out_dir / book.file_name
    # 決まった並び・決まった時刻で書く。描き直しても差分が絵の分だけになる。
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(book.images):
            info = zipfile.ZipInfo(f"images/{name}", (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, book.images[name])
        info = zipfile.ZipInfo("words.yaml", (1980, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, encode_yaml(book))
    return out


def main():
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT_DIR
    out_dir.mkdir(parents=True, exist_ok=True)
    for book in build_books():
        out = write_book(book, out_dir)
        print(f"{out}  {len(book.words)} 語  {out.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
