# The loops of std/_pixels.cyp against the same thing written pixel by pixel: random sizes, places, colours and kinds. The variable CYPRA_CPU=basic of the environment runs
# the versions for processors without AVX2.
import math, random, pygame, _pixels
from PIL import Image
from pygame.surface import Surface
from pygame.rect import Rect
import pygame.mask as mask, pygame.transform as transform

def _by255(x: int) -> int: return x + 1 + (x >> 8) >> 8
# One pixel s over d as pygame computes it
def over(s: int, d: int, solid: bool, fade: int) -> int:
    a, b = s >> 24, d >> 24
    if fade < 255: a = _by255(a * fade)
    if a == 0: return d
    s = s & 0xFFFFFF | a << 24
    out = 0
    for k in (0, 8, 16):
        x, y = s >> k & 255, d >> k & 255
        out |= ((y << 8) + (x - y) * a + x >> 8 & 255) << k
    if solid: return out | 0xFF000000
    return s if b == 0 else out | a + b - _by255(a * b) << 24
def by_mode(s: int, d: int, mode: int, solid: bool) -> int:
    out = 0
    for k in (0, 8, 16, 24):
        x, y = s >> k & 255, d >> k & 255
        m = mode if mode < 6 else 5 if mode == 16 else mode - 5
        v = min(x + y, 255) if m == 1 else max(y - x, 0) if m == 2 else x * y + 255 >> 8 if m == 3 else min(x, y) if m == 4 else max(x, y)
        out |= (y if k == 24 and mode < 6 else v) << k
    return out | 0xFF000000 if solid else out
def premultiplied(s: int, d: int, solid: bool) -> int:
    out, a = 0, s >> 24
    for k in (0, 8, 16, 24):
        x, y = s >> k & 255, d >> k & 255
        out |= (x + y - ((y + 1) * a >> 8) & 255) << k
    return out | 0xFF000000 if solid else out
def pixel(s: int, d: int, flags: int, solid: bool, source_alpha: bool, fade: int, key: int) -> int:
    if key >= 0 and s & 0xFFFFFF == key: return d
    if flags == 17: return premultiplied(s, d, solid)
    if flags == 18 or flags == 0 and (source_alpha or fade < 255): return over(s, d, solid, fade)
    if flags: return by_mode(s, d, flags, solid)
    return s | 0xFF000000 if solid else s

# Colours of which many are empty or opaque, with a few that are the same
def colour(rnd: random.Random, alpha: bool) -> int:
    a = 255 if not alpha else rnd.choice([0, 0, 255, 255, 1, 254, rnd.randrange(256)])
    return a << 24 | rnd.choice([0x102030, 0xFFFFFF, 0, rnd.randrange(1 << 24)])
def noise(rnd: random.Random, w: int, h: int, alpha: bool) -> Surface:
    s = Surface((w, h), pygame.SRCALPHA if alpha else 0)
    run = 0
    v = 0
    for i in range(w * h):              # pieces of one colour, as in sprites
        if run == 0: run, v = rnd.choice([1, 1, 2, 9, 40]), colour(rnd, alpha)
        run -= 1
        s._px[i] = u32(v)
    return s
def same(a: Surface, px: list[u32], what: str):
    for i in range(len(px)):
        if a._px[i] != px[i]: raise AssertionError(f"{what}: pixel {i % a.width}, {i // a.width} is {int(a._px[i]):08X}, not {int(px[i]):08X}")

test "blit with all flags, alpha, keys and clips":
    rnd = random.Random(5)
    for round_ in range(700):
        w, h, sw, sh = rnd.randrange(1, 70), rnd.randrange(1, 12), rnd.randrange(1, 60), rnd.randrange(1, 12)
        solid, source_alpha = rnd.random() < 0.5, rnd.random() < 0.7
        d, s = noise(rnd, w, h, not solid), noise(rnd, sw, sh, source_alpha)
        flags = rnd.choice([0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 17, 18])
        fade = rnd.choice([255, 255, 0, 1, 100, 254])
        if rnd.random() < 0.3: s.set_colorkey((0x10, 0x20, 0x30))
        s.set_alpha(fade)
        if rnd.random() < 0.3: d.set_clip(Rect(rnd.randrange(w), rnd.randrange(h), rnd.randrange(1, 40), rnd.randrange(1, 9)))
        x, y = rnd.randrange(-20, w + 3), rnd.randrange(-5, h + 2)
        c, want, before = d.get_clip(), d._px.copy(), d._px.copy()
        for v in range(sh):
            for u in range(sw):
                if c.x <= x + u < c.x + c.w and c.y <= y + v < c.y + c.h:
                    i = (y + v) * w + x + u
                    want[i] = u32(pixel(int(s._px[v * sw + u]), int(before[i]), flags, solid, source_alpha, fade if flags in (0, 18) else 255, s._key))
        d.blit(s, (x, y), None, flags)
        same(d, want, f"round {round_}: {sw}x{sh} on {w}x{h} at {x}, {y}, flags {flags}, solid {solid}, alpha {source_alpha}, fade {fade}, key {s._key}")

