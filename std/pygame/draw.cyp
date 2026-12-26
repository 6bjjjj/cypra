# pygame.draw: simple shapes. Each function gives the rectangle that it has changed.
#
#     draw.rect(screen, "red", (10, 10, 100, 50))                    # filled; width=3 draws the border only
#     draw.rect(screen, "red", (10, 10, 100, 50), border_radius=12)
#     draw.circle(screen, (0, 255, 0), (200, 100), 40, width=4)
#     draw.line(screen, "white", (0, 0), (300, 200), 5)
#     draw.polygon(screen, "gold", [(100, 0), (150, 90), (50, 90)])
#
# The colour replaces what was there; transparency is a matter of blit. aaline, aalines and aacircle mix their edges with the background.

import math
from pygame.rect import Rect, rect_of
from pygame.color import Color, argb
import _pixels
from pygame.surface import Surface

# What a shape needs to know about its surface, as plain numbers: the pixels, the place of (0, 0) and the way to the next row, the clip, the colour; and x0 ... y1, the
# rectangle around what has been drawn so far
class _Pen:
    px: list[u32]
    o: int
    p: int
    left: int
    top: int
    right: int
    bottom: int
    c: u32
    x0: int = 1 << 40
    y0: int = 1 << 40
    x1: int = -(1 << 40)
    y1: int = -(1 << 40)
    def rect(self, x: float, y: float) -> Rect: return Rect(self.x0, self.y0, self.x1 - self.x0, self.y1 - self.y0) if self.x1 > self.x0 else Rect(int(x), int(y), 0, 0)
    # The pixels x0 to x1 - 1 of a row
    @inline
    def span(self, y: int, x0: int, x1: int):
        if y < self.top or y >= self.bottom: return
        a, b = max(x0, self.left), min(x1, self.right)
        if a >= b: return
        i, px, c = self.o + y * self.p, self.px, self.c
        for k in range(i + a, i + b): px[k] = c
        self._grow(a, y, b, y + 1)
    def block(self, x: int, y: int, w: int, h: int):
        a, b, x1, y1 = max(x, self.left), max(y, self.top), min(x + w, self.right), min(y + h, self.bottom)
        if a >= x1 or b >= y1: return
        _pixels.fill(self.px, self.o + b * self.p + a, self.p, x1 - a, y1 - b, self.c)
        self._grow(a, b, x1, y1)
    # The same without the rectangle around everything: for shapes that know it in the end
    @inline
    def row(self, y: int, x0: int, x1: int):
        i, px, c = self.o + y * self.p, self.px, self.c
        for k in range(i + max(x0, self.left), i + min(x1, self.right)): px[k] = c
    # w pixels below one another from (x, y) on
    @inline
    def column(self, x: int, y: int, h: int):
        if x < self.left or x >= self.right: return
        a, b = max(y, self.top), min(y + h, self.bottom)
        if a >= b: return
        i = self.o + a * self.p + x
        for _ in range(a, b):
            self.px[i] = self.c
            i += self.p
        self._grow(x, a, x + 1, b)
    @inline
    def dot(self, x: int, y: int):
        if x < self.left or y < self.top or x >= self.right or y >= self.bottom: return
        self.px[self.o + y * self.p + x] = self.c
        self._grow(x, y, x + 1, y + 1)
    @inline
    def _grow(self, x0: int, y0: int, x1: int, y1: int):
        self.x0, self.y0, self.x1, self.y1 = min(self.x0, x0), min(self.y0, y0), max(self.x1, x1), max(self.y1, y1)
    # A part of a pixel, 0.0 to 1.0
    @inline
    def soft(self, x: int, y: int, part: float):
        if x < self.left or y < self.top or x >= self.right or y >= self.bottom or part <= 0.0: return
        a = u32(min(int(part * float(self.c >> 24) + 0.5), 255))
        if a == 0: return
        i = self.o + y * self.p + x
        d, c = self.px[i], self.c
        b = d >> 24
        if b == 0: self.px[i] = c & 0xFFFFFF | a << 24
        else:
            # all four channels at once, see _pixels.cyp
            f, g = a +% 1, 256 -% a
            mixed = ((c & 0xFF00FF) *% f +% (d & 0xFF00FF) *% g >> 8 & 0xFF00FF) | ((c >> 8 & 0xFF) *% f +% (d >> 8 & 0xFF) *% g & 0xFF00)
            t = a *% b
            self.px[i] = mixed | (a +% b -% (t +% 1 +% (t >> 8) >> 8)) << 24
        self._grow(x, y, x + 1, y + 1)
