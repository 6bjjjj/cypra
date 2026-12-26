# Pictures in memory and in files: the module PIL.Image. Its function open() would hide the built-in one here, so it has another name and
# PIL/Image.cyp gives it the right one. The numbers of resize, rotate, convert, paste and alpha_composite are those of Pillow, to the last bit.
#
# A picture is one list of bytes, row after row, with as many bytes per pixel as the mode has letters ("1" and "P" one, "I;16" two).

import zlib, bits, _pixels
import _libm as _m


class UnidentifiedImageError(OSError): pass

NEAREST = 0
LANCZOS = 1
BILINEAR = 2
BICUBIC = 3
BOX = 4
HAMMING = 5
FLIP_LEFT_RIGHT = 0
FLIP_TOP_BOTTOM = 1
ROTATE_90 = 2
ROTATE_180 = 3
ROTATE_270 = 4
TRANSPOSE = 5
TRANSVERSE = 6
MAX_IMAGE_PIXELS = 1 << 28

def _depth(mode: str) -> int:
    if mode == "1" or mode == "L" or mode == "P": return 1
    if mode == "LA" or mode == "I;16": return 2
    if mode == "RGB": return 3
    if mode == "RGBA": return 4
    raise ValueError(f"unrecognized image mode: {mode!r} (this module knows 1, L, LA, P, RGB, RGBA and I;16)")

# What getpixel() gives: a number for pictures with one channel, a tuple for the others. A program can take it for either: compare it with 5 or with
# (255, 0, 0), write r, g, b = p, or p[0], or int(p)
struct Pixel:
    _a: int
    _b: int
    _c: int
    _d: int
    _n: int
    def __len__(self) -> int: return self._n
    def __getitem__(self, i: int) -> int:
        k = i + self._n if i < 0 else i
        if k < 0 or k >= self._n: raise IndexError("tuple index out of range")
        return self._a if k == 0 else self._b if k == 1 else self._c if k == 2 else self._d
    def __iter__(self):
        for i in range(self._n): yield self[i]
    def __int__(self) -> int:
        if self._n != 1: raise TypeError("this picture has several channels: a pixel is a tuple, not a number")
        return self._a
    def __eq__(self, o) -> bool:
        if isinstance(o, Pixel): return self._n == o._n and self._a == o._a and self._b == o._b and self._c == o._c and self._d == o._d
        elif isinstance(o, (int, float, bool)): return self._n == 1 and self._a == o
        else: return self._n == len(o) and self == _pixel(o)
    def __ne__(self, o) -> bool: return not (self == o)
    def __lt__(self, o) -> bool: return int(self) < int(o)
    def __gt__(self, o) -> bool: return int(self) > int(o)
    def __le__(self, o) -> bool: return int(self) <= int(o)
    def __ge__(self, o) -> bool: return int(self) >= int(o)
    def __hash__(self) -> int: return hash((self._a, self._b, self._c, self._d, self._n))
    def __repr__(self) -> str: return str(self._a) if self._n == 1 else "(" + ", ".join([str(x) for x in self]) + ")"
def _pixel(v) -> Pixel:
    if isinstance(v, Pixel): return v
    elif isinstance(v, (int, bool, u8)): return Pixel(int(v), 0, 0, 0, 1)
    elif isinstance(v, float): return Pixel(int(v), 0, 0, 0, 1)
    else:
        p = Pixel(0, 0, 0, 0, len(v))
        i = 0
        for x in v:
            if i == 0: p._a = int(x)
            elif i == 1: p._b = int(x)
            elif i == 2: p._c = int(x)
            elif i == 3: p._d = int(x)
            i += 1
        if i > 4: raise TypeError("a colour has at most four numbers")
        return p

_NAMES: tuple[(str, int), ...] = (("black", 0), ("white", 0xFFFFFF), ("red", 0xFF0000), ("green", 0x008000), ("lime", 0x00FF00), ("blue", 0x0000FF), ("yellow", 0xFFFF00), ("cyan", 0x00FFFF), ("magenta", 0xFF00FF),
    ("gray", 0x808080), ("grey", 0x808080), ("silver", 0xC0C0C0), ("maroon", 0x800000), ("olive", 0x808000), ("navy", 0x000080), ("purple", 0x800080), ("teal", 0x008080), ("orange", 0xFFA500), ("brown", 0xA52A2A), ("pink", 0xFFC0CB))
def _named(text: str) -> Pixel:
    s = text.strip().lower()
    if s.startswith("#") and all([c in "0123456789abcdef" for c in s[1:]]):
        h = s[1:]
        if len(h) == 3 or len(h) == 4: h = "".join([c + c for c in h])
        if len(h) == 6 or len(h) == 8:
            v = int(h, 16)
            return Pixel(v >> 16, v >> 8 & 255, v & 255, 0, 3) if len(h) == 6 else Pixel(v >> 24, v >> 16 & 255, v >> 8 & 255, v & 255, 4)
    for name, v in _NAMES:
        if name == s: return Pixel(v >> 16, v >> 8 & 255, v & 255, 0, 3)
    raise ValueError(f"unknown color specifier: {text!r}")

@inline
def _clip(v: int) -> int: return 0 if v < 0 else 255 if v > 255 else v
@inline
def _gray(r: int, g: int, b: int) -> int: return r * 19595 + g * 38470 + b * 7471 + 0x8000 >> 16
# n bytes for each of `count` pixels: s over d, by the mask, whose bytes are m apart. (255 gives s and 0 gives d, also by the formula)
@inline
def _mix_row(d: bytes, i: int, s: bytes, j: int, mask: bytes, at: int, m: int, count: int, n: int):
    for x in range(count):
        a = i32(mask[at + x * m])
        for k in range(n):
            t = i32(d[i + x * n + k]) *% (255 -% a) +% i32(s[j + x * n + k]) *% a +% 128
            d[i + x * n + k] = u8((t >> 8) +% t >> 8 & 255)
# a / 255, rounded, for a up to 65025
@inline
def _by255(a: int) -> int:
    t = a + 128
    return (t >> 8) + t >> 8

