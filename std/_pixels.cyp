# Loops over pixels and rows of numbers, for pygame (surfaces, letters, masks, changes of size) and PIL. A pixel is a u32, 0xAARRGGBB; that of a surface without
# alpha has always AA = FF. Rectangles have been cut to the surfaces by the callers; q and p are places in the lists, dp and sp the way from one row to the next.
#
# Everything is plain Cypra: loops over lists of sized numbers, of which the compiler makes vectors, also a version for processors with AVX2. (Until December 2026
# these loops were C, pixels.h. tests/std/test_pixels.cyp holds them against a reference written the natural way.)
#
# How s is put over d: pygame's ((d << 8) + (s - d) * a + s) >> 8 is (s * (a + 1) + d * (256 - a)) >> 8. The sum is at most 255 * 257 = 65535 and needs 16 bits:
# red and blue of a pixel are computed where they stand, alpha and green after a shift by 8. A source pixel without alpha changes nothing at all.
# The operators +% -% *% are used where a number cannot become too large, as a test for that would forbid the C compiler to use vectors.

import bits

# What happens to a pixel: copied; put over the other one by its alpha; computed by a mode; with colours that are multiplied by alpha already; mixed evenly (all with
# the alpha g, both surfaces without alpha)
COPY = 0
OVER = 1
MODE = 2
PRE = 3
EVEN = 4

# A pixel as four numbers, for changes of size and blurs. As one value it is also what the C compiler makes the best vectors of
struct Four:
    b: f32
    g: f32
    r: f32
    a: f32
    @inline
    def __add__(self, o: Four) -> Four: return Four(self.b + o.b, self.g + o.g, self.r + o.r, self.a + o.a)
    @inline
    def __mul__(self, f: f32) -> Four: return Four(self.b * f, self.g * f, self.r * f, self.a * f)
def fours(n: int) -> list[Four]: return [Four(f32(0), f32(0), f32(0), f32(0))] * n

# n pixels whose content does not matter yet: everything is written before anybody reads it
def room(n: int) -> list[u32]: return [u32(0)] * n

# ---------------------------------------------------------------- pixels

# x / 255 for x up to 255 * 255
@inline
def _by255(x: u32) -> u32: return x +% 1 +% (x >> 8) >> 8
# s * f + d * g on all four channels, the upper 8 bits of each sum
@inline
def _mixed(s: u32, d: u32, f: u32, g: u32) -> u32:
    lo = (s & 0xFF00FF) *% f +% (d & 0xFF00FF) *% g >> 8 & 0xFF00FF
    hi = (s >> 8 & 0xFF00FF) *% f +% (d >> 8 & 0xFF00FF) *% g & 0xFF00FF00
    return lo | hi
# Bytes added and taken away without a carry into the next one
@inline
def _plus4(a: u32, b: u32) -> u32: return ((a & 0x7F7F7F7F) +% (b & 0x7F7F7F7F)) ^ ((a ^ b) & 0x80808080)
@inline
def _minus4(a: u32, b: u32) -> u32: return ((a | 0x80808080) -% (b & 0x7F7F7F7F)) ^ ((a ^ ~b) & 0x80808080)

# One pixel each: s over d. (One helper for everything that happens to a pixel, not several in the loop: see build/game/bench2d/lab/helpers.cyp)
@inline
def _over_solid(s: u32, d: u32) -> u32:
    f = (s >> 24) +% 1
    return _mixed(s, d, f, 257 -% f) | 0xFF000000
@inline
def _over_alpha(s: u32, d: u32) -> u32:
    a = s >> 24
    b = d >> 24
    both = _mixed(s, d, a +% 1, 256 -% a) & 0xFFFFFF | a +% b -% _by255(a *% b) << 24
    alone = s if a != 0 else d
    return both if b != 0 else alone
