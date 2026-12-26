# pygame.transform: turned, mirrored, bigger and smaller copies of surfaces. Every function gives a new surface; repeated changes lose quality, so
# start from the original each time.
#
#     transform.scale(s, (64, 64))              # hard pixels; smoothscale mixes them
#     transform.rotate(s, 30)                   # degrees against the clock; the result is as big as it has to be:
#     r = turned.get_rect(center=old.center)    # keeps the middle where it was

import math
from pygame.rect import Rect, rect_of
from pygame.color import Color, argb
import _pixels
from pygame.surface import Surface


def _pair(factor) -> (float, float):
    if isinstance(factor, (int, float)): return (float(factor), float(factor))
    else: return (float(factor[0]), float(factor[1]))
def _target(s: Surface, size, dest: Surface?) -> Surface:
    w, h = int(size[0]), int(size[1])
    if w < 0 or h < 0: raise ValueError("Cannot scale to negative size")
    if dest is None: return s._like(w, h, s._alpha)
    if dest.width != w or dest.height != h: raise ValueError("Destination surface not the given width or height.")
    dest._touch()
    return dest
@inline
def _part(v: u32, sh: int) -> int: return int(v >> sh) & 255

def flip(surface: Surface, flip_x: bool, flip_y: bool) -> Surface:
    r = surface._like(surface.width, surface.height, surface._alpha)
    w, h = surface.width, surface.height
    if w == 0 or h == 0: return r
    src, out = surface._px, r._px
    if not flip_x:
        if flip_y: _pixels.blit(out, (h - 1) * w, -w, src, surface._o, surface._p, w, h, 0, 0, False, 255, -1)
        else: _pixels.blit(out, 0, w, src, surface._o, surface._p, w, h, 0, 0, False, 255, -1)
        return r
    for y in range(h):
        i = surface._o + (h - 1 - y if flip_y else y) * surface._p
        for x in range(w): out[y * w + x] = src[i + w - 1 - x]
    return r