test "fill with all flags":
    rnd = random.Random(6)
    for round_ in range(400):
        w, h = rnd.randrange(1, 70), rnd.randrange(1, 9)
        solid = rnd.random() < 0.5
        d = noise(rnd, w, h, not solid)
        r = Rect(rnd.randrange(-9, w), rnd.randrange(-3, h), rnd.randrange(1, 80), rnd.randrange(1, 9)) if rnd.random() < 0.7 else Rect(0, 0, w, h)
        c, flags = colour(rnd, True), rnd.choice([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 17, 18])
        want = d._px.copy()
        for i in range(w * h):
            if r.x <= i % w < r.x + r.w and r.y <= i // w < r.y + r.h: want[i] = u32(pixel(c, int(want[i]), flags, solid, False, 255, -1))
        d.fill(pygame.Color(u32(c)), r, flags)
        same(d, want, f"round {round_}: {r} on {w}x{h}, colour {c:08X}, flags {flags}, solid {solid}")

test "letters":
    rnd = random.Random(7)
    for round_ in range(400):
        w, h, gw, gh = rnd.randrange(20, 60), rnd.randrange(8, 20), rnd.randrange(1, 40), rnd.randrange(1, 9)
        solid = rnd.random() < 0.5
        d = noise(rnd, w, h, not solid)
        glyph = [u8(rnd.choice([0, 0, 255, rnd.randrange(256)])) for _ in range(gw * gh)]
        n, m = min(gw, w), min(gh, h)
        x, y, c = rnd.randrange(w - n + 1), rnd.randrange(h - m + 1), colour(rnd, True)
        want = d._px.copy()
        for v in range(m):
            for u in range(n):
                a = int(glyph[v * gw + u]) * (c >> 24) // 255
                i = (y + v) * w + x + u
                if a: want[i] = u32(over(c & 0xFFFFFF | a << 24, int(want[i]), solid, 255))
        _pixels.stamp(d._px, y * w + x, w, glyph, 0, gw, n, m, u32(c), solid)
        same(d, want, f"round {round_}: {n}x{m} at {x}, {y} on {w}x{h}, colour {c:08X}, solid {solid}")

test "copies and bytes":
    rnd = random.Random(8)
    for round_ in range(150):
        w, h = rnd.randrange(1, 50), rnd.randrange(1, 9)
        big = noise(rnd, w + 5, h + 2, True)
        s = big.subsurface((rnd.randrange(6), rnd.randrange(3), w, h)) if rnd.random() < 0.5 else noise(rnd, w, h, True)
        px = [s._px[s._o + y * s._p + x] for y in range(h) for x in range(w)]
        same(s.copy(), px, "copy")
        same(s.convert_alpha(), px, "convert_alpha")
        same(s.convert(), [v | 0xFF000000 for v in px], "convert")
        for fmt in ("RGBA", "RGB", "BGRA", "ARGB"):
            if fmt == "ARGB": continue
            b = pygame.image.tobytes(s, fmt)
            n = len(fmt)
            r, a = fmt.find("R"), fmt.find("A")
            for i, v in enumerate(px): assert int(b[i * n + r]) == int(v) >> 16 & 255 and int(b[i * n + 1]) == int(v) >> 8 & 255 and (a < 0 or int(b[i * n + a]) == int(v) >> 24), fmt
            same(pygame.image.frombytes(b, (w, h), fmt), [v | 0xFF000000 if a < 0 else v for v in px], f"frombytes {fmt}")

