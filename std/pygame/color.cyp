# pygame.Color: a colour as four numbers from 0 to 255.
#
#     c = Color("orange")                       # also Color(255, 165, 0), Color(255, 165, 0, 128), Color("#FFA500"), Color((255, 165, 0))
#     c.r, c.a, c.hsla, c.lerp("white", 0.5)
#
# Where pygame wants a colour, a name, a tuple of 3 or 4 numbers or a number (0xRRGGBB) will do, too. In Cypra a Color is a value: `a = b` copies it.

# The names of X11 without the numbered ones (red1, gray50 ...)
THECOLORS: dict[str, int] = {
    "aliceblue": 0xF0F8FF, "antiquewhite": 0xFAEBD7, "aqua": 0x00FFFF, "aquamarine": 0x7FFFD4, "azure": 0xF0FFFF, "beige": 0xF5F5DC,
    "bisque": 0xFFE4C4, "black": 0x000000, "blanchedalmond": 0xFFEBCD, "blue": 0x0000FF, "blueviolet": 0x8A2BE2, "brown": 0xA52A2A,
    "burlywood": 0xDEB887, "cadetblue": 0x5F9EA0, "chartreuse": 0x7FFF00, "chocolate": 0xD2691E, "coral": 0xFF7F50, "cornflowerblue": 0x6495ED,
    "cornsilk": 0xFFF8DC, "crimson": 0xDC143C, "cyan": 0x00FFFF, "darkblue": 0x00008B, "darkcyan": 0x008B8B, "darkgoldenrod": 0xB8860B,
    "darkgray": 0xA9A9A9, "darkgreen": 0x006400, "darkgrey": 0xA9A9A9, "darkkhaki": 0xBDB76B, "darkmagenta": 0x8B008B, "darkolivegreen": 0x556B2F,
    "darkorange": 0xFF8C00, "darkorchid": 0x9932CC, "darkred": 0x8B0000, "darksalmon": 0xE9967A, "darkseagreen": 0x8FBC8F, "darkslateblue": 0x483D8B,
    "darkslategray": 0x2F4F4F, "darkslategrey": 0x2F4F4F, "darkturquoise": 0x00CED1, "darkviolet": 0x9400D3, "deeppink": 0xFF1493,
    "deepskyblue": 0x00BFFF, "dimgray": 0x696969, "dimgrey": 0x696969, "dodgerblue": 0x1E90FF, "firebrick": 0xB22222, "floralwhite": 0xFFFAF0,
    "forestgreen": 0x228B22, "fuchsia": 0xFF00FF, "gainsboro": 0xDCDCDC, "ghostwhite": 0xF8F8FF, "gold": 0xFFD700, "goldenrod": 0xDAA520,
    "gray": 0xBEBEBE, "green": 0x00FF00, "greenyellow": 0xADFF2F, "grey": 0xBEBEBE, "honeydew": 0xF0FFF0, "hotpink": 0xFF69B4, "indianred": 0xCD5C5C,
    "indigo": 0x4B0082, "ivory": 0xFFFFF0, "khaki": 0xF0E68C, "lavender": 0xE6E6FA, "lavenderblush": 0xFFF0F5, "lawngreen": 0x7CFC00,
    "lemonchiffon": 0xFFFACD, "lightblue": 0xADD8E6, "lightcoral": 0xF08080, "lightcyan": 0xE0FFFF, "lightgoldenrodyellow": 0xFAFAD2,
    "lightgray": 0xD3D3D3, "lightgreen": 0x90EE90, "lightgrey": 0xD3D3D3, "lightpink": 0xFFB6C1, "lightsalmon": 0xFFA07A, "lightseagreen": 0x20B2AA,
    "lightskyblue": 0x87CEFA, "lightslategray": 0x778899, "lightslategrey": 0x778899, "lightsteelblue": 0xB0C4DE, "lightyellow": 0xFFFFE0,
    "lime": 0x00FF00, "limegreen": 0x32CD32, "linen": 0xFAF0E6, "magenta": 0xFF00FF, "maroon": 0xB03060, "mediumaquamarine": 0x66CDAA,
    "mediumblue": 0x0000CD, "mediumorchid": 0xBA55D3, "mediumpurple": 0x9370DB, "mediumseagreen": 0x3CB371, "mediumslateblue": 0x7B68EE,
    "mediumspringgreen": 0x00FA9A, "mediumturquoise": 0x48D1CC, "mediumvioletred": 0xC71585, "midnightblue": 0x191970, "mintcream": 0xF5FFFA,
    "mistyrose": 0xFFE4E1, "moccasin": 0xFFE4B5, "navajowhite": 0xFFDEAD, "navy": 0x000080, "navyblue": 0x000080, "oldlace": 0xFDF5E6,
    "olive": 0x808000, "olivedrab": 0x6B8E23, "orange": 0xFFA500, "orangered": 0xFF4500, "orchid": 0xDA70D6, "palegoldenrod": 0xEEE8AA,
    "palegreen": 0x98FB98, "paleturquoise": 0xAFEEEE, "palevioletred": 0xDB7093, "papayawhip": 0xFFEFD5, "peachpuff": 0xFFDAB9, "peru": 0xCD853F,
    "pink": 0xFFC0CB, "plum": 0xDDA0DD, "powderblue": 0xB0E0E6, "purple": 0xA020F0, "red": 0xFF0000, "rosybrown": 0xBC8F8F, "royalblue": 0x4169E1,
    "saddlebrown": 0x8B4513, "salmon": 0xFA8072, "sandybrown": 0xF4A460, "seagreen": 0x2E8B57, "seashell": 0xFFF5EE, "sienna": 0xA0522D,
    "silver": 0xC0C0C0, "skyblue": 0x87CEEB, "slateblue": 0x6A5ACD, "slategray": 0x708090, "slategrey": 0x708090, "snow": 0xFFFAFA,
    "springgreen": 0x00FF7F, "steelblue": 0x4682B4, "tan": 0xD2B48C, "teal": 0x008080, "thistle": 0xD8BFD8, "tomato": 0xFF6347, "turquoise": 0x40E0D0,
    "violet": 0xEE82EE, "wheat": 0xF5DEB3, "white": 0xFFFFFF, "whitesmoke": 0xF5F5F5, "yellow": 0xFFFF00, "yellowgreen": 0x9ACD32 }

