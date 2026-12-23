"""生成玄幻修仙像素风 UI 素材（九宫格边框 / 按钮 / 图标）。
用法：python tools/gen_ui_assets.py  -> 输出到 assets/ui/
美术分辨率为 1 像素 = 1 美术点，导出时整数放大 S 倍，保证像素硬边。"""
import os
from PIL import Image

S = 2
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui")
os.makedirs(OUT, exist_ok=True)

def hexc(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

INK = hexc("#05060f")
GOLD = hexc("#d2a94f")
GOLD_L = hexc("#f6e3a1")
GOLD_D = hexc("#6b4f1f")
BLUE_LINE = hexc("#2c366e")
JADE = hexc("#6fe0c0")
JADE_D = hexc("#3f7f7a")
CLEAR = (0, 0, 0, 0)

def save(img, name):
    img = img.resize((img.width * S, img.height * S), Image.NEAREST)
    img.save(os.path.join(OUT, name))

def put(img, x, y, c):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), c)

def rect_ring(img, inset, color, w, h):
    for x in range(inset, w - inset):
        put(img, x, inset, color)
        put(img, x, h - 1 - inset, color)
    for y in range(inset, h - inset):
        put(img, inset, y, color)
        put(img, w - 1 - inset, y, color)

def fill(img, x0, y0, x1, y1, c):
    for y in range(y0, y1):
        for x in range(x0, x1):
            put(img, x, y, c)

def cut_corners(img, n=1):
    w, h = img.size
    for i in range(n):
        for j in range(n - i):
            for (x, y) in ((i, j), (w - 1 - i, j), (i, h - 1 - j), (w - 1 - i, h - 1 - j)):
                put(img, x, y, CLEAR)

# ---------------- 主面板（九宫格，美术 32x32，边距 9） ----------------
def make_panel(name="panel.png", bg="#0d1130", size=32):
    img = Image.new("RGBA", (size, size), hexc(bg, 246))
    # 细微点阵纹理
    for y in range(size):
        for x in range(size):
            if (x + y * 2) % 7 == 0:
                put(img, x, y, hexc("#121744", 246))
    rect_ring(img, 0, INK, size, size)
    rect_ring(img, 1, GOLD, size, size)
    rect_ring(img, 2, GOLD_D, size, size)
    rect_ring(img, 4, BLUE_LINE, size, size)
    cut_corners(img, 2)
    # 四角金色云纹托角
    def corner(cx, cy, dx, dy):
        for i in range(8):
            put(img, cx + dx * i, cy, GOLD_L if i < 6 else GOLD)
            put(img, cx, cy + dy * i, GOLD_L if i < 6 else GOLD)
            put(img, cx + dx * i, cy + dy, GOLD)
            put(img, cx + dx, cy + dy * i, GOLD)
        put(img, cx + dx * 3, cy + dy * 3, GOLD_L)
        put(img, cx + dx * 2, cy + dy * 3, GOLD)
        put(img, cx + dx * 3, cy + dy * 2, GOLD)
        put(img, cx + dx * 4, cy + dy * 4, JADE)
        put(img, cx + dx * 4 + dx, cy + dy * 4, INK)
        put(img, cx + dx * 4, cy + dy * 4 + dy, INK)
    corner(2, 2, 1, 1)
    corner(size - 3, 2, -1, 1)
    corner(2, size - 3, 1, -1)
    corner(size - 3, size - 3, -1, -1)
    save(img, name)

# ---------------- 按钮（九宫格，美术 16x16，边距 5） ----------------
def make_button(name, ring, face, hi, lo, inner_ring=None, pressed=False):
    n = 16
    img = Image.new("RGBA", (n, n), face)
    rect_ring(img, 0, INK, n, n)
    rect_ring(img, 1, ring, n, n)
    # 上高光 / 下阴影
    top, bot = (lo, hi) if pressed else (hi, lo)
    for x in range(2, n - 2):
        put(img, x, 2, top)
        put(img, x, n - 3, bot)
    if inner_ring:
        for x in range(3, n - 3):
            put(img, x, 3, inner_ring)
    cut_corners(img, 2)
    # 角点小装饰
    put(img, 2, 2, ring)
    put(img, n - 3, 2, ring)
    put(img, 2, n - 3, ring)
    put(img, n - 3, n - 3, ring)
    save(img, name)

# ---------------- 卡片（美术 16x16，边距 5） ----------------
def make_card(name="card.png"):
    n = 16
    img = Image.new("RGBA", (n, n), hexc("#111741", 232))
    rect_ring(img, 0, hexc("#05060f", 230), n, n)
    rect_ring(img, 1, hexc("#3a4a8a"), n, n)
    cut_corners(img, 1)
    for (x, y) in ((1, 1), (n - 2, 1), (1, n - 2), (n - 2, n - 2)):
        put(img, x, y, GOLD)
    save(img, name)

def make_card_hl(name="card_hl.png"):
    n = 16
    img = Image.new("RGBA", (n, n), hexc("#1a2150", 240))
    rect_ring(img, 0, INK, n, n)
    rect_ring(img, 1, GOLD, n, n)
    cut_corners(img, 1)
    for (x, y) in ((1, 1), (n - 2, 1), (1, n - 2), (n - 2, n - 2)):
        put(img, x, y, GOLD_L)
    save(img, name)

