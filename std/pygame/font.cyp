# pygame.font: text as surfaces, with the fonts of the system.
#
#     f = font.Font(None, 32)                         # the standard font; Font("my.ttf", 32), SysFont("georgia", 32, bold=True)
#     s = f.render("Score: 12", True, "white")        # a surface with alpha; a background colour as fourth argument makes it opaque
#     f.render(text, True, "gold")                    # Arabic is joined and runs from right to left, also mixed with other text
#     font.Font("pixel", 16)                          # Cypra's own font of dots, the same on every system (ASCII only)
#
# The size is that of the em square in pixels. Characters that a font lacks come from another one. Lines are separated by "\n" and, with
# wraplength, where the width is used up.

import bits
import _pixels
from pygame.surface import Surface
from pygame.color import argb, Color

extern "fonts.h" link "gdi32" def cyf_there() -> bool threadsafe
extern "fonts.h" link "usp10" def cyf_open(name: str, size: int, bold: bool, italic: bool) -> File
extern "fonts.h" def cyf_metric(cell: File, what: int) -> int threadsafe
extern "fonts.h" def cyf_real_name(cell: File) -> str
extern "fonts.h" def cyf_add_file(path: str) -> int
extern "fonts.h" def cyf_names(out: list[str]) -> int
extern "fonts.h" def cyf_shape(cell: File, text: str, rtl: int) -> int
extern "fonts.h" def cyf_width() -> int
extern "fonts.h" def cyf_place(i: int, what: int) -> int
extern "fonts.h" def cyf_glyph(cell: File, face: int, glyph: int, smooth: bool) -> int
extern "fonts.h" def cyf_coverage(out: ptr, n: int)

FONT_LEFT = 0
FONT_CENTER = 1
FONT_RIGHT = 2

# The letters from ! to ~, 13 digits each: the width, then 9 rows of dots
_PIXELS = ("10000000001f43000005a0000050afa94afa8005047d1c5f1000519d10845cc0050c95115934001000000000180200000001aa902000000025560500abbeea8000500213e420000"
    "20000000000584000000f000001000000000004400011224880050e9ceb9cb8003000002c925c050e884c887c0051e085c10f80050232a5f1080051f878218b800506443d18b800"
    "51f088442100050e8c5d18b80050e8c5e113000100000000004820000000010584000124842100400000f0f0000400084212480050e884c40100050e8deb78380050e8c7f18c400"
    "51e8c7d18f80050e8c2108b80051e8c6318f80051f843d087c0051f843d08400050f842718bc005118c7f18c40030000074925c0503084218b80051195314944005108421087c00"
    "511dd6b18c400511ce6b39c40050e8c6318b80051e8c7d08400050e8c6359340051e8c7d49440050f841c10f80051f21084210005118c6318b8005118c62a510005118c6b5dc400"
    "5118a88a8c4005118a8842100051f0888887c00200000003aab040008842211002000000035570504544000000050000000003e020000000240004000006179700400088e999e00"
    "4000007888700400011799970040000069f870030000014ba4804000007999716400088e999900100000000017c20000000115564000889aca900200000002aa9050006ab5ad400"
    "400000e9999004000006999600400000e999e88400000799971130000001749004000007861e0030000025d244040000099997005000463151000500046b5aa8004000009969900"
    "4000009999716400000f168f0030000014a244010000000001fe300000448a500509b000000000")

# The picture of one glyph: how much of each pixel it covers
class Glyph:
    width: int
    height: int
    left: int                       # from the point on the base line
    top: int                        # upwards
    mask: bytes
# A glyph in a line of text; x and y are the point on the base line
struct Placed:
    key: int
    x: int
    y: int

_NO_GLYPH = Glyph(0, 0, 0, 0, b"")
def _simple(name: str) -> str: return "".join([ch for ch in name.lower() if ch.isalnum()])
_known: dict[str, str] = {}
def _all() -> dict[str, str]:
    if not _known and cyf_there():
        room = [""] * 4000
        for n in room[:cyf_names(room)]: _known[_simple(n)] = n
    return _known
# The names of the fonts of the system, in small letters without spaces
def get_fonts() -> list[str]: return list(_all().keys())
def get_default_font() -> str: return "arial"
# The first of the names that exists as the system calls it, or None. name: "a,b" or a list
def match_font(name, bold: bool = False, italic: bool = False) -> str?:
    if isinstance(name, str): names = name.split(",")
    else: names = [n for n in name]
    for n in names:
        real = _all().get(_simple(n))
        if real is not None: return real
    return None

