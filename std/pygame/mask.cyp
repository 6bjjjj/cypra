# pygame.mask: the shape of a picture as bits, for collisions that are exact to the pixel.
#
#     a, b = pygame.mask.from_surface(ship), pygame.mask.from_surface(rock)
#     hit = a.overlap(b, (rock_x - ship_x, rock_y - ship_y))         # the first common pixel, or None

import _pixels
from pygame.rect import Rect
from pygame.color import argb
from pygame.surface import Surface


class Mask:
    width: int
    height: int
    _w: int                         # words of 64 pixels per row
    _bits: list[u64]
    def __init__(self, size, fill: bool = False):
        self.width = int(size[0])
        self.height = int(size[1])
        self._w = (self.width + 63) // 64
        self._bits = [u64(0)] * (self._w * self.height)
        if fill: self.fill()
    def __repr__(self) -> str: return f"<Mask({self.width}x{self.height})>"
    def copy(self) -> Mask:
        m = Mask((self.width, self.height))
        m._bits = self._bits.copy()
        return m
    def get_size(self) -> (int, int): return (self.width, self.height)
    def get_rect(self) -> Rect: return Rect(0, 0, self.width, self.height)
    def _check(self, x: int, y: int):
        if x < 0 or y < 0 or x >= self.width or y >= self.height: raise IndexError(f"{x}, {y} is out of bounds")
    def get_at(self, pos: (int, int)) -> int:
        self._check(pos[0], pos[1])
        return int(self._bits[pos[1] * self._w + pos[0] // 64] >> (pos[0] % 64) & 1)
    def set_at(self, pos: (int, int), value: int = 1):
        self._check(pos[0], pos[1])
        i, b = pos[1] * self._w + pos[0] // 64, u64(1) << (pos[0] % 64)
        self._bits[i] = self._bits[i] | b if value else self._bits[i] & ~b
    def fill(self):
        for y in range(self.height):
            for i in range(self._w): self._bits[y * self._w + i] = self._row_mask(i)
    def _row_mask(self, i: int) -> u64:
        n = self.width - i * 64
        return ~u64(0) if n >= 64 else (u64(1) << n) - u64(1)
    def clear(self):
        for i in range(len(self._bits)): self._bits[i] = 0
    def invert(self):
        for y in range(self.height):
            for i in range(self._w): self._bits[y * self._w + i] = ~self._bits[y * self._w + i] & self._row_mask(i)
    def count(self) -> int: return _pixels.count(self._bits)
    # The 64 pixels of row y from column x on, which may lie outside
    @inline
    def _word(self, x: int, y: int) -> u64:
        i, s = x >> 6, x & 63
        r = self._bits[y * self._w + i] >> s if 0 <= i < self._w else u64(0)
        if s and 0 <= i + 1 < self._w: r |= self._bits[y * self._w + i + 1] << (64 - s)
        return r
    # The first pixel (row by row) that is set in both, when the other one lies at `offset`
    def overlap(self, other: Mask, offset) -> (int, int)?:
        dx, dy = int(offset[0]), int(offset[1])
        a, b, aw, bw = self._bits, other._bits, self._w, other._w
        # word i of a row here meets the words i - m and i - m - 1 of the other one, moved by sh bits
        m, sh = dx >> 6, dx & 63
        first, last = max(m, 0), min(aw, m + bw + 1)
        y0, y1 = max(0, dy), min(self.height, dy + other.height)
        if last <= first: return None           # beside each other
        if last - first == 1:                   # one word per row: most sprites
            p, q = y0 * aw + first, (y0 - dy) * bw + first - m
            right, left = first - m < bw, first > m and sh > 0      # which words of the other one reach into it
            for y in range(y0, y1):
                both = a[p] & ((b[q] << sh if right else u64(0)) | (b[q - 1] >> (64 - sh) if left else u64(0)))
                if both: return (first * 64 + _lowest(both), y)
                p += aw
                q += bw
            return None
        for y in range(y0, y1):
            p, q = y * aw, (y - dy) * bw - m
            before = b[q + first - 1] if first > m else u64(0)
            for i in range(first, last):
                now = b[q + i] if i - m < bw else u64(0)
                both = a[p + i] & (now << sh | before >> (64 - sh) if sh else now)
                if both: return (i * 64 + _lowest(both), y)
                before = now
        return None
    def overlap_area(self, other: Mask, offset) -> int: return _pixels.common(self._bits, self._w, self.height, other._bits, other._w, other.height, int(offset[0]), int(offset[1]))
    def overlap_mask(self, other: Mask, offset) -> Mask:
        m = Mask((self.width, self.height))
        m.draw(other, offset)
        for i in range(len(m._bits)): m._bits[i] &= self._bits[i]
        return m
    # Sets, or with erase() clears, what is set in the other one
    def draw(self, other: Mask, offset):
        dx, dy = int(offset[0]), int(offset[1])
        for y in range(max(0, dy), min(self.height, dy + other.height)):
            for i in range(self._w): self._bits[y * self._w + i] |= other._word(i * 64 - dx, y - dy) & self._row_mask(i)
    def erase(self, other: Mask, offset):
        dx, dy = int(offset[0]), int(offset[1])
        for y in range(max(0, dy), min(self.height, dy + other.height)):
            for i in range(self._w): self._bits[y * self._w + i] &= ~other._word(i * 64 - dx, y - dy)
    def centroid(self) -> (int, int):
        n = sx = sy = 0
        for y in range(self.height):
            for x in range(self.width):
                if self._bits[y * self._w + x // 64] >> (x % 64) & 1:
                    n += 1
                    sx += x
                    sy += y
        return (sx // n, sy // n) if n else (0, 0)
    # The border as a list of points in the order of the clock
    def outline(self, every: int = 1) -> list[(int, int)]:
        out: list[(int, int)] = []
        on = lambda x, y: 0 <= x < self.width and 0 <= y < self.height and self._bits[y * self._w + x // 64] >> (x % 64) & 1 != 0
        first = self.overlap(Mask((self.width, self.height), True), (0, 0))
        if first is None: return out
        way = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
        x, y = first
        d = 7
        for step in range(4 * self.width * self.height + 8):
            if step % every == 0: out.append((x, y))
            found = False
            for k in range(8):
                e = (d + 6 + k) % 8
                if on(x + way[e][0], y + way[e][1]):
                    x += way[e][0]
                    y += way[e][1]
                    d = e
                    found = True
                    break
            if not found or (x, y) == first: break
        return out
    def to_surface(self, surface: Surface? = None, setcolor=(255, 255, 255, 255), unsetcolor=(0, 0, 0, 255), dest=(0, 0)) -> Surface:
        s = surface ?? Surface((self.width, self.height), 0x10000)
        for y in range(self.height):
            for x in range(self.width): s.set_at((dest[0] + x, dest[1] + y), setcolor if self.get_at((x, y)) else unsetcolor)
        return s

# The place of the lowest bit that is set
def _lowest(v: u64) -> int: return (v & (u64(0) -% v)).bit_length() - 1
# Set where the picture is less than half transparent, or not of its colour key
def from_surface(surface: Surface, threshold: int = 127) -> Mask:
    m = Mask((surface.width, surface.height))
    _pixels.solid_bits(surface._px, surface._o, surface._p, surface.width, surface.height, min(max(threshold, -1), 255) + 1, surface._key, m._bits)
    return m
# Set where the colour is closer to `color` than `threshold`
def from_threshold(surface: Surface, color, threshold=(0, 0, 0, 255)) -> Mask:
    c, t = argb(color), argb(threshold)
    m = Mask((surface.width, surface.height))
    for y in range(surface.height):
        for x in range(surface.width):
            v = surface._px[surface._o + y * surface._p + x]
            if all(abs(int(v >> k & 255) - int(c >> k & 255)) <= int(t >> k & 255) for k in (0, 8, 16)): m.set_at((x, y))
    return m