@inline
def _less(s: u32, g: u32) -> u32: return s & 0xFFFFFF | _by255((s >> 24) *% g) << 24
@inline
def _premultiplied(s: u32, d: u32) -> u32:
    a = s >> 24
    lo = ((d & 0xFF00FF) +% 0x10001) *% a >> 8 & 0xFF00FF
    hi = ((d >> 8 & 0xFF00FF) +% 0x10001) *% a & 0xFF00FF00
    return _minus4(_plus4(s, d), lo | hi)
# Four channels, each by f; and only the three colours: then the alpha of d stays
@inline
def _four(s: u32, d: u32, f) -> u32: return f(s & 255, d & 255) | f(s >> 8 & 255, d >> 8 & 255) << 8 | f(s >> 16 & 255, d >> 16 & 255) << 16 | f(s >> 24, d >> 24) << 24
@inline
def _three(s: u32, d: u32, f) -> u32: return f(s & 255, d & 255) | f(s >> 8 & 255, d >> 8 & 255) << 8 | f(s >> 16 & 255, d >> 16 & 255) << 16 | d & 0xFF000000

# All pixels of a rectangle: rows and columns in one nest, and the place in one expression, so that the compiler tests it once in front of both and not in every
# row (16 x 16 pixels: twice as fast). A search for pixels that are empty or opaque costs more than it saves: the plain loop is faster also for sprites
@inline
def _all(dst: list[u32], q: int, dp: int, src: list[u32], p: int, sp: int, w: int, h: int, f):
    for y in range(h):
        for i in range(w): dst[q + y * dp + i] = f(src[p + y * sp + i], dst[q + y * dp + i])
# The same with one colour in place of a picture
@inline
def _dyed(dst: list[u32], q: int, dp: int, s: u32, w: int, h: int, f):
    for y in range(h):
        for i in range(w): dst[q + y * dp + i] = f(s, dst[q + y * dp + i])
# mode: 1 ... 5 keep the alpha of d, 6 ... 9 and 16 do the same with all four: sum, difference, product, the smaller one, the larger one. run: _all or _dyed with
# everything but the last argument
@inline
def _by_mode(mode: int, run):
    if mode == 1: run(lambda s, d: _three(s, d, lambda x, y: min(x +% y, 255)))
    elif mode == 2: run(lambda s, d: _three(s, d, lambda x, y: y -% min(x, y)))
    elif mode == 3: run(lambda s, d: _three(s, d, lambda x, y: x *% y +% 255 >> 8))
    elif mode == 4: run(lambda s, d: _three(s, d, lambda x, y: min(x, y)))
    elif mode == 5: run(lambda s, d: _three(s, d, lambda x, y: max(x, y)))
    elif mode == 6: run(lambda s, d: _four(s, d, lambda x, y: min(x +% y, 255)))
    elif mode == 7: run(lambda s, d: _four(s, d, lambda x, y: y -% min(x, y)))
    elif mode == 8: run(lambda s, d: _four(s, d, lambda x, y: x *% y +% 255 >> 8))
    elif mode == 9: run(lambda s, d: _four(s, d, lambda x, y: min(x, y)))
    else: run(lambda s, d: _four(s, d, lambda x, y: max(x, y)))
def _set_alpha(dst: list[u32], q: int, dp: int, w: int, h: int):
    for y in range(h):
        for i in range(w): dst[q + y * dp + i] |= 0xFF000000
def _faded(dst: list[u32], q: int, dp: int, src: list[u32], p: int, sp: int, w: int, h: int, solid: bool, g: u32):
    # (plain loops where a pixel needs a number from outside)
    if solid:
        for y in range(h):
            for i in range(w): dst[q + y * dp + i] = _over_solid(_less(src[p + y * sp + i], g), dst[q + y * dp + i])
    else:
        for y in range(h):
            for i in range(w): dst[q + y * dp + i] = _over_alpha(_less(src[p + y * sp + i], g), dst[q + y * dp + i])
def _even(dst: list[u32], q: int, dp: int, src: list[u32], p: int, sp: int, w: int, h: int, g: u32):
    f = g +% 1
    e = 256 -% g
    for y in range(h):
        for i in range(w): dst[q + y * dp + i] = _mixed(src[p + y * sp + i], dst[q + y * dp + i], f, e) | 0xFF000000