test "masks":
    rnd = random.Random(9)
    for round_ in range(300):
        def shape(alpha: bool) -> Surface: return noise(rnd, rnd.randrange(1, 200), rnd.randrange(1, 12), alpha)
        s, t = shape(True), shape(True)
        limit = rnd.choice([127, 0, 254, 255])
        if rnd.random() < 0.3: s.set_colorkey((0x10, 0x20, 0x30))
        a, b = mask.from_surface(s, limit), mask.from_surface(t)
        for y in range(s.height):
            for x in range(s.width):
                v = int(s._px[y * s.width + x])
                assert a.get_at((x, y)) == int(v & 0xFFFFFF != 0x102030 if s._key >= 0 else v >> 24 > limit), f"from_surface {x}, {y}"
        assert a.count() == sum([a.get_at((x, y)) for y in range(s.height) for x in range(s.width)])
        dx, dy = rnd.randrange(-t.width - 2, s.width + 3), rnd.randrange(-t.height - 1, s.height + 2)
        n, first = 0, (-1, -1)
        for y in range(max(0, dy), min(s.height, dy + t.height)):
            for x in range(max(0, dx), min(s.width, dx + t.width)):
                if a.get_at((x, y)) and b.get_at((x - dx, y - dy)):
                    if n == 0: first = (x, y)
                    n += 1
        assert a.overlap_area(b, (dx, dy)) == n, f"overlap_area at {dx}, {dy}: {a.overlap_area(b, (dx, dy))}, not {n}"
        assert (a.overlap(b, (dx, dy)) ?? (-1, -1)) == first, f"overlap at {dx}, {dy}"
        both, more, less = a.overlap_mask(b, (dx, dy)), a.copy(), a.copy()
        more.draw(b, (dx, dy))
        less.erase(b, (dx, dy))
        assert (both.count(), more.count(), less.count()) == (n, a.count() + len([0 for y in range(t.height) for x in range(t.width) if b.get_at((x, y)) and 0 <= x + dx < s.width and 0 <= y + dy < s.height]) - n, a.count() - n)
        if n: assert both.get_at(first) == 1 and less.get_at(first) == 0
test "masks beside each other and without pixels":
    a = mask.Mask((70, 9), True)
    for size in [(0, 0), (0, 5), (5, 0), (1, 1), (64, 9), (65, 9), (200, 3)]:
        b = mask.Mask(size, True)
        for dx in [-(1 << 40), -1000, -200, -65, -64, -1, 0, 1, 63, 64, 69, 70, 1000, 1 << 40]:
            for dy in [-1000, -9, 0, 8, 9, 1 << 40]:
                w, h = max(min(70, dx + size[0]) - max(0, dx), 0), max(min(9, dy + size[1]) - max(0, dy), 0)
                assert a.overlap_area(b, (dx, dy)) == w * h == a.overlap_mask(b, (dx, dy)).count()
                assert a.overlap(b, (dx, dy)) == (None if w * h == 0 else (max(0, dx), max(0, dy)))

# ---------------------------------------------------------------- changes of size and blurs, as an ordinary program would write them

# For each new pixel the old ones that it covers, and how much of each (the sum is 4096)
def shares(old: int, new: int) -> (list[int], list[f32], int):
    k = old / new
    n = math.ceil(max(k, 1.0)) + 1
    at, much = [0] * (new * n), [f32(0)] * (new * n)
    for i in range(new):
        part, first, rest = [0.0] * n, 0, 4096
        if k <= 1.0:
            c = (i + 0.5) * k - 0.5
            first = math.floor(c)
            part[0], part[1] = 1 - (c - first), c - first
        else:
            a, b = i * k, (i + 1) * k
            first = int(a)
            for j in range(n): part[j] = max(min(b, first + j + 1.0) - max(a, float(first + j)), 0.0) / k
        for j in range(n):
            v = min(int(part[j] * 4096 + 0.5), rest) if j < n - 1 else rest
            rest -= v
            at[i * n + j], much[i * n + j] = min(max(first + j, 0), old - 1), f32(v)
    return at, much, n
def smooth(src: list[u32], sw: int, sh: int, w: int, h: int) -> list[u32]:
    px, pw, pn = shares(sw, w)
    qy, qw, qn = shares(sh, h)
    rows = [f32(0)] * (sh * w * 4)
    for y in range(sh):
        for x in range(w):
            t = [f32(0)] * 4
            for j in range(x * pn, x * pn + pn):
                v = src[y * sw + px[j]]
                f = pw[j] * f32(v >> 24)
                t[3] += f
                for c in range(3): t[c] += f * f32(v >> 8 * c & 255)
            for c in range(4): rows[(y * w + x) * 4 + c] = t[c]
    out = [u32(0)] * (w * h)
    for y in range(h):
        for x in range(w):
            t = [f32(0)] * 4
            for j in range(y * qn, y * qn + qn):
                for c in range(4): t[c] += qw[j] * rows[(qy[j] * w + x) * 4 + c]
            if t[3] > 0: out[y * w + x] = u32(int(t[3] / 16777216 + 0.5) << 24 | sum([min(int(t[c] / t[3] + 0.5), 255) << 8 * c for c in range(3)]))
    return out