def _new_pen(s: Surface, c: u32) -> _Pen:
    s._touch()
    k = s._clip
    return _Pen(s._px, s._o, s._p, k[0], k[1], k[2], k[3], c)
def _pen(surface: Surface, color) -> _Pen: return _new_pen(surface, surface._color(color))
def _soft_pen(surface: Surface, color) -> _Pen: return _new_pen(surface, argb(color))
# The next whole number below and above, without a call
@inline
def _down(v: float) -> int:
    k = int(v)
    return k - 1 if float(k) > v else k
@inline
def _up(v: float) -> int:
    k = int(v)
    return k + 1 if float(k) < v else k

# ---------------------------------------------------------------- lines

# As in pygame: a wide line consists of columns (or rows, when it is steep) of `width` pixels, so its ends are straight up or level
def _line(p: _Pen, x1: int, y1: int, x2: int, y2: int, width: int):
    dx, dy = abs(x2 - x1), abs(y2 - y1)
    back = (width - 1) // 2
    if dy == 0:
        p.block(min(x1, x2), y1 - back, dx + 1, width)
        return
    if dx == 0:
        p.block(x1 - back, min(y1, y2), width, dy + 1)
        return
    wide, high = p.right - p.left, p.bottom - p.top
    far = max(dx, dy) > 4 * (wide + high + width + 16)
    if far or max(x1, x2) + width < p.left or min(x1, x2) - width >= p.right or max(y1, y2) + width < p.top or min(y1, y2) - width >= p.bottom:
        # (partly) far outside: only the part near the picture
        near = Rect(p.left - width, p.top - width, wide + 2 * width, high + 2 * width).clipline(x1, y1, x2, y2)
        if near is None: return
        if far:
            _line(p, near![0][0], near![0][1], near![1][0], near![1][1], width)
            return
    sx, sy = 1 if x2 > x1 else -1, 1 if y2 > y1 else -1
    x, y, e = x1, y1, dx - dy
    left, right, top, bottom = min(x1, x2), max(x1, x2) + 1, min(y1, y2), max(y1, y2) + 1
    if width == 1 and left >= p.left and right <= p.right and top >= p.top and bottom <= p.bottom:
        # all of it is inside: one step along the longer side for each pixel, and one along the shorter side when the error says so
        i, px, c = p.o + y * p.p + x, p.px, p.c
        long, short, along, across = (dx, dy, sx, sy * p.p) if dx >= dy else (dy, dx, sy * p.p, sx)
        e = 2 * (long - short)
        for _ in range(long + 1):
            px[i] = c
            turn = -int(e < long)                       # all bits, or none
            i += along + (across & turn)
            e += (2 * long & turn) - 2 * short
        p._grow(left, top, right, bottom)
        return
    steep = dy > dx
    while True:
        if width == 1: p.dot(x, y)
        elif steep: p.span(y, x - back, x - back + width)
        else: p.column(x, y - back, width)
        if x == x2 and y == y2: return
        t = 2 * e
        if t > -dy:
            e -= dy
            x += sx
        if t < dx:
            e += dx
            y += sy
def line(surface: Surface, color, start_pos, end_pos, width: int = 1) -> Rect:
    p = _pen(surface, color)
    if width > 0: _line(p, int(start_pos[0]), int(start_pos[1]), int(end_pos[0]), int(end_pos[1]), width)
    return p.rect(start_pos[0], start_pos[1])
