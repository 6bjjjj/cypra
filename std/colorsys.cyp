# Colours in other systems than red, green and blue, like Python's colorsys. All numbers are floats from 0 to 1.
#
#     import colorsys
#     h, s, v = colorsys.rgb_to_hsv(0.2, 0.4, 0.4)
#     print(colorsys.hsv_to_rgb(0.5, 0.5, 0.4))

def rgb_to_yiq(r: float, g: float, b: float) -> (float, float, float):
    y = 0.30 * r + 0.59 * g + 0.11 * b
    return (y, 0.74 * (r - y) - 0.27 * (b - y), 0.48 * (r - y) + 0.41 * (b - y))
def yiq_to_rgb(y: float, i: float, q: float) -> (float, float, float):
    r = y + 0.9468822170900693 * i + 0.6235565819861433 * q
    g = y - 0.27478764629897834 * i - 0.6356910791873801 * q
    b = y - 1.1085450346420322 * i + 1.7090069284064666 * q
    return (min(max(r, 0.0), 1.0), min(max(g, 0.0), 1.0), min(max(b, 0.0), 1.0))
def rgb_to_hls(r: float, g: float, b: float) -> (float, float, float):
    hi, lo = max(r, g, b), min(r, g, b)
    sum, d = hi + lo, hi - lo
    l = sum / 2.0
    if lo == hi: return (0.0, l, 0.0)
    s = d / sum if l <= 0.5 else d / (2.0 - hi - lo)
    return (_hue(r, g, b, hi, d), l, s)
def _hue(r: float, g: float, b: float, hi: float, d: float) -> float:
    rc, gc, bc = (hi - r) / d, (hi - g) / d, (hi - b) / d
    h = bc - gc if r == hi else 2.0 + rc - bc if g == hi else 4.0 + gc - rc
    return h / 6.0 % 1.0
def hls_to_rgb(h: float, l: float, s: float) -> (float, float, float):
    if s == 0.0: return (l, l, l)
    m2 = l * (1.0 + s) if l <= 0.5 else l + s - l * s
    m1 = 2.0 * l - m2
    return (_part(m1, m2, h + 1.0 / 3.0), _part(m1, m2, h), _part(m1, m2, h - 1.0 / 3.0))
def _part(m1: float, m2: float, hue: float) -> float:
    h = hue % 1.0
    if h < 1.0 / 6.0: return m1 + (m2 - m1) * h * 6.0
    if h < 0.5: return m2
    if h < 2.0 / 3.0: return m1 + (m2 - m1) * (2.0 / 3.0 - h) * 6.0
    return m1
def rgb_to_hsv(r: float, g: float, b: float) -> (float, float, float):
    hi, lo = max(r, g, b), min(r, g, b)
    d = hi - lo
    if lo == hi: return (0.0, 0.0, hi)
    return (_hue(r, g, b, hi, d), d / hi, hi)
def hsv_to_rgb(h: float, s: float, v: float) -> (float, float, float):
    if s == 0.0: return (v, v, v)
    i = int(h * 6.0)
    f = h * 6.0 - i
    p, q, t = v * (1.0 - s), v * (1.0 - s * f), v * (1.0 - s * (1.0 - f))
    k = i % 6
    if k == 0: return (v, t, p)
    if k == 1: return (q, v, p)
    if k == 2: return (p, v, t)
    if k == 3: return (p, q, v)
    if k == 4: return (t, p, v)
    return (v, p, q)