def blurred(src: list[u32], w: int, h: int, weights: list[float], repeat: bool) -> list[u32]:
    f, n = [f32(v / sum(weights)) for v in weights], len(weights) // 2
    a = src.copy()
    for way in range(2):
        b = [u32(0)] * (w * h)
        for y in range(h):
            for x in range(w):
                t = [f32(0)] * 4
                for k in range(-n, n + 1):
                    u, v = (x + k, y) if way == 0 else (x, y + k)
                    if not repeat and (u < 0 or v < 0 or u >= w or v >= h): continue
                    p = a[min(max(v, 0), h - 1) * w + min(max(u, 0), w - 1)]
                    for c in range(4): t[c] += f[k + n] * f32(p >> 8 * c & 255)
                b[y * w + x] = u32(sum([int(t[c] + 0.5) << 8 * c for c in range(4)]))
        a = b
    return a
test "smoothscale and blurs":
    rnd = random.Random(10)
    for round_ in range(120):
        w, h = rnd.randrange(1, 30), rnd.randrange(1, 20)
        s = noise(rnd, w, h, True)
        W, H = rnd.randrange(1, 60), rnd.randrange(1, 40)
        same(transform.smoothscale(s, (W, H)), smooth(s._px, w, h, W, H), f"round {round_}: smoothscale {w}x{h} to {W}x{H}")
        n, repeat = rnd.randrange(0, 5), rnd.random() < 0.6
        same(transform.box_blur(s, n, repeat), blurred(s._px, w, h, [1.0] * (2 * n + 1), repeat), f"round {round_}: box_blur {n} of {w}x{h}, {repeat}")
        if n > 0: same(transform.gaussian_blur(s, n, repeat), blurred(s._px, w, h, [math.exp(-0.5 * (i / (n / 2)) ** 2) for i in range(-n, n + 1)], repeat), f"round {round_}: gaussian_blur {n} of {w}x{h}, {repeat}")

# PIL: whole numbers with 22 bits behind the point, first along the rows and then down the columns (the other way round when that is much less work)
def triangle(x: float) -> float: return max(1.0 - abs(x), 0.0)
def pil_weights(size: int, new: int) -> (list[int], list[list[int]]):
    scale = size / new
    wide = max(scale, 1.0)
    first: list[int] = []
    ks: list[list[int]] = []
    for x in range(new):
        center = (x + 0.5) * scale
        a = max(int(center - wide + 0.5), 0)
        f = [triangle((i - center + 0.5) * (1.0 / wide)) for i in range(a, min(int(center + wide + 0.5), size))]
        total = sum(f)
        first.append(a)
        ks.append([int(v / total * 4194304.0 + 0.5) for v in f])
    return first, ks
def lines(p: list[u8], w: int, h: int, n: int, new: int, along: bool) -> list[u8]:
    first, ks = pil_weights(w if along else h, new)
    W, H = (new, h) if along else (w, new)
    out: list[u8] = []
    for y in range(H):
        for x in range(W):
            for c in range(n):
                k = x if along else y
                t = 1 << 21
                for j in range(len(ks[k])): t += ks[k][j] * int(p[((y if along else first[k] + j) * w + (first[k] + j if along else x)) * n + c])
                out.append(u8(min(max(t >> 22, 0), 255)))
    return out
test "PIL: sizes and channels":
    rnd = random.Random(12)
    for round_ in range(150):
        mode = rnd.choice(["L", "RGB"])
        n, w, h = len(mode), rnd.randrange(1, 30), rnd.randrange(1, 20)
        b = [u8(rnd.choice([0, 255, rnd.randrange(256)])) for _ in range(w * h * n)]
        W, H = rnd.randrange(1, 60), rnd.randrange(1, 40)
        got, want = Image.frombytes(mode, (w, h), b).resize((W, H), Image.BILINEAR).tobytes(), b
        if W > w and H < h:
            want = lines(want, w, h, n, H, False)
            want = lines(want, w, H, n, W, True)
        else:
            if W != w: want = lines(want, w, h, n, W, True)
            if H != h: want = lines(want, W, h, n, H, False)
        assert got == want, f"round {round_}: {mode} {w}x{h} to {W}x{H}"
        c = [u8(rnd.randrange(256)) for _ in range(w * h * 4)]
        im = Image.frombytes("RGBA", (w, h), c)
        assert im.convert("RGB").tobytes() == [v for i, v in enumerate(c) if i % 4 != 3]
        grey = [u8(int(c[i]) * 19595 + int(c[i + 1]) * 38470 + int(c[i + 2]) * 7471 + 0x8000 >> 16) for i in range(0, len(c), 4)]
        assert im.convert("L").tobytes() == grey and im.convert("RGB").convert("L").tobytes() == grey
        both = im.convert("LA").tobytes()
        assert both[0::2] == grey and both[1::2] == c[3::4]