def _keyed(dst: list[u32], q: int, dp: int, src: list[u32], p: int, sp: int, w: int, h: int, key: u32, on: u32):
    for y in range(h):
        for i in range(w):
            s = src[p + y * sp + i]
            d = dst[q + y * dp + i]
            dst[q + y * dp + i] = d if s & 0xFFFFFF == key else s | on
# A rectangle of w x h pixels from one list to another. solid: the target has no alpha; g: alpha of the whole picture; key: a colour that is left out, or -1; mode: that
# of BLEND_RGBA_... The two rectangles must not overlap, except for COPY without a key
def blit(dst: list[u32], q: int, dp: int, src: list[u32], p: int, sp: int, w: int, h: int, kind: int, mode: int, solid: bool, g: int, key: int):
    if w <= 0 or h <= 0: return
    if kind == COPY:
        if key >= 0: _keyed(dst, q, dp, src, p, sp, w, h, u32(key), 0xFF000000 if solid else 0)
        elif dst is not src:
            for y in range(h):
                for i in range(w): dst[q + y * dp + i] = src[p + y * sp + i]
        else:                               # inside of one list the rectangles may overlap: from the last row up when the target lies behind the source
            for j in range(h):
                y = h - 1 - j if q > p else j
                a = q + y * dp
                b = p + y * sp
                dst[a:a + w] = src[b:b + w]
        return
    if key >= 0:                            # rare: computed as if there were no key, then the old pixels come back
        old = room(w * h)
        blit(old, 0, w, dst, q, dp, w, h, COPY, 0, False, 255, -1)
        blit(dst, q, dp, src, p, sp, w, h, kind, mode, solid, g, -1)
        k = u32(key)
        for y in range(h):
            for i in range(w): dst[q + y * dp + i] = old[y * w + i] if src[p + y * sp + i] & 0xFFFFFF == k else dst[q + y * dp + i]
        return
    if kind == OVER:
        if g < 255: _faded(dst, q, dp, src, p, sp, w, h, solid, u32(g))
        elif solid: _all(dst, q, dp, src, p, sp, w, h, lambda s, d: _over_solid(s, d))
        else: _all(dst, q, dp, src, p, sp, w, h, lambda s, d: _over_alpha(s, d))
        return
    if kind == EVEN:
        _even(dst, q, dp, src, p, sp, w, h, u32(g))
        return
    if kind == PRE: _all(dst, q, dp, src, p, sp, w, h, lambda s, d: _premultiplied(s, d))
    else: _by_mode(mode, lambda f: _all(dst, q, dp, src, p, sp, w, h, f))
    if solid and (kind == PRE or mode > 5): _set_alpha(dst, q, dp, w, h)       # (a mode that keeps the alpha of d keeps AA = FF)
# The same pixels with AA = FF, into w * h pixels without gaps
def opaque(dst: list[u32], src: list[u32], p: int, sp: int, w: int, h: int):
    for y in range(h):
        for i in range(w): dst[y * w + i] = src[p + y * sp + i] | 0xFF000000
def fill(dst: list[u32], q: int, dp: int, w: int, h: int, color: u32):
    if w <= 0: return
    if dp == w: w, h = w * h, min(h, 1)
    for y in range(h):
        for i in range(w): dst[q + y * dp + i] = color
def fill_mode(dst: list[u32], q: int, dp: int, w: int, h: int, color: u32, kind: int, mode: int, solid: bool):
    if w <= 0 or h <= 0: return
    if dp == w: w, h = w * h, 1
    if kind == OVER and solid: _dyed(dst, q, dp, color, w, h, lambda s, d: _over_solid(s, d))
    elif kind == OVER: _dyed(dst, q, dp, color, w, h, lambda s, d: _over_alpha(s, d))
    elif kind == PRE: _dyed(dst, q, dp, color, w, h, lambda s, d: _premultiplied(s, d))
    else: _by_mode(mode, lambda f: _dyed(dst, q, dp, color, w, h, f))
    if solid and (kind == PRE or kind == MODE and mode > 5): _set_alpha(dst, q, dp, w, h)