class Image:
    mode: str
    size: (int, int)
    _px: bytes
    palette: bytes          # modes "P": three bytes per colour
    _clear: bytes           # what a PNG file says about transparency: an alpha for each colour of a palette, or one colour that is clear
    format: str
    info: dict[str, str]
    def __init__(self, mode: str, size: (int, int), px: bytes):
        self.mode = mode
        self.size = size
        self._px = px
        self.palette = []
        self._clear = []
        self.format = ""
        self.info = {}
    @property
    def width(self) -> int: return self.size[0]
    @property
    def height(self) -> int: return self.size[1]
    @property
    def has_transparency_data(self) -> bool: return self.mode in ["RGBA", "LA"] or len(self._clear) > 0
    def getbands(self) -> list[str]: return [c for c in self.mode] if self.mode != "I;16" else ["I"]
    def __repr__(self) -> str: return f"<PIL.Image.Image image mode={self.mode} size={self.size[0]}x{self.size[1]}>"
    def __eq__(self, o) -> bool: return self.mode == o.mode and self.size == o.size and self._px == o._px and self.palette == o.palette
    def __enter__(self) -> Image: return self
    def __exit__(self): pass
    def close(self): pass
    def _like(self, mode: str, size: (int, int), px: bytes) -> Image:
        r = Image(mode, size, px)
        r.info = self.info
        if mode == self.mode:
            r.palette = self.palette
            r._clear = self._clear
        return r
    def copy(self) -> Image: return self._like(self.mode, self.size, self._px[:])
    # The bytes, row after row; in the mode "1" eight pixels share a byte
    def tobytes(self) -> bytes:
        if self.mode != "1": return self._px[:]
        return _pack_bits(self._px, self.width, self.height, 1)

    # ------------------------------------------------ single pixels
    def _at(self, xy) -> int:
        w, h = self.size
        x, y = int(xy[0]), int(xy[1])
        if x < 0: x += w
        if y < 0: y += h
        if x < 0 or y < 0 or x >= w or y >= h: raise IndexError("image index out of range")
        return (y * w + x) * _depth(self.mode)
    def getpixel(self, xy) -> Pixel:
        i, n, p = self._at(xy), _depth(self.mode), self._px
        if self.mode == "I;16": return Pixel(int(bits.u16_at(p, i)), 0, 0, 0, 1)
        return Pixel(int(p[i]), int(p[i + 1]) if n > 1 else 0, int(p[i + 2]) if n > 2 else 0, int(p[i + 3]) if n > 3 else 0, n)
    # value: a number, a tuple, or a colour as text such as "#ff8000" or "red"
    def putpixel(self, xy, value):
        i = self._at(xy)
        for b in self._color(value):
            self._px[i] = b
            i += 1
    # The bytes of a colour in this mode
    def _color(self, value) -> bytes:
        if isinstance(value, str):
            c = _named(value)
            if self.mode in ["1", "L", "LA", "I;16"]: c = Pixel(_gray(c._a, c._b, c._c), 255, 0, 0, 2 if self.mode == "LA" else 1)
        else: c = _pixel(value)
        if self.mode == "I;16":
            v = min(max(c._a, 0), 65535)
            return [u8(v & 255), u8(v >> 8)]
        n = _depth(self.mode)
        if self.mode == "P" and c._n >= 3:
            for i in range(0, len(self.palette), 3):
                if self.palette[i] == c._a and self.palette[i + 1] == c._b and self.palette[i + 2] == c._c: return [u8(i // 3)]
            if len(self.palette) >= 768: raise ValueError("cannot allocate more than 256 colors")
            self.palette = self.palette + [u8(_clip(c._a)), u8(_clip(c._b)), u8(_clip(c._c))]
            return [u8(len(self.palette) // 3 - 1)]
        if self.mode == "1": return [255 if int(c) != 0 else 0]
        # a single number for several channels is 0xAABBGGRR
        if n >= 3 and c._n == 1: return [u8(c._a >> 8 * k & 255) for k in range(n)]
        if c._n == n or c._n == n - 1 and n % 2 == 0 or n == 3 and c._n == 4:
            v = [_clip(c._a), _clip(c._b), _clip(c._c), _clip(c._d)]
            if c._n < n and n == 4: v[3] = 255          # a missing alpha
            return [u8(x) for x in v[:n]]
        raise TypeError(f"color must be int or tuple of {n} numbers for mode {self.mode}")
    # pixels = image.load(); pixels[x, y] = pixels[0, 0]
    def load(self) -> PixelAccess: return PixelAccess(self)
    def getdata(self) -> list[Pixel]:
        w, h = self.size
        return [self.getpixel((x, y)) for y in range(h) for x in range(w)]
    def putdata(self, data):
        w, i = self.width, 0
        for v in data:
            self.putpixel((i % w, i // w), v)
            i += 1
    # The smallest box around everything that is not 0 (of RGBA and LA: that is not clear); None when there is nothing
    def getbbox(self) -> (int, int, int, int)?:
        n, (w, h), p = _depth(self.mode), self.size, self._px
        first = n - 1 if self.mode in ["RGBA", "LA"] else 0
        x0, y0, x1, y1 = w, h, 0, 0
        for y in range(h):
            for x in range(w):
                i = (y * w + x) * n
                some = False
                for k in range(i + first, i + n): some = some or p[k] != 0
                if some: x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + 1), y + 1
        return None if x1 == 0 else (x0, y0, x1, y1)
    # How often each value occurs, 256 numbers for each channel
    def histogram(self) -> list[int]:
        n = _depth(self.mode)
        out = [0] * (256 * n)
        for i, v in enumerate(self._px): out[i % n * 256 + int(v)] += 1
        return out
    # The smallest and the largest value of each channel
    def getextrema(self) -> list[(int, int)]:
        if self.mode == "I;16":
            v = [int(bits.u16_at(self._px, i)) for i in range(0, len(self._px), 2)]
            return [(min(v), max(v))]
        h = self.histogram()
        out: list[(int, int)] = []
        for k in range(0, len(h), 256):
            used = [i for i in range(256) if h[k + i] > 0]
            out.append((used[0], used[-1]) if used else (0, 0))
        return out

    # ------------------------------------------------ parts
    # box: (left, upper, right, lower); parts outside of the picture are 0
    def crop(self, box=None) -> Image:
        if box is None: return self.copy()
        else:
            x0, y0, x1, y1 = _whole(box[0]), _whole(box[1]), _whole(box[2]), _whole(box[3])
            if x1 < x0: raise ValueError("Coordinate 'right' is less than 'left'")
            if y1 < y0: raise ValueError("Coordinate 'lower' is less than 'upper'")
            w, h, n = x1 - x0, y1 - y0, _depth(self.mode)
            _limit(w, h)
            out = [u8(0)] * (w * h * n)
            _blit(self._px, self.size, x0, y0, out, (w, h), 0, 0, w, h, n)
            return self._like(self.mode, (w, h), out)
    # im: a picture or a colour. box: the upper left corner, or all four numbers. mask: where it is 255 the new pixels count, where it is 0 the old ones
    # ("1", "L", or the alpha of "LA" and "RGBA")
    def paste(self, im, box=None, mask: Image? = None):
        x0, y0, w, h = 0, 0, self.width, self.height
        at: list[int] = []
        if box is not None: at = [int(v) for v in box]
        if len(at) not in [0, 2, 4]: raise ValueError("box must have two or four numbers")
        if at: x0, y0 = at[0], at[1]
        if len(at) == 4: w, h = at[2] - x0, at[3] - y0
        elif at and mask is not None: w, h = mask.size
        if isinstance(im, Image):
            if len(at) != 4: w, h = im.size
            if im.size != (w, h): raise ValueError("images do not match")
            src = im if im.mode == self.mode else im.convert(self.mode)
            if src is self: src = self.copy()
        else: src = Image(self.mode, (w, h), _fill(self._color(im), max(w, 0) * max(h, 0)))
        n = _depth(self.mode)
        if mask is None: _blit(src._px, src.size, 0, 0, self._px, self.size, x0, y0, w, h, n)
        else:
            if mask.size != (w, h): raise ValueError("images do not match")
            if mask.mode not in ["1", "L", "LA", "RGBA"]: raise ValueError("bad transparency mask")
            m, mp, s, p = _depth(mask.mode), mask._px, src._px, self._px
            wide = self.mode == "I;16"
            first, count = max(0, -x0), min(w, self.width - x0) - max(0, -x0)
            for y in range(max(0, -y0), min(h, self.height - y0)):
                i, j, ma = ((y + y0) * self.width + max(x0, 0)) * n, (y * w + first) * n, (y * w + first) * m + m - 1
                if wide:
                    for x in range(count):
                        if mp[ma + x * m] >= 128: p[i + 2 * x], p[i + 2 * x + 1] = s[j + 2 * x], s[j + 2 * x + 1]
                elif n == 3: _mix_row(p, i, s, j, mp, ma, m, count, 3)
                elif n == 4: _mix_row(p, i, s, j, mp, ma, m, count, 4)
                elif n == 1: _mix_row(p, i, s, j, mp, ma, m, count, 1)
                else: _mix_row(p, i, s, j, mp, ma, m, count, 2)
    # Puts a picture with alpha over this one, both RGBA
    def alpha_composite(self, im: Image, dest: (int, int) = (0, 0), source: (int, int) = (0, 0)):
        part = im.crop((source[0], source[1], im.width, im.height)) if source != (0, 0) else im
        box = (dest[0], dest[1], dest[0] + part.width, dest[1] + part.height)
        self.paste(alpha_composite(self.crop(box), part), box)
    def split(self) -> list[Image]: return [self.getchannel(i) for i in range(_depth(self.mode))] if self.mode != "I;16" else [self.copy()]
    # One channel as a picture "L"; by number or letter ("A")
    def getchannel(self, channel) -> Image:
        if isinstance(channel, str): k = self.getbands().index(channel) if channel in self.getbands() else -1
        else: k = channel
        n = _depth(self.mode)
        if k < 0 or k >= n or self.mode == "I;16": raise ValueError(f"The image has no channel {channel!r}")
        return Image("L", self.size, self._px[k::n])
    # alpha: a number or a picture "L"; the mode becomes one with alpha
    def putalpha(self, alpha):
        if self.mode not in ["RGBA", "LA"]:
            c = self.convert("LA" if self.mode in ["1", "L"] else "RGBA")
            self.mode, self._px, self.palette, self._clear = c.mode, c._px, [], []
        n = _depth(self.mode)
        if isinstance(alpha, int):
            for i in range(n - 1, len(self._px), n): self._px[i] = u8(_clip(alpha))
        else:
            if alpha.size != self.size: raise ValueError("images do not match")
            if alpha.mode not in ["1", "L"]: raise ValueError("illegal image mode")
            self._px[n - 1::n] = alpha._px

    # ------------------------------------------------ all pixels
    # lut: a function of one number, or 256 numbers (or 256 for each channel)
    def point(self, lut) -> Image:
        n = _depth(self.mode)
        if self.mode == "I;16": raise ValueError("point() works with 8 bits per channel")
        if isinstance(lut, list): t = [u8(_clip(int(v))) for v in lut]
        else: t = [u8(_clip(int(lut(i)))) for i in range(256)]
        if len(t) == 256 and n > 1: t = t * n
        if len(t) != 256 * n: raise ValueError("wrong number of lut entries")
        out = self._px[:]
        for i in range(len(out)): out[i] = t[i % n * 256 + int(out[i])]
        return self._like(self.mode, self.size, out)
    # dither: for the mode "1" the default spreads errors to the neighbours, 0 compares with 128
    def convert(self, mode: str, dither: int = 3) -> Image:
        if mode == self.mode: return self.copy()
        p, n, count = self._px, _depth(self.mode), self.width * self.height
        if self.mode == "P" and mode == "1": return self.convert("RGB").convert("1", 0)
        if self.mode == "P" or self.mode in ["L", "RGB"] and self._clear and mode in ["RGBA", "LA"]: return self._colors(mode)
        m = _depth(mode)
        if mode == "P" and self.mode not in ["L", "1"]: raise ValueError(f"conversion from {self.mode} to P not supported")
        if mode == "1":
            if n < 3: return Image("1", self.size, _two_colors(self.convert("L")._px if n == 2 else p, self.width, self.height, dither != 0))
            # (from colours with other weights than for "L")
            g = [u8((int(p[i]) * 299 + int(p[i + 1]) * 587 + int(p[i + 2]) * 114) // 1000) for i in range(0, len(p), n)]
            return Image("1", self.size, _two_colors(g, self.width, self.height, dither != 0))
        if self.mode == "I;16":
            if mode != "L": return self.convert("L").convert(mode)
            return Image("L", self.size, [u8(min(int(bits.u16_at(p, 2 * i)), 255)) for i in range(count)])
        out = [u8(0)] * (count * m)
        if mode == "I;16":
            g = self.convert("L")._px if self.mode != "1" else p
            for i in range(count): bits.set_u16(out, 2 * i, u16(g[i]))
        elif n == 1 and m == 1: out = p[:]
        elif n <= 2:                            # grey, with or without alpha
            for i in range(count):
                v = p[i * n]
                for k in range(m if m < 3 else 3): out[i * m + k] = v
                if m == 2 or m == 4: out[i * m + m - 1] = p[2 * i + 1] if n == 2 else 255
        elif m <= 2:
            _pixels.channels(p, out, count, n, m)
            if m == 2:
                for i in range(count): out[2 * i + 1] = p[4 * i + 3] if n == 4 else 255
        elif n == 3:                            # (in Cypra as fast as in C)
            for i in range(count): out[4 * i], out[4 * i + 1], out[4 * i + 2], out[4 * i + 3] = p[3 * i], p[3 * i + 1], p[3 * i + 2], u8(255)
        else: _pixels.channels(p, out, count, n, m)
        r = self._like(mode, self.size, out)
        if mode == "P":
            r.palette = [u8(i // 3) for i in range(768)]
        return r
    # From a palette, or with one colour that is clear
    def _colors(self, mode: str) -> Image:
        p, count = self._px, self.width * self.height
        out = [u8(255)] * (count * 4)
        if self.mode == "P":
            t = [u8(0)] * 1024
            for i in range(256):
                for k in range(3): t[4 * i + k] = self.palette[3 * i + k] if 3 * i + k < len(self.palette) else 0
                t[4 * i + 3] = self._clear[i] if i < len(self._clear) else 255
            for i in range(count): bits.set_u32(out, 4 * i, bits.u32_at(t, 4 * int(p[i])))
        else:
            n = _depth(self.mode)
            for i in range(count):
                same = True
                for k in range(3):
                    v = p[i * n + (k if n == 3 else 0)]
                    out[4 * i + k] = v
                    same = same and v == self._clear[k if n == 3 else 0]
                if same: out[4 * i + 3] = 0
        r = self._like("RGBA", self.size, out)
        r.palette, r._clear = [], []
        return r if mode == "RGBA" else r.convert(mode)
    def transpose(self, method: int) -> Image:
        (w, h), n, p = self.size, _depth(self.mode), self._px
        if method < 0 or method > 6: raise ValueError("unknown transpose method")
        turned = method in [ROTATE_90, ROTATE_270, TRANSPOSE, TRANSVERSE]
        W, H = (h, w) if turned else (w, h)
        out = [u8(0)] * len(p)
        for y in range(H):
            # the source of the first pixel of the row, and the step from one to the next
            if method == FLIP_LEFT_RIGHT: at, step = y * w + w - 1, -1
            elif method == FLIP_TOP_BOTTOM: at, step = (h - 1 - y) * w, 1
            elif method == ROTATE_180: at, step = (h - 1 - y) * w + w - 1, -1
            elif method == ROTATE_90: at, step = w - 1 - y, w
            elif method == ROTATE_270: at, step = (h - 1) * w + y, -w
            elif method == TRANSPOSE: at, step = y, w
            else: at, step = (h - 1) * w + w - 1 - y, -w
            o = y * W * n
            for x in range(W):
                for k in range(n): out[o + k] = p[at * n + k]
                o += n
                at += step
        return self._like(self.mode, (W, H), out)
    # Turned to the left by `angle` degrees. expand: the picture grows so that the corners stay inside
    def rotate(self, angle, resample: int = NEAREST, expand: bool = False, fillcolor=None) -> Image:
        a = float(angle) % 360.0
        w, h = self.size
        if a == 0.0: return self.copy()
        if a == 180.0: return self.transpose(ROTATE_180)
        if (a == 90.0 or a == 270.0) and (expand or w == h): return self.transpose(ROTATE_90 if a == 90.0 else ROTATE_270)
        r = -a * (3.141592653589793 / 180.0)
        c, s = round(_m.cos(r), 15), round(_m.sin(r), 15)
        m = [c, s, 0.0, -s, c, 0.0]
        cx, cy = w / 2, h / 2
        m[2] = m[0] * -cx + m[1] * -cy + m[2] + cx
        m[5] = m[3] * -cx + m[4] * -cy + m[5] + cy
        W, H = w, h
        if expand:
            xs = [m[0] * x + m[1] * y + m[2] for x, y in [(0, 0), (w, 0), (w, h), (0, h)]]
            ys = [m[3] * x + m[4] * y + m[5] for x, y in [(0, 0), (w, 0), (w, h), (0, h)]]
            W = int(-_m.floor(-max(xs))) - int(_m.floor(min(xs)))
            H = int(-_m.floor(-max(ys))) - int(_m.floor(min(ys)))
            # the middle of the larger picture is the middle of the old one
            dx, dy = -(W - w) / 2.0, -(H - h) / 2.0
            m[2] += m[0] * dx + m[1] * dy
            m[5] += m[3] * dx + m[4] * dy
        if fillcolor is None: return self.transform((W, H), 0, m, resample)
        else: return self.transform((W, H), 0, m, resample, fillcolor)
    # Each pixel (x, y) of the result comes from (a x + b y + c, d x + e y + f); method must be 0 (AFFINE)
    def transform(self, size: (int, int), method: int, data, resample: int = NEAREST, fillcolor=None) -> Image:
        if method != 0: raise ValueError("only affine transformations (method 0) exist")
        if resample not in [NEAREST, BILINEAR, BICUBIC]: raise ValueError("this filter cannot be used here: NEAREST, BILINEAR or BICUBIC")
        _limit(size[0], size[1])
        if self.mode in ["1", "P"]: resample = NEAREST
        if resample != NEAREST and self.mode == "I;16": raise ValueError("pictures with 16 bits can only be turned with NEAREST")
        if self.mode in ["RGBA", "LA"] and resample != NEAREST:
            q = Image(self.mode, self.size, _multiply(self._px, _depth(self.mode)))
            out = [u8(0)] * (size[0] * size[1] * _depth(self.mode))
            q._affine(out, size, [float(v) for v in data], resample)
            _divide(out, _depth(self.mode))
            r = self._like(self.mode, size, out)
            if fillcolor is not None: raise ValueError("fillcolor with this filter works for pictures without alpha")
            return r
        if fillcolor is None: out = [u8(0)] * (size[0] * size[1] * _depth(self.mode))
        else: out = _fill(self._color(fillcolor), size[0] * size[1])
        self._affine(out, size, [float(v) for v in data], resample)
        return self._like(self.mode, size, out)
    def _affine(self, out: bytes, size: (int, int), a: list[float], resample: int):
        (w, h), (W, H), n, p = self.size, size, _depth(self.mode), self._px
        if resample == NEAREST and self.mode == "I;16":
            for y in range(H):
                for x in range(W):
                    u, v = a[0] * (x + 0.5) + a[1] * (y + 0.5) + a[2], a[3] * (x + 0.5) + a[4] * (y + 0.5) + a[5]
                    if u >= 0.0 and u < w and v >= 0.0 and v < h:
                        q, o = (int(v) * w + int(u)) * 2, (y * W + x) * 2
                        out[o] = p[q]
                        out[o + 1] = p[q + 1]
            return
        if resample == NEAREST:
            # in fixed point with 16 bits behind the point
            a0, a1, a3, a4 = _fixed(a[0]), _fixed(a[1]), _fixed(a[3]), _fixed(a[4])
            x0, y0 = _fixed(a[2] + a[0] * 0.5 + a[1] * 0.5), _fixed(a[5] + a[3] * 0.5 + a[4] * 0.5)
            for y in range(H):
                u, v, o = x0, y0, y * W * n
                for x in range(W):
                    i, j = u >> 16, v >> 16
                    if i >= 0 and i < w and j >= 0 and j < h:
                        q = (j * w + i) * n
                        for k in range(n): out[o + k] = p[q + k]
                    o += n
                    u += a0
                    v += a3
                x0 += a1
                y0 += a4
            return
        for y in range(H):
            for x in range(W):
                u = a[0] * (x + 0.5) + a[1] * (y + 0.5) + a[2]
                v = a[3] * (x + 0.5) + a[4] * (y + 0.5) + a[5]
                if u < 0.0 or u >= w or v < 0.0 or v >= h: continue
                fx, fy = _m.floor(u - 0.5), _m.floor(v - 0.5)
                dx, dy, i, j = u - 0.5 - fx, v - 0.5 - fy, int(fx), int(fy)
                for k in range(n):
                    if resample == BILINEAR:
                        t = self._across(i, j, k, dx, 2)
                        s = t if j + 1 >= h else self._across(i, j + 1, k, dx, 2)
                        s = t + (s - t) * dy
                    else:
                        t = self._across(i, j - 1, k, dx, 4)
                        q0, q1, q2 = self._across(i, j, k, dx, 4), self._across(i, j + 1, k, dx, 4), self._across(i, j + 2, k, dx, 4)
                        s = _cubic(t, q0, q1, q2, dy)
                    out[(y * W + x) * n + k] = u8(0 if s <= 0.0 else 255 if s >= 255.0 else int(s))
    # Between pixels of the row j (or the nearest one), at the distance d behind pixel i
    def _across(self, i: int, j: int, k: int, d: float, points: int) -> float:
        (w, h), n, p = self.size, _depth(self.mode), self._px
        row = min(max(j, 0), h - 1) * w
        a = float(p[(row + min(max(i, 0), w - 1)) * n + k])
        b = float(p[(row + min(max(i + 1, 0), w - 1)) * n + k])
        if points == 2: return a + (b - a) * d
        return _cubic(float(p[(row + min(max(i - 1, 0), w - 1)) * n + k]), a, b, float(p[(row + min(max(i + 2, 0), w - 1)) * n + k]), d)

    # ------------------------------------------------ size
    # box: the part of the picture to take, also with fractions
    def resize(self, size, resample: int = -1, box=None) -> Image:
        W, H = int(size[0]), int(size[1])
        (w, h), n = self.size, _depth(self.mode)
        kind = resample if resample >= 0 else NEAREST if self.mode in ["1", "P", "I;16"] else BICUBIC
        if kind > HAMMING: raise ValueError(f"Unknown resampling filter ({resample}). Use Image.NEAREST, LANCZOS, BILINEAR, BICUBIC, BOX or HAMMING")
        if W <= 0 or H <= 0: raise ValueError("height and width must be > 0")
        _limit(W, H)
        x0, y0, x1, y1 = 0.0, 0.0, float(w), float(h)
        if box is not None:
            x0, y0, x1, y1 = float(box[0]), float(box[1]), float(box[2]), float(box[3])
            if x0 < 0.0 or y0 < 0.0: raise ValueError("Box offset can't be negative")
            if x1 > w or y1 > h: raise ValueError("Box can't exceed original image size")
            if x1 - x0 < 0.0 or y1 - y0 < 0.0: raise ValueError("Box can't be empty")
        if (W, H) == self.size and x0 == 0.0 and y0 == 0.0 and x1 == w and y1 == h: return self.copy()
        if w == 0 or h == 0: raise ValueError("an empty picture cannot be resized")
        if self.mode in ["1", "P"]: kind = NEAREST
        if kind != NEAREST and self.mode == "I;16": raise ValueError("pictures with 16 bits can only be resized with NEAREST")
        if kind == NEAREST:
            # (Pillow adds the steps up, but not for pictures with 16 bits: that decides where a sum falls between two pixels)
            columns = _steps((x1 - x0) / W, x0, W, w, self.mode != "I;16")
            rows = _steps((y1 - y0) / H, y0, H, h, self.mode != "I;16")
            p, out = self._px, [u8(0)] * (W * H * n)
            first, end = 0, W                   # (the columns outside are at the ends)
            while first < end and columns[first] < 0: first += 1
            while end > first and columns[end - 1] < 0: end -= 1
            for y in range(H):
                if rows[y] < 0: continue
                i, o = rows[y] * w * n, y * W * n
                if y > 0 and rows[y] == rows[y - 1]:
                    for k in range(o, o + W * n): out[k] = out[k - W * n]
                elif n == 3:
                    for x in range(first, end):
                        c = i + columns[x] * 3
                        out[o + 3 * x], out[o + 3 * x + 1], out[o + 3 * x + 2] = p[c], p[c + 1], p[c + 2]
                else:
                    for x in range(first, end):
                        for k in range(n): out[o + x * n + k] = p[i + columns[x] * n + k]
            return self._like(self.mode, (W, H), out)
        alpha = self.mode in ["RGBA", "LA"]
        px = _multiply(self._px, n) if alpha else self._px
        # first along the rows, then down the columns, or the other way round when that is much less work. (Pillow decides by a rule of its own. The order can
        # change the last bit, as the numbers between are rounded.) The second step needs only a part of the rows
        columns = _weights(w, x0, x1, W, kind)
        rows = _weights(h, y0, y1, H, kind)
        top, bottom, now = 0, h, w
        turned = W > w and H < h
        if turned:
            px = _down_columns(px, w, 0, H, rows, n)
            bottom = H
        if W != w or x0 != 0.0 or x1 != W:
            if not turned and (H != h or y0 != 0.0 or y1 != H):
                top = rows.first[0]
                bottom = rows.first[H - 1] + rows.count[H - 1]
            px = _across_rows(px, w, top, bottom, W, columns, n)
            now = W
        if not turned and (H != h or y0 != 0.0 or y1 != H): px = _down_columns(px, now, top, H, rows, n)
        if alpha: _divide(px, n)
        return self._like(self.mode, (W, H), px)
    # In place: at most this size, with the same proportions
    def thumbnail(self, size, resample: int = BICUBIC):
        (w, h), a, b = self.size, float(size[0]), float(size[1])
        if a >= w and b >= h: return
        aspect = w / h
        W, H = int(_m.floor(a)), int(_m.floor(b))
        if a / b >= aspect: W = _near(b * aspect, lambda k: abs(aspect - k / b))
        else: H = _near(a / aspect, lambda k: 0.0 if k == 0 else abs(aspect - a / k))
        r = self.resize((W, H), resample if self.mode != "I;16" else NEAREST)
        self.size, self._px = r.size, r._px

    # The format follows from the end of the name (.png, .bmp) or is given: "PNG", "BMP"
    # fp: a path, or something with write(), such as an io.BytesIO
    def save(self, fp, format: str? = None, compress_level: int = 6):
        if hasattr(fp, "write"): fp.write(self.encoded(format ?? "PNG", compress_level))
        else:
            path = str(fp)
            b = self.encoded(format ?? path.split(".")[-1], compress_level)
            with open(path, "wb") as f: f.write_bytes(b)
    # The contents of such a file
    def encoded(self, format: str = "PNG", compress_level: int = 6) -> bytes:
        kind = format.upper()
        if kind == "PNG": return _png_out(self, compress_level)
        if kind == "BMP" or kind == "DIB": return _bmp_out(self)
        raise ValueError(f"unknown file extension: .{format.lower()} (this module writes png and bmp)")

class PixelAccess:
    _im: Image
    def __getitem__(self, xy: (int, int)) -> Pixel: return self._im.getpixel(xy)
    def __setitem__(self, xy: (int, int), value): self._im.putpixel(xy, value)

# ---------------------------------------------------------------- helpers

def _whole(x) -> int:
    if isinstance(x, int): return x
    else: return round(x)
def _limit(w: int, h: int):
    if w < 0 or h < 0: raise ValueError("Width and height must be >= 0")
    if h > 0 and w > MAX_IMAGE_PIXELS // h: raise ValueError(f"a picture of {w} x {h} pixels is too large (limit: {MAX_IMAGE_PIXELS} pixels)")
def _fill(color: bytes, count: int) -> bytes: return color * count
def _fixed(v: float) -> int: return int(_m.floor(v * 65536.0 + 0.5))
def _cubic(a: float, b: float, c: float, d: float, t: float) -> float: return b + t * (-a + c + t * (2.0 * (a - b) + c - d + t * (-a + b - c + d)))
# The whole number near x whose value of the function is smallest, at least 1
def _near(x: float, f) -> int:
    a, b = max(int(_m.floor(x)), 1), max(int(-_m.floor(-x)), 1)
    return a if f(a) <= f(b) else b
def _steps(step: float, start: float, n: int, size: int, sums: bool) -> list[int]:
    out: list[int] = []
    at = start + step * 0.5
    for i in range(n):
        k = int(_m.floor(at if sums else step * (i + 0.5) + start))
        out.append(k if k < size else -1)
        at += step
    return out
# Copies a rectangle; what lies outside of one of the pictures is left out
def _blit(src: bytes, ss: (int, int), sx: int, sy: int, dst: bytes, ds: (int, int), dx: int, dy: int, w: int, h: int, n: int):
    left = max(0, -sx, -dx)
    right = min(w, ss[0] - sx, ds[0] - dx)
    if right <= left: return
    y0, y1 = max(0, -sy, -dy), min(h, ss[1] - sy, ds[1] - dy)
    if y1 > y0 and right - left == ss[0] == ds[0]:
        a, b = (y0 + sy) * ss[0] * n, (y0 + dy) * ds[0] * n
        for i in range((y1 - y0) * ss[0] * n): dst[b + i] = src[a + i]
        return
    for y in range(y0, y1):
        a, b, m = ((y + sy) * ss[0] + sx + left) * n, ((y + dy) * ds[0] + dx + left) * n, (right - left) * n
        for i in range(m): dst[b + i] = src[a + i]
# Colours times alpha and back, as resizing must not mix the colours of clear pixels into the others
def _multiply(p: bytes, n: int) -> bytes:
    out = p[:]
    if n == 4:
        for i in range(len(p) // 4):
            a = i32(p[4 * i + 3])
            for k in range(3): out[4 * i + k] = _share(i32(p[4 * i + k]) *% a)
    else:
        for i in range(len(p) // 2): out[2 * i] = _share(i32(p[2 * i]) *% i32(p[2 * i + 1]))
    return out
@inline
def _share(a: i32) -> u8:
    t = a +% 128
    return u8((t >> 8) +% t >> 8 & 255)
def _divide(p: bytes, n: int):
    for i in range(0, len(p), n):
        a = int(p[i + n - 1])
        if a != 0 and a != 255:
            for k in range(i, i + n - 1): p[k] = u8(min(255 * int(p[k]) // a, 255))
def _two_colors(p: bytes, w: int, h: int, dither: bool) -> bytes:
    if not dither: return [255 if v >= 128 else 0 for v in p]
    out = [u8(0)] * len(p)
    errors = [0] * (w + 1)      # Floyd and Steinberg: the error goes to four neighbours
    for y in range(h):
        l, l0, l1 = 0, 0, 0
        for x in range(w):
            e = l + errors[x + 1]
            l = _clip(int(p[y * w + x]) + (e // 16 if e >= 0 else -(-e // 16)))
            out[y * w + x] = 255 if l > 128 else 0
            l -= 255 if l > 128 else 0
            l2, d = l, l + l
            l += d
            errors[x] = l + l0
            l += d
            l0 = l + l1
            l1 = l2
            l += d
        errors[w] = l0
    return out
# Pixels with fewer than 8 bits: several in a byte, the first in the highest bits; every row begins a new byte
def _pack_bits(p: bytes, w: int, h: int, depth: int) -> bytes:
    line = (w * depth + 7) // 8
    out = [u8(0)] * (line * h)
    for y in range(h):
        for x in range(w):
            v = int(p[y * w + x])
            if depth == 1 and v > 1: v = 1
            i = y * line + x * depth // 8
            out[i] = u8(int(out[i]) | v << 8 - depth - x * depth % 8)
    return out

# ---------------------------------------------------------------- resizing: weights in fixed point, 22 bits behind the point

class _Weights:
    first: list[int]            # for each new pixel: the first old one that counts, how many, and their weights
    count: list[int]
    k: list[i32]
    most: int
def _filter(kind: int, x: float) -> float:
    if x < 0.0: x = -x
    if kind == BILINEAR: return 1.0 - x if x < 1.0 else 0.0
    if kind == BICUBIC: return ((-0.5 + 2.0) * x - (-0.5 + 3.0)) * x * x + 1.0 if x < 1.0 else (((x - 5.0) * x + 8.0) * x - 4.0) * -0.5 if x < 2.0 else 0.0
    if kind == HAMMING: return 1.0 if x == 0.0 else 0.0 if x >= 1.0 else _m.sin(x * 3.141592653589793) / (x * 3.141592653589793) * (0.54 + 0.46 * _m.cos(x * 3.141592653589793))
    return _sinc(x) * _sinc(x / 3.0) if x < 3.0 else 0.0
def _sinc(x: float) -> float: return 1.0 if x == 0.0 else _m.sin(x * 3.141592653589793) / (x * 3.141592653589793)
def _weights(size: int, from_: float, to: float, new: int, kind: int) -> _Weights:
    scale = (to - from_) / new
    wide = max(scale, 1.0)
    reach = (0.5 if kind == BOX else 2.0 if kind == BICUBIC else 3.0 if kind == LANCZOS else 1.0) * wide
    most = int(-_m.floor(-reach)) * 2 + 1
    r = _Weights([], [], [i32(0)] * (new * most), most)
    f = [0.0] * most
    for x in range(new):
        center = from_ + (x + 0.5) * scale
        a = max(int(center - reach + 0.5), 0)
        n = min(int(center + reach + 0.5), size) - a
        total = 0.0
        for i in range(n):
            t = (i + a - center + 0.5) * (1.0 / wide)
            f[i] = (1.0 if t > -0.5 and t <= 0.5 else 0.0) if kind == BOX else _filter(kind, t)
            total += f[i]
        for i in range(n):
            v = (f[i] / total if total != 0.0 else f[i]) * 4194304.0
            r.k[x * most + i] = i32(int(v - 0.5) if v < 0.0 else int(v + 0.5))
        r.first.append(a)
        r.count.append(n)
    return r
def _across_rows(p: bytes, w: int, top: int, bottom: int, W: int, t: _Weights, n: int) -> bytes:
    out = [u8(0)] * ((bottom - top) * W * n)
    # (32 bits are enough: the weights of a pixel have 22 bits behind the point, and their sum is hardly more than 1)
    for y in range(bottom - top): _pixels.across(p, (y + top) * w * n, t.first, t.count, t.k, t.most, W, n, out, y * W * n)
    return out
def _down_columns(p: bytes, w: int, top: int, H: int, t: _Weights, n: int) -> bytes:
    line = w * n
    out = [u8(0)] * (line * H)
    sums = [i32(0)] * line
    for y in range(H): _pixels.down(p, (t.first[y] - top) * line, line, t.k, y * t.most, t.count[y], sums, out, y * line)
    return out

# ---------------------------------------------------------------- the functions of the module

# color: a number, a tuple, a name or "#rrggbb"
def new(mode: str, size: (int, int), color=0) -> Image:
    _limit(size[0], size[1])
    im = Image(mode, (size[0], size[1]), [])
    if mode == "P" and not isinstance(color, int): im.palette = []
    im._px = _fill(im._color(color), size[0] * size[1])
    return im
def frombytes(mode: str, size: (int, int), data: bytes) -> Image:
    (w, h), n = size, _depth(mode)
    _limit(w, h)
    want = (w + 7) // 8 * h if mode == "1" else w * h * n
    if len(data) < want: raise ValueError("not enough image data")
    if len(data) > want: raise ValueError("cannot decode image data")
    if mode == "1": return Image("1", size, [255 if data[y * ((w + 7) // 8) + (x >> 3)] >> (7 - (x & 7)) & 1 else 0 for y in range(h) for x in range(w)])
    return Image(mode, size, data[:])
def frombuffer(mode: str, size: (int, int), data: bytes) -> Image: return frombytes(mode, size, data)
# From a numpy array of uint8 with the shape (height, width) or (height, width, 3 or 4)
def fromarray(a) -> Image:
    b = a.ravel().tolist()
    if len(a.shape) == 2: return frombytes("L", (a.shape[1], a.shape[0]), [u8(v) for v in b])
    n = a.shape[len(a.shape) - 1]
    if n < 2 or n > 4: raise TypeError(f"Cannot handle this data type: {n} channels")
    return frombytes("LA" if n == 2 else "RGB" if n == 3 else "RGBA", (a.shape[1], a.shape[0]), [u8(v) for v in b])
def merge(mode: str, bands: list[Image]) -> Image:
    n = _depth(mode)
    if len(bands) != n or mode == "I;16": raise ValueError("wrong number of bands")
    out = [u8(0)] * (bands[0].width * bands[0].height * n)
    for k, b in enumerate(bands):
        if b._px is not None and _depth(b.mode) != 1: raise ValueError("mode mismatch")
        if b.size != bands[0].size: raise ValueError("size mismatch")
        out[k::n] = b._px
    return Image(mode, bands[0].size, out)
def _pair(a: Image, b: Image):
    if a.mode != b.mode or a.size != b.size: raise ValueError("images do not match")
# im1 * (1 - alpha) + im2 * alpha
def blend(im1: Image, im2: Image, alpha: float) -> Image:
    _pair(im1, im2)
    out, f = im1._px[:], f32(alpha)
    for i in range(len(out)):
        a, b = f32(im1._px[i]), f32(im2._px[i])
        v = a + f * (b - a)
        out[i] = u8(0 if v <= 0 else 255 if v >= 255 else int(v))
    return Image(im1.mode, im1.size, out)
# im1 where the mask is 255, im2 where it is 0
def composite(im1: Image, im2: Image, mask: Image) -> Image:
    r = im2.copy()
    r.paste(im1, None, mask)
    return r
# im2 over im1, both RGBA
def alpha_composite(im1: Image, im2: Image) -> Image:
    _pair(im1, im2)
    if im1.mode != "RGBA": raise ValueError("image has wrong mode")
    out, d, s = im1._px[:], im1._px, im2._px
    for i in range(0, len(out), 4):
        a = int(s[i + 3])
        if a == 0: continue
        whole = a * 255 + int(d[i + 3]) * (255 - a)
        c1 = a * 255 * 255 * 128 // whole
        c2 = 255 * 128 - c1
        for k in range(i, i + 3):
            t = int(s[k]) * c1 + int(d[k]) * c2 + (128 << 7)
            out[k] = u8((t >> 8) + t >> 8 >> 7)
        out[i + 3] = u8((whole + 128 >> 8) + whole + 128 >> 8)
    return Image("RGBA", im1.size, out)

# From a path, from the contents of a file as bytes, or from something with read(), such as an io.BytesIO
def open_image(fp) -> Image:
    b: bytes = []
    name = "these bytes"
    if isinstance(fp, list): b = fp
    elif hasattr(fp, "read"): b = fp.read()
    else:
        name = repr(str(fp))
        with open(str(fp), "rb") as f: b = f.read_bytes(-1)
    if b[:8] == b"\x89PNG\r\n\x1a\n": return _png_in(b)
    if b[:2] == b"BM": return _bmp_in(b)
    raise UnidentifiedImageError(f"cannot identify image file {name} (this module reads png and bmp)")

# ---------------------------------------------------------------- PNG

_SIGNATURE: tuple[int, ...] = (137, 80, 78, 71, 13, 10, 26, 10)
def _be32(b: bytes, i: int) -> int: return int(b[i]) << 24 | int(b[i + 1]) << 16 | int(b[i + 2]) << 8 | int(b[i + 3])
def _put32(b: bytes, v: int): b.extend([u8(v >> 24 & 255), u8(v >> 16 & 255), u8(v >> 8 & 255), u8(v & 255)])
def _paeth(a: int, b: int, c: int) -> int:
    x, y = b - c, a - c
    p, q, r = abs(x), abs(y), abs(x + y)
    return a if p <= q and p <= r else b if q <= r else c

# The same in 32 bits and without branches
@inline
def _paeth8(a: i32, b: i32, c: i32) -> u8:
    x, y = b -% c, a -% c
    p, q, r = max(x, -x), max(y, -y), max(x +% y, -(x +% y))
    v = a if p <= q and p <= r else b if q <= r else c
    return u8(v & 255)

# Takes back the filters of the rows b[at:]; every row has its filter in front. Returns the rows without them
def _unfilter(b: bytes, at: int, line: int, h: int, n: int) -> bytes:
    out = [u8(0)] * (line * h)
    for y in range(h):
        s, o = at + y * (line + 1) + 1, y * line
        kind, up = b[s - 1], o - line
        if kind == 0 or kind == 2 and y == 0:
            for i in range(line): out[o + i] = b[s + i]
        elif kind == 1 or kind == 4 and y == 0:
            for i in range(min(n, line)): out[o + i] = b[s + i]
            for i in range(n, line): out[o + i] = b[s + i] +% out[o + i - n]
        elif kind == 2:
            for i in range(line): out[o + i] = b[s + i] +% out[up + i]
        elif kind == 3:
            for i in range(line):
                l = int(out[o + i - n]) if i >= n else 0
                u = int(out[up + i]) if y > 0 else 0
                out[o + i] = b[s + i] +% u8(l + u >> 1)
        elif kind == 4:
            for i in range(min(n, line)): out[o + i] = b[s + i] +% out[up + i]
            for i in range(n, line): out[o + i] = b[s + i] +% u8(_paeth(int(out[o + i - n]), int(out[up + i]), int(out[up + i - n])))
        else: raise OSError("broken PNG file (unknown row filter)")
    return out
def _png_in(b: bytes) -> Image:
    at, end = 8, len(b)
    w, h, depth, color, laced = 0, 0, 0, -1, 0
    data: bytes = []
    palette: bytes = []
    clear: bytes = []
    info: dict[str, str] = {}
    while True:
        if at + 12 > end: raise OSError("image file is truncated")
        n = _be32(b, at)
        if n > end - at - 12: raise OSError("image file is truncated")
        name = "".join([chr(int(c)) for c in b[at + 4:at + 8]])
        if zlib.crc32(b[at + 4:at + 8 + n]) != _be32(b, at + 8 + n): raise OSError(f"broken PNG file (bad header checksum in {name!r})")
        c = at + 8
        at += n + 12
        if color < 0 and name != "IHDR": raise OSError("broken PNG file (no header)")
        if name == "IHDR":
            if n != 13: raise OSError("broken PNG file (bad header)")
            w, h, depth, color, laced = _be32(b, c), _be32(b, c + 4), int(b[c + 8]), int(b[c + 9]), int(b[c + 12])
            good = [1, 2, 4, 8, 16] if color == 0 else [1, 2, 4, 8] if color == 3 else [8, 16]
            if color not in [0, 2, 3, 4, 6] or depth not in good or b[c + 10] != 0 or b[c + 11] != 0 or laced > 1 or w == 0 or h == 0: raise OSError("broken PNG file (bad header)")
            _limit(w, h)
        elif name == "PLTE": palette = b[c:c + min(n // 3 * 3, 768)]
        elif name == "tRNS": clear = b[c:c + n]
        elif name == "IDAT": data.extend(b[c:c + n])
        elif name == "tEXt":
            k = c
            while k < c + n and b[k] != 0: k += 1
            info["".join([chr(int(v)) for v in b[c:k]])] = "".join([chr(int(v)) for v in b[k + 1:c + n]])
        elif name == "IEND": break
        elif name[0].isupper(): raise OSError(f"broken PNG file (unknown chunk {name!r})")
    channels = 1 if color in [0, 3] else 2 if color == 4 else 3 if color == 2 else 4
    # the rows of the picture, or of seven pictures one after the other
    passes = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] if laced == 1 else [(0, 0, 1, 1)]
    size = 0
    for x0, y0, dx, dy in passes:
        pw, ph = (w - x0 + dx - 1) // dx, (h - y0 + dy - 1) // dy
        if pw > 0 and ph > 0: size += ph * ((pw * channels * depth + 7) // 8 + 1)
    try: raw = zlib.decompressobj().decompress(data, size)
    except zlib.error as e: raise OSError(f"broken PNG file ({e})")
    if len(raw) < size: raise OSError("image file is truncated")
    each = channels * depth // 8
    out: bytes = []
    if laced == 0 and depth >= 8: out = _unfilter(raw, 0, w * each, h, each)
    else:
        one = max(each, 1)
        out = [u8(0)] * (w * h * one)
        k = 0
        scale = 255 // ((1 << min(depth, 8)) - 1) if color == 0 else 1
        for x0, y0, dx, dy in passes:
            pw, ph = (w - x0 + dx - 1) // dx, (h - y0 + dy - 1) // dy
            if pw <= 0 or ph <= 0: continue
            line = (pw * channels * depth + 7) // 8
            part = _unfilter(raw, k, line, ph, one)
            k += ph * (line + 1)
            for y in range(ph):
                for x in range(pw):
                    o = ((y0 + y * dy) * w + x0 + x * dx) * one
                    if depth < 8: out[o] = u8((int(part[y * line + x * depth // 8]) >> 8 - depth - x * depth % 8 & (1 << depth) - 1) * scale)
                    else:
                        for i in range(one): out[o + i] = part[y * line + x * one + i]
    mode = ["1" if depth == 1 else "I;16" if depth == 16 else "L", "", "RGB", "P", "LA", "", "RGBA"][color]
    if depth == 16:
        if color == 0:
            for i in range(0, len(out), 2): out[i], out[i + 1] = out[i + 1], out[i]
        else: out = out[::2]
        if color == 4: return _with(Image("LA", (w, h), out).convert("RGBA"), info)         # as in Pillow
    im = _with(Image(mode, (w, h), out), info)
    if color == 3:
        if not palette: raise OSError("broken PNG file (no palette)")
        im.palette = palette
        im._clear = clear
    elif len(clear) >= 2 * channels and channels != 2 and channels != 4:
        # one colour that is clear, two bytes for each number
        im._clear = [u8(clear[2 * i + 1] if depth == 8 else clear[2 * i] if depth == 16 else int(clear[2 * i + 1]) * (255 // ((1 << depth) - 1)) & 255) for i in range(channels)]
    return im

def _with(im: Image, info: dict[str, str]) -> Image:
    im.format = "PNG"
    im.info = info
    return im
def _chunk(out: bytes, name: str, data: bytes):
    _put32(out, len(data))
    body = name.encode() + data
    out.extend(body)
    _put32(out, zlib.crc32(body))
def _png_out(im: Image, level: int) -> bytes:
    (w, h), n = im.size, _depth(im.mode)
    if w == 0 or h == 0: raise ValueError("an empty picture cannot be saved")
    kind = {"1": 0, "L": 0, "I;16": 0, "RGB": 2, "P": 3, "LA": 4, "RGBA": 6}[im.mode]
    p = im.tobytes()
    if im.mode == "I;16":
        for i in range(0, len(p), 2): p[i], p[i + 1] = p[i + 1], p[i]
    line = len(p) // h
    raw = [u8(0)] * ((line + 1) * h)
    if im.mode == "1" or im.mode == "P" or level == 0:
        for y in range(h):
            for i in range(line): raw[y * (line + 1) + 1 + i] = p[y * line + i]
    else: _filter_rows(p, raw, line, h, n)
    out: bytes = [u8(v) for v in _SIGNATURE]
    head: bytes = []
    _put32(head, w)
    _put32(head, h)
    head.extend([1 if im.mode == "1" else 16 if im.mode == "I;16" else 8, u8(kind), 0, 0, 0])
    _chunk(out, "IHDR", head)
    if im.mode == "P":
        _chunk(out, "PLTE", im.palette if im.palette else [0, 0, 0])
        if im._clear: _chunk(out, "tRNS", im._clear)
    elif im._clear and im.mode in ["L", "RGB"]:
        two: bytes = []
        for v in im._clear: two.extend([0, v])
        _chunk(out, "tRNS", two)
    for k, v in im.info.items(): _chunk(out, "tEXt", [u8(min(ord(c), 255)) for c in k] + [u8(0)] + [u8(min(ord(c), 255)) for c in v])
    _chunk(out, "IDAT", zlib.compress(raw, level))
    _chunk(out, "IEND", [])
    return out
# For every row the filter whose results have the smallest sum (as signed numbers), as the PNG standard recommends. The one that takes the average of two
# neighbours is left out: it often wins by this rule, but the files become larger
def _filter_rows(p: bytes, raw: bytes, line: int, h: int, n: int):
    zero = [u8(0)] * (line + n)
    rows = [[u8(0)] * line for _ in range(4)]
    kinds = [0, 1, 2, 4]
    old = zero[:]               # the row above and this one, with n zeros in front
    now = zero[:]
    for y in range(h):
        for i in range(line): now[n + i] = p[y * line + i]
        r1, r2, r4 = rows[1], rows[2], rows[3]
        for i in range(line): r1[i] = now[n + i] -% now[i]
        for i in range(line): r2[i] = now[n + i] -% old[n + i]
        for i in range(line): r4[i] = now[n + i] -% _paeth8(i32(now[i]), i32(old[n + i]), i32(old[i]))
        for i in range(line): rows[0][i] = now[n + i]
        best, least = 0, 1 << 60
        for k in range(4):
            r, total = rows[k], i32(0)
            for i in range(line): total = total +% i32(min(r[i], u8(0) -% r[i]))
            if int(total) < least: best, least = k, int(total)
        o, r = y * (line + 1), rows[best]
        raw[o] = u8(kinds[best])
        for i in range(line): raw[o + 1 + i] = r[i]
        old, now = now, old

# ---------------------------------------------------------------- BMP

def _bmp_in(b: bytes) -> Image:
    if len(b) < 26: raise OSError("Truncated File Read")
    start, head = int(bits.u32_at(b, 10)), int(bits.u32_at(b, 14))
    if head == 12: w, h, depth, packed, colors, each = int(bits.u16_at(b, 18)), int(bits.u16_at(b, 20)), int(bits.u16_at(b, 24)), 0, 0, 3
    elif head >= 40 and len(b) >= 54:
        w, h, depth, packed, colors, each = bits.i32_at(b, 18), bits.i32_at(b, 22), int(bits.u16_at(b, 28)), int(bits.u32_at(b, 30)), int(bits.u32_at(b, 46)), 4
    else: raise OSError(f"Unsupported BMP header type ({head})")
    down = h < 0
    h = abs(h)
    if w <= 0 or h == 0 or depth not in [1, 4, 8, 16, 24, 32]: raise OSError(f"Unsupported BMP pixel depth ({depth})")
    if packed not in [0, 1, 2, 3] or packed == 1 and depth != 8 or packed == 2 and depth != 4: raise OSError(f"Unsupported BMP compression ({packed})")
    _limit(w, h)
    palette: bytes = []
    at = 14 + head
    # where the bits of red, green, blue and alpha are
    masks = [0xFF0000, 0xFF00, 0xFF, 0] if depth == 32 else [0x7C00, 0x3E0, 0x1F, 0]
    if packed == 3:
        if len(b) < at + 12: raise OSError("Truncated File Read")
        masks = [int(bits.u32_at(b, 54)), int(bits.u32_at(b, 58)), int(bits.u32_at(b, 62)), int(bits.u32_at(b, 66)) if head >= 56 and len(b) >= 70 else 0]
        if head == 40: at += 12
    if depth <= 8:
        n = colors if 0 < colors <= 256 else 1 << depth
        if at + n * each > len(b): raise OSError("Truncated File Read")
        for i in range(n): palette.extend([b[at + i * each + 2], b[at + i * each + 1], b[at + i * each]])
    line = (w * depth + 31) // 32 * 4
    if packed in [0, 3] and start + line * (h - 1) + (w * depth + 7) // 8 > len(b): raise OSError("image file is truncated")
    if packed in [1, 2]: cells = _run_length(b, start, w, h, depth)
    else: cells = []
    n = 1 if depth <= 8 else 4 if masks[3] != 0 else 3
    out = [u8(0)] * (w * h * n)
    shift = [bits.lowest(u64(m)) if m != 0 else 0 for m in masks]
    most = [m >> s for m, s in zip(masks, shift)]
    for y in range(h):
        s = start + (y if down else h - 1 - y) * line
        for x in range(w):
            o = (y * w + x) * n
            if packed in [1, 2]: out[o] = cells[(h - 1 - y) * w + x]
            elif depth <= 8: out[o] = u8(int(b[s + x * depth // 8]) >> 8 - depth - x * depth % 8 & (1 << depth) - 1)
            elif depth == 24:
                out[o] = b[s + 3 * x + 2]
                out[o + 1] = b[s + 3 * x + 1]
                out[o + 2] = b[s + 3 * x]
            else:
                v = int(bits.u16_at(b, s + 2 * x)) if depth == 16 else int(bits.u32_at(b, s + 4 * x))
                for k in range(n): out[o + k] = u8((v & masks[k]) >> shift[k]) if most[k] == 255 else u8((v >> shift[k] & most[k]) * 255 // max(most[k], 1))
    im = Image("P" if n == 1 else "RGB" if n == 3 else "RGBA", (w, h), out)
    im.format = "BMP"
    if n == 1:
        im.palette = palette
        # palettes of grays need none
        if all([palette[3 * i + k] == (i if depth == 8 else i * 255) for i in range(len(palette) // 3) for k in range(3)]) and (depth == 1 or len(palette) == 768):
            im.mode = "1" if depth == 1 else "L"
            im.palette = []
            if depth == 1:
                for i in range(len(out)): out[i] = u8(int(out[i]) * 255)
    return im
# The compressed kinds: (count, value) or 0 and a command. The result has the lowest row first
def _run_length(b: bytes, at: int, w: int, h: int, depth: int) -> bytes:
    out = [u8(0)] * (w * h)
    x, y = 0, 0
    while y < h:
        if at + 2 > len(b): raise OSError("image file is truncated")
        n, v = int(b[at]), int(b[at + 1])
        at += 2
        if n > 0:
            for i in range(n):
                if x < w: out[y * w + x] = u8(v if depth == 8 else v >> 4 if i % 2 == 0 else v & 15)
                x += 1
        elif v == 0: x, y = 0, y + 1
        elif v == 1: break
        elif v == 2:
            if at + 2 > len(b): raise OSError("image file is truncated")
            x += int(b[at])
            y += int(b[at + 1])
            at += 2
        else:
            size = v if depth == 8 else (v + 1) // 2
            if at + size > len(b): raise OSError("image file is truncated")
            for i in range(v):
                c = int(b[at + (i if depth == 8 else i // 2)])
                if x < w: out[y * w + x] = u8(c if depth == 8 else c >> 4 if i % 2 == 0 else c & 15)
                x += 1
            at += size + size % 2
    return out
def _bmp_out(im: Image) -> bytes:
    if im.mode not in ["1", "L", "P", "RGB", "RGBA"]: raise OSError(f"cannot write mode {im.mode} as BMP")
    (w, h), n, p = im.size, _depth(im.mode), im.tobytes()
    depth = 1 if im.mode == "1" else 8 * n
    row, line, colors = (w * depth + 7) // 8, (w * depth + 31) // 32 * 4, 2 if depth == 1 else 256 if depth == 8 else 0
    out: bytes = [66, 77]
    start = 54 + 4 * colors
    for v in [start + line * h, 0, start, 40, w, h]: bits.append_u32(out, u32(v))
    bits.append_u16(out, 1)
    bits.append_u16(out, u16(depth))
    for v in [0, line * h, 3780, 3780, colors, colors]: bits.append_u32(out, u32(v))
    for i in range(colors):
        if im.mode == "P": c = [im.palette[3 * i + k] if 3 * i + k < len(im.palette) else u8(0) for k in range(3)]
        else: c = [u8(i if depth == 8 else i * 255)] * 3
        out.extend([c[2], c[1], c[0], 0])
    body = [u8(0)] * (line * h)
    for y in range(h):
        s, o = (h - 1 - y) * row, y * line
        for i in range(row): body[o + i] = p[s + i]
        if n >= 3:
            for i in range(o, o + w * n, n): body[i], body[i + 2] = body[i + 2], body[i]
    out.extend(body)
    return out