def _points(points) -> list[(float, float)]: return [(float(q[0]), float(q[1])) for q in points]
def lines(surface: Surface, color, closed: bool, points, width: int = 1) -> Rect:
    q = _points(points)
    if len(q) < 2: raise ValueError("points argument must contain 2 or more points")
    p = _pen(surface, color)
    if width > 0:
        for i in range(len(q) - (0 if closed and len(q) > 2 else 1)):
            a, b = q[i], q[(i + 1) % len(q)]
            _line(p, int(a[0]), int(a[1]), int(b[0]), int(b[1]), width)
    return p.rect(q[0][0], q[0][1])

# Smooth lines, one pixel wide or wider: every pixel gets the part of the colour that its distance from the line tells
# As round(): halves go to the even neighbour
@inline
def _near(v: float) -> int:
    k = _down(v)
    d = v - float(k)
    return k + 1 if d > 0.5 or d == 0.5 and k & 1 else k
def _smooth(p: _Pen, x1: float, y1: float, x2: float, y2: float, width: float):
    dx, dy = x2 - x1, y2 - y1
    length = math.sqrt(dx * dx + dy * dy)
    if length == 0.0:
        p.soft(round(x1), round(y1), 1.0)
        return
    half = width / 2 + 0.5
    steep = abs(dy) > abs(dx)
    # along the longer side, across the shorter one
    a1, b1, a2, b2 = (y1, x1, y2, x2) if steep else (x1, y1, x2, y2)
    if a1 > a2: a1, b1, a2, b2 = a2, b2, a1, b1
    slope = (b2 - b1) / (a2 - a1)
    lean = 1 / math.sqrt(1 + slope * slope)
    reach = int(half / lean) + 1
    lo, hi = (p.top, p.bottom) if steep else (p.left, p.right)
    for a in range(max(_down(a1), lo), min(_up(a2) + 1, hi)):
        end = min(a + 0.5 - a1, a2 - a + 0.5)             # the first and the last pixel are only partly covered
        if end <= 0: continue
        b = b1 + slope * (a - a1)
        m = _near(b)
        for t in range(m - reach, m + reach + 1):
            part = min(half - abs(t - b) * lean, 1.0) * min(end, 1.0)
            if part > 0:
                if steep: p.soft(t, a, part)
                else: p.soft(a, t, part)
def aaline(surface: Surface, color, start_pos, end_pos, blend: int = 1, width: float = 1.0) -> Rect:
    p = _soft_pen(surface, color)
    _smooth(p, float(start_pos[0]), float(start_pos[1]), float(end_pos[0]), float(end_pos[1]), width)
    return p.rect(start_pos[0], start_pos[1])
def aalines(surface: Surface, color, closed: bool, points, blend: int = 1) -> Rect:
    q = _points(points)
    if len(q) < 2: raise ValueError("points argument must contain 2 or more points")
    p = _soft_pen(surface, color)
    for i in range(len(q) - (0 if closed and len(q) > 2 else 1)):
        a, b = q[i], q[(i + 1) % len(q)]
        _smooth(p, a[0], a[1], b[0], b[1], 1.0)
    return p.rect(q[0][0], q[0][1])

# ---------------------------------------------------------------- areas