# A colour through a mask of one byte per pixel: letters
def stamp(dst: list[u32], q: int, dp: int, mask: list[u8], p: int, mp: int, w: int, h: int, color: u32, solid: bool):
    rgb = color & 0xFFFFFF
    ca = color >> 24
    # first the letter as pixels, then it is put over the picture: bytes that become 32 bits in the same loop as the blend get no vectors from gcc 13
    n = w * h
    letter = [u32(0)] * n
    for y in range(h):
        for i in range(w): letter[y * w + i] = u32(mask[p + y * mp + i])
    for i in range(n): letter[i] = rgb | _by255(letter[i] *% ca) << 24
    if solid: _all(dst, q, dp, letter, 0, w, w, h, lambda s, d: _over_solid(s, d))
    else: _all(dst, q, dp, letter, 0, w, w, h, lambda s, d: _over_alpha(s, d))

# ---------------------------------------------------------------- bytes

@inline
def _unpack(dst: list[u32], a: int, src: list[u8], b: int, w: int, n: int, r: int, blue: int, on: u32):
    for x in range(w):
        i = b + x * n
        v = u32(src[i + r]) << 16 | u32(src[i + 1]) << 8 | u32(src[i + blue]) | on
        dst[a + x] = v | u32(src[i + 3]) << 24 if n == 4 else v
# RGB(A) bytes, or with swap BGR(A), to pixels and back; flip: the rows from bottom to top
def from_bytes(dst: list[u32], src: list[u8], w: int, h: int, n: int, pitch: int, swap: bool, flip: bool, solid: bool):
    on = u32(0xFF000000 if solid or n == 3 else 0)
    for y in range(h):
        b = (h - 1 - y if flip else y) * pitch
        if n == 4 and swap: _unpack(dst, y * w, src, b, w, 4, 2, 0, on)
        elif n == 4: _unpack(dst, y * w, src, b, w, 4, 0, 2, on)
        elif swap: _unpack(dst, y * w, src, b, w, 3, 2, 0, on)
        else: _unpack(dst, y * w, src, b, w, 3, 0, 2, on)
@inline
def _pack(dst: list[u8], a: int, src: list[u32], b: int, w: int, n: int, r: int, blue: int):
    for x in range(w):
        v = src[b + x]
        i = a + x * n
        dst[i + r] = u8(v >> 16 & 255)
        dst[i + 1] = u8(v >> 8 & 255)
        dst[i + blue] = u8(v & 255)
        if n == 4: dst[i + 3] = u8(v >> 24)
def to_bytes(dst: list[u8], src: list[u32], p: int, sp: int, w: int, h: int, n: int, swap: bool, flip: bool):
    for y in range(h):
        b = p + (h - 1 - y if flip else y) * sp
        a = y * w * n
        if n == 4 and swap: _pack(dst, a, src, b, w, 4, 2, 0)
        elif n == 4: _pack(dst, a, src, b, w, 4, 0, 2)
        elif swap: _pack(dst, a, src, b, w, 3, 2, 0)
        else: _pack(dst, a, src, b, w, 3, 0, 2)
@inline
def _grey(s: list[u8], out: list[u8], count_: int, n: int, m: int):
    for i in range(count_):
        v = u32(s[n * i]) *% 19595 +% u32(s[n * i + 1]) *% 38470 +% u32(s[n * i + 2]) *% 7471 +% 0x8000
        out[m * i] = u8(v >> 16 & 255)