def _bad(what: str) -> Never: raise ValueError(f"invalid color argument: {what}")
# A name, "#RGB", "#RRGGBB", "#RRGGBBAA" or "0xRRGGBB" as 0xAARRGGBB
def _named(name: str) -> u32:
    v = THECOLORS.get(name.lower().replace(" ", ""))
    if v is not None: return u32(v | 0xFF000000)
    h = name[1:] if name.startswith("#") else name[2:] if name.startswith("0x") else ""
    if len(h) == 3 or len(h) == 4: h = "".join([ch + ch for ch in h])
    if len(h) not in (6, 8) or any(ch not in "0123456789abcdefABCDEF" for ch in h): _bad(f"{name!r} is no name of a colour")
    n = int(h, 16)
    return u32(n | 0xFF000000 if len(h) == 6 else n >> 8 | (n & 255) << 24)

# Anything that stands for a colour as 0xAARRGGBB, the form in which surfaces keep their pixels
def argb(c) -> u32:
    if isinstance(c, Color): return c._v
    elif isinstance(c, str): return _named(c)
    elif isinstance(c, int):
        if c < 0 or c > 0xFFFFFFFF: _bad(str(c))
        return u32(c if c > 0xFFFFFF else c | 0xFF000000)
    elif isinstance(c, u32): return c
    else:
        v = n = 0
        for x in c:
            k = int(x)
            if k < 0 or k > 255: _bad(f"{k} is not between 0 and 255")
            v = v << 8 | k
            n += 1
        if n == 3: return u32(v | 0xFF000000)
        if n != 4: _bad(f"{n} numbers")
        return u32(v >> 8 | (v & 255) << 24)

@inline
def pack(r: int, g: int, b: int, a: int = 255) -> u32: return u32(a << 24 | r << 16 | g << 8 | b)
def _byte(v: float) -> int: return min(max(int(v + 0.5), 0), 255)