def _u16(b: bytes, i: int) -> int: return int(b[i]) << 8 | int(b[i + 1])
def _u32(b: bytes, i: int) -> int: return _u16(b, i) << 16 | _u16(b, i + 2)
# The family and the weight of the font in a file
def _family(b: bytes, path: str) -> (str, bool, bool):
    name, bold, italic = "", False, False
    try:
        at = _u32(b, 12) if b[:4] == b"ttcf" else 0
        for t in range(_u16(b, at + 4)):
            entry = at + 12 + 16 * t
            tag, o = b[entry:entry + 4], _u32(b, entry + 8)
            if tag == b"OS/2":
                bold = _u16(b, o + 4) >= 600
                italic = _u16(b, o + 62) & 1 != 0
            if tag != b"name": continue
            for r in range(_u16(b, o + 2)):
                e = o + 6 + 12 * r
                if _u16(b, e) != 3 or _u16(b, e + 6) != 1 or (name and _u16(b, e + 4) != 0x409): continue
                s = o + _u16(b, o + 4) + _u16(b, e + 10)
                name = "".join([chr(_u16(b, s + k)) for k in range(0, _u16(b, e + 8), 2)])
    except IndexError: pass
    if not name: raise RuntimeError(f"{path} is not a font file")
    return name, bold, italic
_files: dict[str, (str, bool, bool)] = {}