# ---------------- 提示条（美术 16x16，边距 6） ----------------
def make_toast(name="toast.png", ring=GOLD):
    n = 16
    img = Image.new("RGBA", (n, n), hexc("#090c20", 245))
    rect_ring(img, 0, INK, n, n)
    rect_ring(img, 1, ring, n, n)
    rect_ring(img, 2, GOLD_D if ring == GOLD else hexc("#6a2418"), n, n)
    cut_corners(img, 3)
    save(img, name)

# ---------------- 标题横幅（美术 48x16，水平拉伸） ----------------
def make_banner(name="banner.png"):
    w, h = 48, 16
    img = Image.new("RGBA", (w, h), hexc("#1a1f4f"))
    rect_ring(img, 0, INK, w, h)
    rect_ring(img, 1, GOLD, w, h)
    for x in range(2, w - 2):
        put(img, x, 2, hexc("#2b3478"))
        put(img, x, h - 3, hexc("#10143a"))
    cut_corners(img, 2)
    for i in range(5):
        put(img, 3 + i, h // 2, GOLD_L if i % 2 == 0 else GOLD)
        put(img, w - 4 - i, h // 2, GOLD_L if i % 2 == 0 else GOLD)
    save(img, name)

# ---------------- 像素图标 ----------------
def icon(name, rows, palette, outline=hexc("#1a0f05")):
    h = len(rows)
    w = len(rows[0])
    img = Image.new("RGBA", (w + 2, h + 2), CLEAR)
    mask = [[False] * (w + 2) for _ in range(h + 2)]
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch != ".":
                put(img, x + 1, y + 1, palette[ch])
                mask[y + 1][x + 1] = True
    for y in range(h + 2):
        for x in range(w + 2):
            if mask[y][x]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < w + 2 and 0 <= yy < h + 2 and mask[yy][xx]:
                    put(img, x, y, outline)
                    break
    save(img, name)

ICONS = {
    "icon_faith.png": ([
        ".....X......",
        "....XX......",
        "...XXX.X....",
        "...XXXXX....",
        "..XXXXXXX...",
        "..XXYYXXX...",
        ".XXYYYYXXX..",
        ".XXYYYYXXX..",
        ".XXXYYYXXX..",
        "..XXXYXXX...",
        "...XXXXX....",
        "....XXX.....",
    ], {"X": hexc("#f0a030"), "Y": hexc("#ffe9a0")}),
    "icon_output.png": ([
        ".....XX.....",
        "....XYYX....",
        "...XYYYYX...",
        "..XYYYZZYX..",
        ".XYYYZZZZYX.",
        "XYYYZZZZZZYX",
        "XYYZZZZZZZZX",
        ".XZZZZZZZZX.",
        "..XZZZZZZX..",
        "...XZZZZX...",
        "....XZZX....",
        ".....XX.....",
    ], {"X": hexc("#2a9d8f"), "Y": hexc("#9ff0d6"), "Z": hexc("#4fc9a8")}),
    "icon_domain.png": ([
        ".....XX.....",
        "....XXXX....",
        "...XXXXXX...",
        ".XXXXXXXXXX.",
        "..YYYYYYYY..",
        "...YZYYZY...",
        "...YYYYYY...",
        "..XXXXXXXX..",
        "...YZYYZY...",
        "...YYYYYY...",
        ".XXXXXXXXXX.",
        "..YYYYYYYY..",
    ], {"X": hexc("#c8503c"), "Y": hexc("#e8d5a0"), "Z": hexc("#5a3a1a")}),
    "icon_time.png": ([
        "....XXXX....",
        "..XXYYYY....",
        ".XYYYY......",
        ".XYYY.......",
        "XYYYY.......",
        "XYYYY.......",
        "XYYYY.......",
        "XYYYY.......",
        ".XYYY.......",
        ".XYYYY......",
        "..XXYYYY....",
        "....XXXX....",
    ], {"X": hexc("#8fb4dd"), "Y": hexc("#cfe6ff")}),
}

if __name__ == "__main__":
    make_panel("panel.png")
    make_panel("panel_dark.png", bg="#080a20")
    make_button("btn_normal.png", JADE_D, hexc("#1b2552"), hexc("#2e3d78"), hexc("#111731"))
    make_button("btn_hover.png", JADE, hexc("#243268"), hexc("#3a4c96"), hexc("#18204a"), inner_ring=hexc("#2f4a8a"))
    make_button("btn_pressed.png", hexc("#f0c85a"), hexc("#4a3a1a"), hexc("#7a6030"), hexc("#2a200c"), pressed=True)
    make_button("btn_disabled.png", hexc("#343a4a"), hexc("#10131f"), hexc("#171b2b"), hexc("#0c0e18"))
    make_card()
    make_card_hl()
    make_toast("toast.png")
    make_toast("toast_error.png", ring=hexc("#d8604a"))
    make_banner()
    for nm, (rows, pal) in ICONS.items():
        icon(nm, rows, pal)
    print("ok", sorted(os.listdir(OUT)))