# width 0 fills. The radii of the corners make them round; a negative one means border_radius
def rect(surface: Surface, color, rect, width: int = 0, border_radius: int = 0, border_top_left_radius: int = -1, border_top_right_radius: int = -1,
        border_bottom_left_radius: int = -1, border_bottom_right_radius: int = -1) -> Rect:
    r = Rect(rect)
    r.normalize()
    p = _pen(surface, color)
    if width < 0 or r.w == 0 or r.h == 0: return Rect(r.x, r.y, 0, 0)
    pick = lambda v: border_radius if v < 0 else v
    tl, tr, bl, br = max(pick(border_top_left_radius), 0), max(pick(border_top_right_radius), 0), max(pick(border_bottom_left_radius), 0), max(pick(border_bottom_right_radius), 0)
    k = min(1.0, r.w / max(tl + tr, bl + br, 1), r.h / max(tl + bl, tr + br, 1))      # they must fit
    tl, tr, bl, br = int(tl * k), int(tr * k), int(bl * k), int(br * k)
    if width * 2 >= min(r.w, r.h): width = 0
    if max(tl, tr, bl, br) == 0:
        if width == 0: p.block(r.x, r.y, r.w, r.h)
        else:
            p.block(r.x, r.y, r.w, width)
            p.block(r.x, r.bottom - width, r.w, width)
            p.block(r.x, r.y + width, width, r.h - 2 * width)
            p.block(r.right - width, r.y + width, width, r.h - 2 * width)
        return p.rect(r.x, r.y)
    for i in range(r.h):
        a, b = r.x + _inset(i, r.h, tl, bl), r.right - _inset(i, r.h, tr, br)
        if width == 0 or i < width or i >= r.h - width: p.span(r.y + i, a, b)
        else:
            j, h = i - width, r.h - 2 * width
            p.span(r.y + i, a, r.x + width + _inset(j, h, max(tl - width, 0), max(bl - width, 0)))
            p.span(r.y + i, r.right - width - _inset(j, h, max(tr - width, 0), max(br - width, 0)), b)
    return p.rect(r.x, r.y)
# How far a round corner moves the side of row i of h inwards
def _inset(i: int, h: int, top: int, bottom: int) -> int:
    n = top if i < top else bottom if i >= h - bottom else 0
    if n == 0: return 0
    d = n - i - 0.5 if i < top else n - (h - 1 - i) - 0.5
    return n - int(math.sqrt(max(n * n - d * d, 0.0)) + 0.5)

# Rows of an ellipse with the middle (cx, cy) and the radii rx, ry: a pixel belongs to it when its middle does
@inline
def _half(y: int, cy: float, rx: float, ry: float) -> float:
    d = (y + 0.5 - cy) / ry
    return rx * math.sqrt(1 - d * d) if -1 < d < 1 else -1.0
def _oval(p: _Pen, cx: float, cy: float, rx: float, ry: float, width: float):
    ring = 0 < width < min(rx, ry)
    first, last, left, right = 1 << 40, -1, 1 << 40, -(1 << 40)     # what has been drawn
    for y in range(max(_down(cy - ry), p.top), min(_up(cy + ry), p.bottom)):
        h = _half(y, cy, rx, ry)
        if h < 0: continue
        x0, x1 = _up(cx - h - 0.5), _down(cx + h - 0.5) + 1
        i = _half(y, cy, rx - width, ry - width) if ring else -1.0
        a, b = max(x0, p.left), min(x1, p.right)
        if a >= b: continue
        if i < 0: p.row(y, a, b)
        else:
            m, n = _up(cx - i - 0.5), _down(cx + i - 0.5) + 1           # the hole
            p.row(y, x0, m)
            p.row(y, n, x1)
            if min(m, b) <= a: a = max(n, p.left)                       # nothing of the left part is in the picture
            if max(n, p.left) >= b: b = min(m, p.right)
            if a >= b: continue
        first, last, left, right = min(first, y), y, min(left, a), max(right, b)
    if last >= 0: p._grow(left, first, right, last + 1)
def circle(surface: Surface, color, center, radius: float, width: int = 0, draw_top_right: bool = False, draw_top_left: bool = False, draw_bottom_left: bool = False, draw_bottom_right: bool = False) -> Rect:
    p = _pen(surface, color)
    cx, cy = int(center[0]), int(center[1])
    if radius < 1 or width < 0: return Rect(cx, cy, 0, 0)
    if not (draw_top_right or draw_top_left or draw_bottom_left or draw_bottom_right): _oval(p, float(cx), float(cy), radius, radius, float(width))
    else:
        old, r = surface._clip, math.ceil(radius)
        for on, x, y in ((draw_top_right, cx, cy - r), (draw_top_left, cx - r, cy - r), (draw_bottom_left, cx - r, cy), (draw_bottom_right, cx, cy)):
            if not on: continue
            p.left, p.top, p.right, p.bottom = max(old[0], x), max(old[1], y), min(old[2], x + r), min(old[3], y + r)
            _oval(p, float(cx), float(cy), radius, radius, float(width))
    return p.rect(cx, cy)