struct Color:
    _v: u32                         # 0xAARRGGBB
    def __init__(self, r, g=None, b=None, a: int = 255):
        if g is None: self._v = argb(r)
        else: self._v = argb((r, g, b, a))
    def __repr__(self) -> str: return f"Color({self.r}, {self.g}, {self.b}, {self.a})"
    def __iter__(self) -> Iterator[int]:
        yield self.r
        yield self.g
        yield self.b
        yield self.a
    def __len__(self) -> int: return 4
    def __getitem__(self, i: int) -> int: return [self.r, self.g, self.b, self.a][i]
    def __setitem__(self, i: int, v: int):
        k = i + 4 if i < 0 else i
        if k == 0: self.r = v
        elif k == 1: self.g = v
        elif k == 2: self.b = v
        elif k == 3: self.a = v
        else: raise IndexError("invalid index")
    def __eq__(self, o) -> bool: return self._v == argb(o)
    def __hash__(self) -> int: return int(self._v)
    def __int__(self) -> int: return (int(self._v) & 0xFFFFFF) << 8 | self.a
    # Channel by channel, kept between 0 and 255
    def __add__(self, o: Color) -> Color: return Color(min(self.r + o.r, 255), min(self.g + o.g, 255), min(self.b + o.b, 255), min(self.a + o.a, 255))
    def __sub__(self, o: Color) -> Color: return Color(max(self.r - o.r, 0), max(self.g - o.g, 0), max(self.b - o.b, 0), max(self.a - o.a, 0))
    def __mul__(self, o: Color) -> Color: return Color(min(self.r * o.r, 255), min(self.g * o.g, 255), min(self.b * o.b, 255), min(self.a * o.a, 255))
    def __invert__(self) -> Color: return Color(255 - self.r, 255 - self.g, 255 - self.b, 255 - self.a)
    @property
    def r(self) -> int: return int(self._v >> 16) & 255
    @r.setter
    def r(self, v: int):
        if v < 0 or v > 255: raise ValueError("color exceeds allowed range")
        self._v = self._v & 0xFF00FFFF | u32(v << 16)
    @property
    def g(self) -> int: return int(self._v >> 8) & 255
    @g.setter
    def g(self, v: int):
        if v < 0 or v > 255: raise ValueError("color exceeds allowed range")
        self._v = self._v & 0xFFFF00FF | u32(v << 8)
    @property
    def b(self) -> int: return int(self._v) & 255
    @b.setter
    def b(self, v: int):
        if v < 0 or v > 255: raise ValueError("color exceeds allowed range")
        self._v = self._v & 0xFFFFFF00 | u32(v)
    @property
    def a(self) -> int: return int(self._v >> 24) & 255
    @a.setter
    def a(self, v: int):
        if v < 0 or v > 255: raise ValueError("color exceeds allowed range")
        self._v = self._v & 0x00FFFFFF | u32(v << 24)
    @property
    def rgb(self) -> (int, int, int): return (self.r, self.g, self.b)
    @property
    def rgba(self) -> (int, int, int, int): return (self.r, self.g, self.b, self.a)
    def update(self, r, g=None, b=None, a: int = 255): self._v = Color(r, g, b, a)._v
    # 0.0 to 1.0 for each channel, as shaders want it
    def normalize(self) -> (float, float, float, float): return (self.r / 255, self.g / 255, self.b / 255, self.a / 255)
    # From this colour (0.0) to the other one (1.0)
    def lerp(self, color, amount: float) -> Color:
        o = Color(color)
        if amount < 0 or amount > 1: raise ValueError("Argument 2 must be in range [0, 1]")
        f = lambda a, b: round(a + (b - a) * amount)
        return Color(f(self.r, o.r), f(self.g, o.g), f(self.b, o.b), f(self.a, o.a))
    def grayscale(self) -> Color:
        y = _byte(0.299 * self.r + 0.587 * self.g + 0.114 * self.b)
        return Color(y, y, y, self.a)
    def premul_alpha(self) -> Color:
        f = lambda v: ((v + 1) * self.a) >> 8
        return Color(f(self.r), f(self.g), f(self.b), self.a)
    def correct_gamma(self, gamma: float) -> Color:
        f = lambda v: _byte((v / 255) ** gamma * 255)
        return Color(f(self.r), f(self.g), f(self.b), f(self.a))
    def _hue(self) -> (float, float, float): # hue, greatest and smallest channel
        r, g, b = self.r / 255, self.g / 255, self.b / 255
        hi, lo = max(r, g, b), min(r, g, b)
        d = hi - lo
        if d == 0: return 0.0, hi, lo
        h = (g - b) / d % 6 if hi == r else (b - r) / d + 2 if hi == g else (r - g) / d + 4
        return h * 60, hi, lo
    def _from_hue(self, h: float, hi: float, lo: float, a: float):
        d = hi - lo
        c = [_byte((lo + d * min(max(abs((h / 60 + k) % 6 - 3) - 1, 0.0), 1.0)) * 255) for k in (0, 4, 2)]
        self._v = argb((c[0], c[1], c[2], _byte(a / 100 * 255)))
    # Hue 0 to 360, saturation, value (brightness), alpha 0 to 100
    @property
    def hsva(self) -> (float, float, float, float):
        h, hi, lo = self._hue()
        return (h, (hi - lo) / hi * 100 if hi > 0 else 0.0, hi * 100, self.a / 255 * 100)
    @hsva.setter
    def hsva(self, v: (float, float, float, float)): self._from_hue(v[0], v[2] / 100, v[2] / 100 * (1 - v[1] / 100), v[3])
    # Hue, saturation, lightness, alpha
    @property
    def hsla(self) -> (float, float, float, float):
        h, hi, lo = self._hue()
        l = (hi + lo) / 2
        return (h, 0.0 if hi == lo else (hi - lo) / (1 - abs(2 * l - 1)) * 100, l * 100, self.a / 255 * 100)
    @hsla.setter
    def hsla(self, v: (float, float, float, float)):
        l = v[2] / 100
        d = (1 - abs(2 * l - 1)) * v[1] / 100
        self._from_hue(v[0], l + d / 2, l - d / 2, v[3])
    @property
    def cmy(self) -> (float, float, float): return (1 - self.r / 255, 1 - self.g / 255, 1 - self.b / 255)
    @cmy.setter
    def cmy(self, v: (float, float, float)): self._v = argb((_byte((1 - v[0]) * 255), _byte((1 - v[1]) * 255), _byte((1 - v[2]) * 255), self.a))