class Font:
    _h: File?                       # None: the pixel font
    name: str
    _size: int
    _bold: bool
    _italic: bool
    bold_file: bool = False
    underline: bool = False
    strikethrough: bool = False
    align: int = 0
    _dot: int = 1                   # pixels per dot of the pixel font
    _glyphs: dict[int, Glyph] = {}
    _shaped: dict[str, (list[Placed], int)] = {}    # lines that were laid out already: games write the same texts in every picture

    def __init__(self, name=None, size: int = 20, bold: bool = False, italic: bool = False):
        if name is None: self._start("Arial", size, True, italic)
        else: self._start(name, size, bold, italic)
    def _start(self, name: str, size: int, bold: bool, italic: bool):
        self._size = max(size, 1)
        self._bold = bold
        self._italic = italic
        self.name = name
        end = name[-4:].lower()
        if end in (".ttf", ".otf", ".ttc"):
            if name not in _files:
                with open(name, "rb") as f: _files[name] = _family(f.read_bytes(-1), name)
                if cyf_there() and cyf_add_file(name) == 0: raise RuntimeError(f"{name} is not a font file")
            family, b, i = _files[name]
            self.name = family
            self._bold = bold or b
            self._italic = italic or i
        self._open()
    def _open(self):
        self._glyphs = {}
        self._shaped = {}
        if self.name == "pixel" or not cyf_there():
            self.name = "pixel"
            self._h = None
            self._dot = max(self._size // 8, 1)
        else: self._h = cyf_open(self.name, self._size, self._bold, self._italic)
    def __repr__(self) -> str: return f"<Font {self.name} {self._size}>"

    @property
    def point_size(self) -> int: return self._size
    @point_size.setter
    def point_size(self, v: int): self.set_point_size(v)
    def get_point_size(self) -> int: return self._size
    def set_point_size(self, size: int):
        self._size = max(size, 1)
        self._open()
    @property
    def bold(self) -> bool: return self._bold
    @bold.setter
    def bold(self, v: bool):
        self._bold = v
        self._open()
    @property
    def italic(self) -> bool: return self._italic
    @italic.setter
    def italic(self, v: bool):
        self._italic = v
        self._open()
    def get_bold(self) -> bool: return self._bold
    def set_bold(self, value: bool): self.bold = value
    def get_italic(self) -> bool: return self._italic
    def set_italic(self, value: bool): self.italic = value
    def get_underline(self) -> bool: return self.underline
    def set_underline(self, value: bool): self.underline = value
    def get_strikethrough(self) -> bool: return self.strikethrough
    def set_strikethrough(self, value: bool): self.strikethrough = value

    def get_ascent(self) -> int: return self._metric(0)
    def get_descent(self) -> int: return -self._metric(1)
    def get_height(self) -> int: return self._metric(0) + self._metric(1)
    def get_linesize(self) -> int: return self._metric(2)
    def _metric(self, what: int) -> int:
        h = self._h
        if h is None: return self._dot * [7, 2, 10, 5][what]
        return cyf_metric(h, what)

    # The glyphs of one line from left to right, and its width. (The list is kept: do not change it)
    def layout(self, text: str) -> (list[Placed], int):
        old = self._shaped.get(text)
        if old is not None: return old
        if len(self._shaped) >= 1000: self._shaped.clear()
        new = self._shape(text)
        self._shaped[text] = new
        return new
    def _shape(self, text: str) -> (list[Placed], int):
        out: list[Placed] = []
        h = self._h
        if h is None:
            x = 0
            for ch in text:
                c = ord(ch)
                if c == 32 or c == 9: x += 4 * self._dot * (1 if c == 32 else 4)
                else:
                    c = c if 33 <= c <= 126 else 63
                    out.append(Placed(c, x, 0))
                    x += (int(_PIXELS[(c - 33) * 13], 16) + 1) * self._dot
            return out, max(x - self._dot, 0) if out else x
        n = cyf_shape(h, text, -1)
        w = cyf_width()
        for i in range(n): out.append(Placed(cyf_place(i, 0) << 20 | cyf_place(i, 1), cyf_place(i, 2), cyf_place(i, 3)))
        return out, w
    # The picture of a glyph of layout()
    def glyph(self, key: int, antialias: bool = True) -> Glyph:
        k = key if antialias else key | 1 << 40
        g = self._glyphs.get(k)
        if g is None:
            g = self._draw(key, antialias)
            self._glyphs[k] = g
        return g
    def _draw(self, key: int, antialias: bool) -> Glyph:
        h = self._h
        if h is None:
            at = (key - 33) * 13
            w, rows, d = int(_PIXELS[at], 16), int(_PIXELS[at + 1:at + 13], 16), self._dot
            mask = [u8(0)] * (w * 9 * d * d)
            for y in range(9 * d):
                for x in range(w * d):
                    if rows >> (w * 9 - 1 - (y // d * w + x // d)) & 1: mask[y * w * d + x] = 255
            return Glyph(w * d, 9 * d, 0, 7 * d, mask)
        m = cyf_glyph(h, key >> 20, key & 0xFFFFF, antialias)
        w, rows = m >> 48, m >> 32 & 0xFFFF
        if w == 0 or rows == 0: return _NO_GLYPH
        mask = [u8(0)] * (w * rows)
        cyf_coverage(mask, w * rows)
        return Glyph(w, rows, (m >> 16 & 0xFFFF) - 32768, (m & 0xFFFF) - 32768, mask)

    def _lines(self, text: str, wraplength: int) -> list[str]:
        out: list[str] = []
        for line in text.replace("\r\n", "\n").split("\n"):
            if wraplength <= 0 or self.layout(line)[1] <= wraplength:
                out.append(line)
                continue
            now = ""
            for word in line.split(" "):
                longer = f"{now} {word}" if now else word
                if now and self.layout(longer)[1] > wraplength:
                    out.append(now)
                    now = word
                else: now = longer
            out.append(now)
        return out
    # Width and height that render() will need
    def size(self, text: str) -> (int, int):
        lines = self._lines(text, 0)
        return (max([self.layout(l)[1] for l in lines]), self.get_height() + (len(lines) - 1) * self.get_linesize())
    # For each character: left, right, bottom and top edge of what is drawn, and the way to the next one
    def metrics(self, text: str) -> list[(int, int, int, int, int)]:
        out: list[(int, int, int, int, int)] = []
        for ch in text:
            p, w = self.layout(ch)
            g = self.glyph(p[0].key) if p else _NO_GLYPH
            out.append((g.left, g.left + g.width, g.top - g.height, g.top, w))
        return out
    def render(self, text: str, antialias: bool, color, background=None, wraplength: int = 0) -> Surface:
        c = argb(color)
        rows: list[(list[Placed], int)] = [self.layout(l) for l in self._lines(text, wraplength)]
        up, step = self._metric(0), self.get_linesize()
        width = max([w for _, w in rows])
        # slanted and big letters reach over the ends
        before = after = 0
        for ps, w in rows:
            for p in ps:
                g = self.glyph(p.key, antialias)
                before = max(before, -(p.x + g.left))
                after = max(after, p.x + g.left + g.width - width)
        before = min(before, self._size)
        s = Surface((width + before + max(after, 0), self.get_height() + (len(rows) - 1) * step), 0x10000 if background is None else 0)
        if background is not None: s.fill(background)
        for i, row in enumerate(rows):
            shift = before + (0 if self.align == 0 else (width - row[1]) // 2 if self.align == 1 else width - row[1])
            for p in row[0]: self._stamp(s, self.glyph(p.key, antialias), shift + p.x, i * step + up + p.y, c)
            thick = max(self._size // 14, 1)
            if self.underline: s.fill(Color(c), (shift, i * step + up + thick, row[1], thick))
            if self.strikethrough: s.fill(Color(c), (shift, i * step + up - self._size // 3, row[1], thick))
        return s
    def _stamp(self, s: Surface, g: Glyph, x: int, y: int, c: u32):
        x0, y0 = x + g.left, y - g.top
        a, b, e, f = max(x0, 0), max(y0, 0), min(x0 + g.width, s.width), min(y0 + g.height, s.height)
        if a >= e or b >= f: return
        _pixels.stamp(s._px, b * s._p + a, s._p, g.mask, (b - y0) * g.width + a - x0, g.width, e - a, f - b, c, not s._alpha)

# name: one of get_fonts(), several with commas between, or a list; the first that exists is taken, and the standard font when there is none
def SysFont(name, size: int, bold: bool = False, italic: bool = False) -> Font:
    if name is None: return Font(None, size, bold, italic)
    else:
        real = match_font(name)
        if real is None: return Font(None, size, bold, italic)
        return Font(real, size, bold, italic)

_on = [False]
def init(): _on[0] = True
def quit(): _on[0] = False
def get_init() -> bool: return _on[0]