# RGBA to RGB (m 3), or the grey of RGB(A) into every m-th byte
def channels(s: list[u8], out: list[u8], count_: int, n: int, m: int):
    if m == 3:
        for i in range(count_):
            out[3 * i] = s[4 * i]
            out[3 * i + 1] = s[4 * i + 1]
            out[3 * i + 2] = s[4 * i + 2]
    elif n == 3 and m == 1: _grey(s, out, count_, 3, 1)
    elif n == 3: _grey(s, out, count_, 3, 2)
    elif m == 1: _grey(s, out, count_, 4, 1)
    else: _grey(s, out, count_, 4, 2)

# ---------------------------------------------------------------- masks

# Masks: 64 pixels in a word. How many bits are set; how many a (aw words per row, ah rows) and b, which lies at (dx, dy) on it, have in common
def count(bits: list[u64]) -> int:
    n = 0
    for v in bits: n += v.bit_count()
    return n
def common(a: list[u64], aw: int, ah: int, b: list[u64], bw: int, bh: int, dx: int, dy: int) -> int:
    if bw == 0: return 0
    m, sh = dx >> 6, dx & 63
    up = 64 - sh
    # in the middle each word meets two words of the other one, at its ends only one
    first, last = max(m + 1, 0) if sh else max(m, 0), min(aw, m + bw)
    n = 0
    for y in range(max(0, dy), min(ah, dy + bh)):
        p = y * aw
        q = (y - dy) * bw - m
        if sh:
            if 0 <= m < aw: n += (a[p + m] & b[q + m] << sh).bit_count()
            if 0 <= m + bw < aw: n += (a[p + m + bw] & b[q + m + bw - 1] >> up).bit_count()
            for i in range(first, last): n += (a[p + i] & (b[q + i] << sh | b[q + i - 1] >> up)).bit_count()
        else:
            for i in range(first, last): n += (a[p + i] & b[q + i]).bit_count()
    return n
# Sets the bits (all are 0) of the pixels with an alpha of at least `least`, or of another colour than key (-1: none)
def solid_bits(px: list[u32], p: int, sp: int, w: int, h: int, least: int, key: int, bits: list[u64]):
    words = (w + 63) // 64
    bit = [u32(1) << k for k in range(32)]
    k = u32(max(key, 0))
    low = u32(least)
    for y in range(h):
        o = p + y * sp
        for x in range(0, w, 32):               # 32 pixels make half of a word
            n = min(w - x, 32)
            half = u32(0)
            if key >= 0:
                for i in range(n): half |= (0 -% u32(px[o + x + i] & 0xFFFFFF != k)) & bit[i]
            else:
                for i in range(n): half |= (0 -% u32(px[o + x + i] >> 24 >= low)) & bit[i]
            bits[y * words + (x >> 6)] |= u64(half) << (x & 32)

# ---------------------------------------------------------------- rows of numbers

# w pixels as numbers, the colours multiplied by alpha if `times`; and back, rounded, divided by alpha if `by_alpha`
def numbers(px: list[u32], p: int, out: list[Four], q: int, w: int, times: bool):
    if times:
        for x in range(w):
            v = px[p + x]
            a = v >> 24
            out[q + x] = Four(f32((v & 255) *% a), f32((v >> 8 & 255) *% a), f32((v >> 16 & 255) *% a), f32(a))
    else:
        for x in range(w):
            v = px[p + x]
            out[q + x] = Four(f32(v & 255), f32(v >> 8 & 255), f32(v >> 16 & 255), f32(v >> 24))
# The whole number below y, for 0 <= y < 2 ** 23, without the test that i32(y) makes (it can raise, and a loop that can raise gets no vectors). At 2 ** 23 the
# numbers of f32 are 1 apart: y + 2 ** 23 is rounded to a whole one, which stands in its lower bits; when that was upwards, it is one too large
@inline
def _whole(y: f32) -> u32:
    m = y + 8388608.0
    return bits.f32_bits(m) -% 0x4B000000 -% u32(m - 8388608.0 > y)