def aacircle(surface: Surface, color, center, radius: float, width: int = 0) -> Rect:
    p = _soft_pen(surface, color)
    cx, cy = float(center[0]), float(center[1])
    k = surface._clip
    for y in range(max(math.floor(cy - radius) - 1, k[1]), min(math.ceil(cy + radius) + 2, k[3])):
        for x in range(max(math.floor(cx - radius) - 1, k[0]), min(math.ceil(cx + radius) + 2, k[2])):
            d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy))
            part = min(radius - d + 0.5, 1.0)
            if width > 0: part = min(part, d - (radius - width) + 0.5)
            p.soft(x, y, part)
    return p.rect(cx, cy)
def ellipse(surface: Surface, color, rect, width: int = 0) -> Rect:
    r = rect_of(rect)
    p = _pen(surface, color)
    if r.w > 0 and r.h > 0 and width >= 0: _oval(p, r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2, float(width))
    return p.rect(r.x, r.y)
# A part of an ellipse from one angle to the other, against the clock, in radians; 0 is on the right
def arc(surface: Surface, color, rect, start_angle: float, stop_angle: float, width: int = 1) -> Rect:
    r = rect_of(rect)
    p = _pen(surface, color)
    if width < 1 or r.w <= 0 or r.h <= 0: return Rect(r.x, r.y, 0, 0)
    cx, cy, rx, ry = r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2
    sweep = stop_angle - start_angle
    if sweep < 0: sweep = sweep % math.tau
    k = surface._clip
    for y in range(max(r.y, k[1]), min(r.y + r.h, k[3])):
        h = _half(y, cy, rx, ry)
        if h < 0: continue
        i = _half(y, cy, rx - width, ry - width) if width < min(rx, ry) else -1.0
        for x in range(max(math.ceil(cx - h - 0.5), k[0]), min(math.floor(cx + h - 0.5) + 1, k[2])):
            dx = x + 0.5 - cx
            if -i < dx < i: continue
            if (math.atan2((cy - y - 0.5) / ry, dx / rx) - start_angle) % math.tau <= sweep: p.dot(x, y)
    return p.rect(r.x, r.y)
struct _Edge:                       # from (x, y) down to (x + dx, y + dy)
    x: int
    y: int
    dx: int
    dy: int
def polygon(surface: Surface, color, points, width: int = 0) -> Rect:
    q = _points(points)
    if len(q) < 3: raise ValueError("points argument must contain more than 2 points")
    if width > 0: return lines(surface, color, True, q, width)
    p = _pen(surface, color)
    v = [(int(a[0]), int(a[1])) for a in q]
    edges: list[_Edge] = []
    top, bottom = v[0][1], v[0][1]
    for i in range(len(v)):
        a, b = v[i], v[(i + 1) % len(v)]
        top, bottom = min(top, a[1]), max(bottom, a[1])
        if a[1] > b[1]: a, b = b, a
        if a[1] < b[1]: edges.append(_Edge(a[0], a[1], b[0] - a[0], b[1] - a[1]))
    xs = [0.0] * len(edges)
    for y in range(max(top, p.top), min(bottom + 1, p.bottom)):
        n = 0
        for e in edges:
            if e.y <= y < e.y + e.dy:
                x = float(e.x) + float((y - e.y) * e.dx) / float(e.dy)
                k = n                                   # there are few: each goes to its place at once
                while k > 0 and xs[k - 1] > x:
                    xs[k] = xs[k - 1]
                    k -= 1
                xs[k] = x
                n += 1
        for i in range(0, n - 1, 2): p.span(y, _down(xs[i] + 0.5), _down(xs[i + 1] + 0.5) + 1)
    for i in range(len(v)): _line(p, v[i][0], v[i][1], v[(i + 1) % len(v)][0], v[(i + 1) % len(v)][1], 1)      # the border belongs to it
    return p.rect(v[0][0], v[0][1])