def scale(surface: Surface, size, dest_surface: Surface? = None) -> Surface:
    r = _target(surface, size, dest_surface)
    w, h = r.width, r.height
    if w == 0 or h == 0 or surface.width == 0 or surface.height == 0: return r
    src, out = surface._px, r._px
    xs = [i32(x * surface.width // w) for x in range(w)]
    before = -1
    for y in range(h):
        v, k = y * surface.height // h, r._o + y * r._p
        if v == before: _pixels.blit(out, k, w, out, k - r._p, w, w, 1, 0, 0, False, 255, -1)       # the same row again
        else:
            i = surface._o + v * surface._p
            for x in range(w): out[k + x] = src[i + int(xs[x])]
        before = v
    return r
def scale_by(surface: Surface, factor, dest_surface: Surface? = None) -> Surface:
    k = _pair(factor)
    return scale(surface, (int(surface.width * k[0]), int(surface.height * k[1])), dest_surface)

# For each new pixel the old ones that it covers, and how much of each: places, and weights whose sum is 4096
def _shares(old: int, new: int) -> (list[int], list[int], int):
    k = old / new
    n = math.ceil(max(k, 1.0)) + 1
    places: list[int] = []
    weights: list[int] = []
    for i in range(new):
        part = [0.0] * n
        first = 0
        if k <= 1.0:                    # bigger: between two neighbours
            c = (i + 0.5) * k - 0.5
            first = math.floor(c)
            part[0], part[1] = 1 - (c - first), c - first
        else:                           # smaller: the average of what is covered
            a, b = i * k, (i + 1) * k
            first = int(a)
            for j in range(n): part[j] = max(min(b, first + j + 1.0) - max(a, float(first + j)), 0.0) / k
        rest = 4096
        for j in range(n):
            v = min(int(part[j] * 4096 + 0.5), rest) if j < n - 1 else rest
            rest -= v
            places.append(min(max(first + j, 0), old - 1))
            weights.append(v)
    return places, weights, n
# With mixed pixels. Colours count as much as they are opaque, so that no dark rim comes from transparent pixels
def smoothscale(surface: Surface, size, dest_surface: Surface? = None) -> Surface:
    r = _target(surface, size, dest_surface)
    w, h, sw, sh = r.width, r.height, surface.width, surface.height
    if w == 0 or h == 0 or sw == 0 or sh == 0: return r
    px, pw, pn = _shares(sw, w)
    qx, qw, qn = _shares(sh, h)
    src = surface._px
    xw = [f32(v) for v in pw]
    xi = [i32(v) for v in px]
    # a row of the source, colours times alpha: four numbers per pixel. weight * alpha * colour is rounded only once, in whatever order: the sums stay the same
    line = _pixels.fours(sw)
    # rows that have the new width already; a new row needs qn of them, and the next one mostly the same
    rows = [_pixels.fours(w) for _ in range(qn)]
    have = [-1] * qn
    acc = _pixels.fours(w)
    out = r._px
    for y in range(h):
        for j in range(qn):
            k = qx[y * qn + j]
            row = rows[k % qn]
            if have[k % qn] != k:
                have[k % qn] = k
                _pixels.numbers(src, surface._o + k * surface._p, line, 0, sw, True)
                _pixels.taps(line, xi, xw, pn, w, row)
            _pixels.more(acc, row, 0, w, f32(qw[y * qn + j]), j == 0)
        _pixels.rounded(acc, out, r._o + y * r._p, w, True, 16777216)
    return r
def smoothscale_by(surface: Surface, factor, dest_surface: Surface? = None) -> Surface:
    k = _pair(factor)
    return smoothscale(surface, (int(surface.width * k[0]), int(surface.height * k[1])), dest_surface)

def _quarter(s: Surface, turns: int) -> Surface:
    w, h = s.width, s.height
    r = s._like(h if turns % 2 else w, w if turns % 2 else h, s._alpha)
    src, out = s._px, r._px
    for y in range(r.height):
        for x in range(r.width):
            u, v = (w - 1 - y, x) if turns == 1 else (w - 1 - x, h - 1 - y) if turns == 2 else (y, h - 1 - x) if turns == 3 else (x, y)
            out[y * r.width + x] = src[s._o + v * s._p + u]
    return r
# The new corners are transparent, or have the colour key; without alpha and key they have the colour of the first pixel
def rotate(surface: Surface, angle: float) -> Surface:
    a = angle % 360
    if a % 90 == 0: return _quarter(surface, int(a) // 90)
    w, h = surface.width, surface.height
    s, c = math.sin(math.radians(a)), math.cos(math.radians(a))
    nw, nh = max(int(abs(w * c) + abs(h * s) + 0.5), 1), max(int(abs(w * s) + abs(h * c) + 0.5), 1)
    r = surface._like(nw, nh, surface._alpha)
    if w == 0 or h == 0: return r
    src, out = surface._px, r._px
    if not surface._alpha: r.fill(Color(surface._key) if surface._key >= 0 else Color(src[surface._o]))
    # 16 bits after the point
    dx, dy = int(c * 65536), int(-s * 65536)
    for y in range(nh):
        fy = y + 0.5 - nh / 2
        u = int((-s * fy + c * (0.5 - nw / 2) + w / 2) * 65536)
        v = int((c * fy + s * (0.5 - nw / 2) + h / 2) * 65536)
        lo, hi = _inside(u, dx, w, 0, nw)
        lo, hi = _inside(v, -dy, h, lo, hi)
        u += lo * dx
        v -= lo * dy
        for x in range(y * nw + lo, y * nw + hi):
            out[x] = src[surface._o + (v >> 16) * surface._p + (u >> 16)]
            u += dx
            v -= dy
    return r
# Which x of lo ... hi - 1 have 0 <= u + x * d < size * 65536
def _inside(u: int, d: int, size: int, lo: int, hi: int) -> (int, int):
    end = size << 16
    if d == 0: return (lo, hi) if 0 <= u < end else (lo, lo)
    if d > 0: a, b = -(u // d), -((u - end) // d)
    else: a, b = (u - end) // -d + 1, u // -d + 1
    a, b = max(a, lo), min(b, hi)
    return (a, max(a, b))
@inline
def _f(v: u32, sh: int) -> float: return float(i32(v >> sh & 255))
@inline
def _below(v: float) -> int:            # floor, without a call
    k = int(v)
    return k - 1 if float(k) > v else k
# Turned and scaled at once, with mixed pixels; the result has alpha
def rotozoom(surface: Surface, angle: float, scale: float) -> Surface:
    w, h = surface.width, surface.height
    s, c = math.sin(math.radians(angle)), math.cos(math.radians(angle))
    k = abs(scale)
    nw, nh = max(math.ceil((abs(w * c) + abs(h * s)) * k - 0.0001), 1), max(math.ceil((abs(w * s) + abs(h * c)) * k - 0.0001), 1)
    r = Surface((nw, nh), 0x10000)
    if w == 0 or h == 0 or k == 0: return r
    small = surface
    if k < 0.5:                         # mixing four pixels is not enough
        small = smoothscale(surface.convert_alpha(), (max(int(w * k * 2), 1), max(int(h * k * 2), 1)))
    kx, ky = small.width / w / k, small.height / h / k
    sw, sh, src, out = small.width, small.height, small._px, r._px
    at = lambda i, j: src[small._o + j * small._p + i] if 0 <= i < sw and 0 <= j < sh else u32(0)
    keyed = surface._key >= 0
    for y in range(nh):
        for x in range(nw):
            fx, fy = x + 0.5 - nw / 2, y + 0.5 - nh / 2
            u, v = (c * fx - s * fy) * kx + sw / 2 - 0.5, (s * fx + c * fy) * ky + sh / 2 - 0.5
            i, j = _below(u), _below(v)
            if i < -1 or j < -1 or i >= sw or j >= sh: continue
            p, q = u - i, v - j
            a = c0 = c1 = c2 = 0.0
            if 0 <= i < sw - 1 and 0 <= j < sh - 1 and not keyed:           # all four are there
                m = small._o + j * small._p + i
                t0, t1, t2, t3 = src[m], src[m + 1], src[m + small._p], src[m + small._p + 1]
                if (t0 | t1 | t2 | t3) >> 24 == 0: continue
                f0, f1, f2, f3 = (1 - p) * (1 - q) * _f(t0, 24), p * (1 - q) * _f(t1, 24), (1 - p) * q * _f(t2, 24), p * q * _f(t3, 24)
                a = f0 + f1 + f2 + f3
                if a >= 0.5:
                    c0, c1, c2 = f0 * _f(t0, 16) + f1 * _f(t1, 16) + f2 * _f(t2, 16) + f3 * _f(t3, 16), f0 * _f(t0, 8) + f1 * _f(t1, 8) + f2 * _f(t2, 8) + f3 * _f(t3, 8), f0 * _f(t0, 0) + f1 * _f(t1, 0) + f2 * _f(t2, 0) + f3 * _f(t3, 0)
                    out[y * nw + x] = u32(min(int(a + 0.5), 255) << 24 | min(int(c0 / a + 0.5), 255) << 16 | min(int(c1 / a + 0.5), 255) << 8 | min(int(c2 / a + 0.5), 255))
                continue
            for t, f in ((at(i, j), (1 - p) * (1 - q)), (at(i + 1, j), p * (1 - q)), (at(i, j + 1), (1 - p) * q), (at(i + 1, j + 1), p * q)):
                if surface._key >= 0 and int(t) & 0xFFFFFF == surface._key: continue
                g = f * _part(t, 24)
                a += g
                c0 += g * _part(t, 16)
                c1 += g * _part(t, 8)
                c2 += g * _part(t, 0)
            if a >= 0.5: out[y * nw + x] = u32(min(int(a + 0.5), 255) << 24 | min(int(c0 / a + 0.5), 255) << 16 | min(int(c1 / a + 0.5), 255) << 8 | min(int(c2 / a + 0.5), 255))
    return r
# Twice as big, with diagonal edges kept sharp (for pictures made of few pixels)
def scale2x(surface: Surface, dest_surface: Surface? = None) -> Surface:
    w, h = surface.width, surface.height
    r = _target(surface, (w * 2, h * 2), dest_surface)
    src, out = surface._px, r._px
    at = lambda x, y: src[surface._o + min(max(y, 0), h - 1) * surface._p + min(max(x, 0), w - 1)]
    for y in range(h):
        for x in range(w):
            e, b, d, f, g = at(x, y), at(x, y - 1), at(x - 1, y), at(x + 1, y), at(x, y + 1)
            k = r._o + y * 2 * r._p + x * 2
            edge = b != g and d != f
            out[k] = d if edge and d == b else e
            out[k + 1] = f if edge and b == f else e
            out[k + r._p] = d if edge and d == g else e
            out[k + r._p + 1] = f if edge and g == f else e
    return r
# Without the columns and rows of a rectangle
def chop(surface: Surface, rect) -> Surface:
    c = rect_of(rect).clip(surface.get_rect())
    r = surface._like(surface.width - c.w, surface.height - c.h, surface._alpha)
    for y in range(r.height):
        for x in range(r.width): r._px[y * r.width + x] = surface._px[surface._o + (y if y < c.y else y + c.h) * surface._p + (x if x < c.x else x + c.w)]
    return r

# ---------------------------------------------------------------- colours

def _each(surface: Surface, f) -> Surface:
    r = surface.copy()
    px = r._px
    for i in range(len(px)): px[i] = f(px[i])
    return r
def grayscale(surface: Surface) -> Surface:
    return _each(surface, lambda v: _gray(v & 0xFF000000, (v >> 16 & 255) *% 77 +% (v >> 8 & 255) *% 150 +% (v & 255) *% 29 >> 8))
@inline
def _gray(a: u32, g: u32) -> u32: return a | g << 16 | g << 8 | g
def invert(surface: Surface) -> Surface: return _each(surface, lambda v: v ^ 0xFFFFFF)
# Everything that is visible in one colour
def solid_overlay(surface: Surface, color, keep_alpha: bool = False) -> Surface:
    c = argb(color)
    if keep_alpha: return _each(surface.convert_alpha(), lambda v: v & 0xFF000000 | c & 0xFFFFFF)
    return _each(surface.convert_alpha(), lambda v: c if v >> 24 else v)
def average_color(surface: Surface, rect=None, consider_alpha: bool = False) -> (int, int, int, int):
    r = surface.get_rect()
    if rect is not None: r = rect_of(rect).clip(r)
    n = r.w * r.h
    if n == 0: return (0, 0, 0, 0)
    s0 = s1 = s2 = s3 = weight = 0
    for y in range(r.y, r.y + r.h):
        for x in range(r.x, r.x + r.w):
            v = surface._px[surface._o + y * surface._p + x]
            k = _part(v, 24) if consider_alpha else 1
            weight += k
            s0 += _part(v, 16) * k
            s1 += _part(v, 8) * k
            s2 += _part(v, 0) * k
            s3 += _part(v, 24)
    weight = max(weight, 1)
    return (s0 // weight, s1 // weight, s2 // weight, s3 // n)
def average_surfaces(surfaces: list[Surface]) -> Surface:
    if not surfaces: raise ValueError("no surfaces")
    f = surfaces[0]
    r = f._like(f.width, f.height, f._alpha)
    for y in range(f.height):
        for x in range(f.width):
            t = [0, 0, 0, 0]
            for s in surfaces:
                if s.width != f.width or s.height != f.height: raise ValueError("Surfaces must be the same size.")
                v = s._px[s._o + y * s._p + x]
                for k in range(4): t[k] += _part(v, k * 8)
            r._px[y * f.width + x] = u32(sum([t[k] // len(surfaces) << k * 8 for k in range(4)]))
    return r
# Each pixel becomes the average of its neighbours up to `radius` away
def box_blur(surface: Surface, radius: int, repeat_edge_pixels: bool = True) -> Surface: return _blur(surface, [1.0] * (2 * max(radius, 0) + 1), repeat_edge_pixels)
def gaussian_blur(surface: Surface, radius: int, repeat_edge_pixels: bool = True) -> Surface:
    n = max(radius, 0)
    return _blur(surface, [math.exp(-0.5 * (i / (n / 2)) ** 2) if n else 1.0 for i in range(-n, n + 1)], repeat_edge_pixels)
def _blur(surface: Surface, weights: list[float], repeat: bool) -> Surface:
    total = sum(weights)
    f = [f32(x / total) for x in weights]
    n = len(f) // 2
    r = surface.copy()
    w, h, px = r.width, r.height, r._px
    if w == 0 or h == 0: return r
    # first along the rows, then down the columns: whole rows of numbers are multiplied and added, four numbers per pixel
    acc = _pixels.fours(w)
    wide = _pixels.fours(w + 2 * n)
    for y in range(h):
        _pixels.numbers(px, y * w, wide, n, w, False)
        if repeat:
            for k in range(n): wide[k], wide[n + w + k] = wide[n], wide[n + w - 1]
        for k in range(2 * n + 1): _pixels.more(acc, wide, k, w, f[k], k == 0)
        _pixels.rounded(acc, px, y * w, w, False, 1)
    # the rows that are still needed, as numbers; row y is computed from y - n ... y + n and written when nobody reads it any more
    size = 2 * n + 1
    near = [_pixels.fours(w) for _ in range(size)]
    for y in range(min(n + 1, h)): _pixels.numbers(px, y * w, near[y % size], 0, w, False)
    for y in range(h):
        first = True
        for k in range(-n, n + 1):
            v = y + k
            if v < 0 or v >= h:
                if not repeat: continue
                v = min(max(v, 0), h - 1)
            _pixels.more(acc, near[v % size], 0, w, f[k + n], first)
            first = False
        _pixels.rounded(acc, px, y * w, w, False, 1)
        if y + n + 1 < h: _pixels.numbers(px, (y + n + 1) * w, near[(y + n + 1) % size], 0, w, False)
    if not surface._alpha:
        for i in range(len(px)): px[i] |= 0xFF000000
    return r
# Edges: how much a pixel differs from its neighbours
def laplacian(surface: Surface, dest_surface: Surface? = None) -> Surface:
    w, h = surface.width, surface.height
    r = _target(surface, (w, h), dest_surface)
    at = lambda x, y, sh: _part(surface._px[surface._o + min(max(y, 0), h - 1) * surface._p + min(max(x, 0), w - 1)], sh)
    for y in range(h):
        for x in range(w):
            out = 0xFF000000
            for sh in (0, 8, 16):
                t = 8 * at(x, y, sh)
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        if dx or dy: t -= at(x + dx, y + dy, sh)
                out |= min(abs(t), 255) << sh
            r._px[r._o + y * r._p + x] = u32(out)
    return r
# Counts the pixels whose colour is at most `threshold` away from search_color, and paints the others (or with inverse_set these) with set_color
def threshold(dest_surface: Surface?, surface: Surface, search_color, threshold=(0, 0, 0, 0), set_color=(0, 0, 0, 0), set_behavior: int = 1, search_surf: Surface? = None, inverse_set: bool = False) -> int:
    want, d, paint = argb(search_color), argb(threshold), argb(set_color)
    n = 0
    for y in range(surface.height):
        for x in range(surface.width):
            v = surface._px[surface._o + y * surface._p + x]
            k = want if search_surf is None else search_surf!._px[search_surf!._o + y * search_surf!._p + x]
            near = abs(_part(v, 0) - _part(k, 0)) <= _part(d, 0) and abs(_part(v, 8) - _part(k, 8)) <= _part(d, 8) and abs(_part(v, 16) - _part(k, 16)) <= _part(d, 16)
            if near: n += 1
            if dest_surface is not None and set_behavior and near == inverse_set: dest_surface.set_at((x, y), Color(paint if set_behavior == 1 else v))
    return n