def rounded(x: list[Four], px: list[u32], q: int, w: int, by_alpha: bool, whole: f32):
    # in steps, each a loop of its own over all numbers: together they would get no vectors
    t = [u32(0)] * (4 * w)
    if by_alpha:
        y = [f32(0)] * (4 * w)
        for i in range(w):
            v = x[i]
            d = v.a if v.a > 0 else f32(1)
            y[4 * i] = v.b / d
            y[4 * i + 1] = v.g / d
            y[4 * i + 2] = v.r / d
            y[4 * i + 3] = v.a / whole
        for i in range(4 * w): t[i] = min(_whole(y[i] + 0.5), 255)
    else:
        for i in range(w):
            v = x[i]
            t[4 * i] = _whole(v.b + 0.5)
            t[4 * i + 1] = _whole(v.g + 0.5)
            t[4 * i + 2] = _whole(v.r + 0.5)
            t[4 * i + 3] = _whole(v.a + 0.5)
    for i in range(w): px[q + i] = t[4 * i + 3] << 24 | t[4 * i + 2] << 16 | t[4 * i + 1] << 8 | t[4 * i]
# Each new pixel is the sum of n old ones; at[] tells which, k[] how much of each
def taps(s: list[Four], at: list[i32], k: list[f32], n: int, w: int, out: list[Four]):
    if n == 2:                                  # bigger: between two neighbours
        for x in range(w): out[x] = s[int(at[2 * x])] * k[2 * x] + s[int(at[2 * x + 1])] * k[2 * x + 1]
        return
    for x in range(w):
        t = s[int(at[x * n])] * k[x * n]
        for j in range(x * n + 1, x * n + n): t = t + s[int(at[j])] * k[j]
        out[x] = t
# out[i] += s[p + i] * f for n pixels, or = if it is the first one
def more(out: list[Four], s: list[Four], p: int, n: int, f: f32, first: bool):
    if first:
        for i in range(n): out[i] = s[p + i] * f
    else:
        for i in range(n): out[i] = out[i] + s[p + i] * f
# A sum with 22 bits behind the point, as a byte
@inline
def _rounded_byte(v: i32) -> u8: return u8(min(max(v >> 22, 0), 255))
# For PIL, bytes and whole numbers, n bytes per pixel. Pixel x is the sum of count[x] pixels from first[x] on; its weights, with 22 bits behind the point, begin at k[x * most]
def across(s: list[u8], p: int, first: list[int], count_: list[int], k: list[i32], most: int, w: int, n: int, out: list[u8], q: int):
    # the bytes of the row as 32 bits once, in front of all weights
    size = (first[w - 1] + count_[w - 1]) * n
    line = [i32(0)] * (size + 4)
    for i in range(size): line[i] = i32(s[p + i])
    if n > 2:                                   # of three channels the fourth sum is thrown away
        for x in range(w):
            o = x * most
            i = first[x] * n
            a = b = c = d = i32(1 << 21)
            for j in range(count_[x]):
                f = k[o + j]
                m = i + j * n
                a = a +% line[m] *% f
                b = b +% line[m + 1] *% f
                c = c +% line[m + 2] *% f
                d = d +% line[m + 3] *% f
            m = q + x * n
            out[m] = _rounded_byte(a)
            out[m + 1] = _rounded_byte(b)
            out[m + 2] = _rounded_byte(c)
            if n == 4: out[m + 3] = _rounded_byte(d)
        return
    for x in range(w):
        o = x * most
        i = first[x] * n
        for c in range(n):
            t = i32(1 << 21)
            for j in range(count_[x]): t = t +% line[i + j * n + c] *% k[o + j]
            out[q + x * n + c] = _rounded_byte(t)
# One new row of `line` bytes as the sum of m old ones; sums: room for as many numbers
def down(s: list[u8], p: int, line: int, k: list[i32], a: int, m: int, sums: list[i32], out: list[u8], q: int):
    for i in range(line): sums[i] = i32(1 << 21)
    for j in range(m):
        f = k[a + j]
        o = p + j * line
        for i in range(line): sums[i] = sums[i] +% i32(s[o + i]) *% f
    for i in range(line): out[q + i] = _rounded_byte(sums[i])
