# pygame.Surface: a picture in memory that can be drawn on.
#
#     s = Surface((200, 100), SRCALPHA)
#     s.fill("navy")
#     s.blit(player, (20, 30))                    # gives the rectangle that has changed
#     s.set_at((0, 0), (255, 0, 0)); s.get_at((0, 0)).r
#
# Every surface has 32 bits per pixel, whatever depth is asked for: with alpha (SRCALPHA, convert_alpha()) or without. The other formats of SDL (palettes, 16 bits) do
# not exist, and lock() and unlock() do nothing. A drawing outside of the surface is cut off, as in Python.

import _pixels
from pygame.rect import Rect, rect_of
from pygame.color import Color, argb
from pygame.constants import SRCALPHA, SRCCOLORKEY


class error(RuntimeError): pass

_COPY = 0
_OVER = 1
_MODE = 2
_PRE = 3
_EVEN = 4                           # two surfaces without alpha, one of them faded

class Surface:
    _px: list[u32]                  # rows of 0xAARRGGBB; a subsurface shares the list
    _o: int = 0                     # place of the first pixel
    _p: int = 0                     # from one row to the next
    width: int = 0
    height: int = 0
    _alpha: bool = False            # has pixels that are transparent
    _fade: int = 255                # alpha of the whole picture
    _key: int = -1                  # colour that is not drawn
    _clip: (int, int, int, int) = (0, 0, 0, 0)          # left, top, right, bottom
    _parent: Surface? = None
    _offset: (int, int) = (0, 0)
    _changes: int = 0               # counts what is drawn, see version

    def __init__(self, size, flags: int = 0, depth: int = 32, masks=None):
        w, h = int(size[0]), int(size[1])
        if w < 0 or h < 0: raise error("Invalid resolution for Surface")
        self._alpha = flags & SRCALPHA != 0
        self._px = [u32(0 if flags & SRCALPHA else 0xFF000000)] * (w * h)
        self._p = w
        self.width = w
        self.height = h
        self._clip = (0, 0, w, h)
    def __repr__(self) -> str: return f"<Surface({self.width}x{self.height}x32{', SRCALPHA' if self._alpha else ''})>"

    # ------------------------------------------------ size and format
    def get_size(self) -> (int, int): return (self.width, self.height)
    def get_width(self) -> int: return self.width
    def get_height(self) -> int: return self.height
    @property
    def size(self) -> (int, int): return (self.width, self.height)
    # Its rectangle, at (0, 0) or where the arguments say: surface.get_rect(center=(100, 50))
    def get_rect(self, *, x=None, y=None, left=None, top=None, right=None, bottom=None, centerx=None, centery=None, center=None, topleft=None, topright=None, bottomleft=None,
            bottomright=None, midtop=None, midleft=None, midbottom=None, midright=None, width=None, height=None, w=None, h=None, size=None) -> Rect:
        r = Rect(0, 0, self.width, self.height)
        if size is not None: r.size = size
        if width is not None: r.w = int(width)
        if height is not None: r.h = int(height)
        if w is not None: r.w = int(w)
        if h is not None: r.h = int(h)
        if x is not None: r.x = int(x)
        if y is not None: r.y = int(y)
        if left is not None: r.x = int(left)
        if top is not None: r.y = int(top)
        if right is not None: r.right = right
        if bottom is not None: r.bottom = bottom
        if centerx is not None: r.centerx = centerx
        if centery is not None: r.centery = centery
        if center is not None: r.center = center
        if topleft is not None: r.topleft = topleft
        if topright is not None: r.topright = topright
        if bottomleft is not None: r.bottomleft = bottomleft
        if bottomright is not None: r.bottomright = bottomright
        if midtop is not None: r.midtop = midtop
        if midleft is not None: r.midleft = midleft
        if midbottom is not None: r.midbottom = midbottom
        if midright is not None: r.midright = midright
        return r
    def get_flags(self) -> int: return (SRCALPHA if self._alpha else 0) | (SRCCOLORKEY if self._key >= 0 else 0)
    def get_bitsize(self) -> int: return 32
    def get_bytesize(self) -> int: return 4
    def get_pitch(self) -> int: return self._p * 4
    def get_masks(self) -> (int, int, int, int): return (0xFF0000, 0xFF00, 0xFF, 0xFF000000 if self._alpha else 0)
    def get_shifts(self) -> (int, int, int, int): return (16, 8, 0, 24 if self._alpha else 0)
    def get_losses(self) -> (int, int, int, int): return (0, 0, 0, 0 if self._alpha else 8)
    def lock(self): pass
    def unlock(self): pass
    def get_locked(self) -> bool: return False
    def mustlock(self) -> bool: return False
    # A number that grows with every drawing: has a texture made of this surface to be sent again?
    @property
    def version(self) -> int: return self._changes if self._parent is None else self._parent!.version

    # ------------------------------------------------ copies
    def _like(self, w: int, h: int, alpha: bool) -> Surface:
        r = Surface((w, h), SRCALPHA if alpha else 0)
        r._fade = self._fade
        r._key = self._key
        return r
    def copy(self) -> Surface:
        r = _around(_pixels.room(self.width * self.height), self.width, self.height, self._alpha)
        r._fade, r._key = self._fade, self._key
        _pixels.blit(r._px, 0, r._p, self._px, self._o, self._p, self.width, self.height, _COPY, 0, False, 255, -1)
        return r
    # Without alpha, with alpha. (All surfaces have the format of the screen already.)
    def convert(self, *format) -> Surface:
        r = _around(_pixels.room(self.width * self.height), self.width, self.height, False)
        r._fade, r._key = self._fade, self._key
        _pixels.opaque(r._px, self._px, self._o, self._p, self.width, self.height)
        return r
    def convert_alpha(self) -> Surface:
        r = Surface((self.width, self.height), SRCALPHA) if self._key >= 0 else _around(_pixels.room(self.width * self.height), self.width, self.height, True)
        _pixels.blit(r._px, 0, r._p, self._px, self._o, self._p, self.width, self.height, _COPY, 0, False, 255, self._key)
        if self._fade < 255: _pixels.fill_mode(r._px, 0, r._p, r.width, r.height, u32(self._fade << 24 | 0xFFFFFF), _MODE, 8, False)
        return r
    # Colours multiplied by their alpha, for BLEND_PREMULTIPLIED
    def premul_alpha(self) -> Surface:
        r = self.copy()
        px = r._px
        for i in range(len(px)): px[i] = Color(px[i]).premul_alpha()._v
        return r
    # A part of this surface that can be used like a surface of its own: drawing on one changes the other
    def subsurface(self, left, top=None, width=None, height=None) -> Surface:
        r = Rect(left, top, width, height)
        if r.x < 0 or r.y < 0 or r.w < 0 or r.h < 0 or r.x + r.w > self.width or r.y + r.h > self.height: raise ValueError("subsurface rectangle outside surface area")
        s = Surface((0, 0), SRCALPHA if self._alpha else 0)
        s._px = self._px
        s._o = self._o + r.y * self._p + r.x
        s._p = self._p
        s.width = r.w
        s.height = r.h
        s._clip = (0, 0, r.w, r.h)
        s._fade = self._fade
        s._key = self._key
        s._parent = self
        s._offset = (r.x, r.y)
        return s
    def get_parent(self) -> Surface?: return self._parent
    def get_offset(self) -> (int, int): return self._offset
    def get_abs_parent(self) -> Surface:
        s = self
        while (p := s._parent) is not None: s = p
        return s
    def get_abs_offset(self) -> (int, int):
        x, y = 0, 0
        s = self
        while (p := s._parent) is not None:
            x += s._offset[0]
            y += s._offset[1]
            s = p
        return (x, y)

    # ------------------------------------------------ transparency
    # The whole picture lets something shine through: 0 invisible, 255 as it is
    def set_alpha(self, value: int? = None, flags: int = 0): self._fade = 255 if value is None else min(max(value, 0), 255)
    def get_alpha(self) -> int: return self._fade
    def set_colorkey(self, color=None, flags: int = 0):
        if color is None: self._key = -1
        else: self._key = int(argb(color)) & 0xFFFFFF
    def get_colorkey(self) -> Color?: return None if self._key < 0 else Color(self._key)
    # Nothing outside of this rectangle is changed
    def set_clip(self, rect=None):
        if rect is None: self._clip = (0, 0, self.width, self.height)
        else:
            r = rect_of(rect)
            x0, y0 = min(max(r.x, 0), self.width), min(max(r.y, 0), self.height)
            self._clip = (x0, y0, max(x0, min(r.x + r.w, self.width)), max(y0, min(r.y + r.h, self.height)))
    def get_clip(self) -> Rect: return Rect(self._clip[0], self._clip[1], self._clip[2] - self._clip[0], self._clip[3] - self._clip[1])
    def _touch(self):
        self._changes += 1
        p = self._parent
        if p is not None: p._touch()
    # A colour as it is stored here
    def _color(self, color) -> u32: return argb(color) if self._alpha else argb(color) | 0xFF000000

    # ------------------------------------------------ drawing
    # Fills all or a part with one colour; gives the rectangle that has changed. special_flags: BLEND_ADD and the like, with what is there
    def fill(self, color, rect=None, special_flags: int = 0) -> Rect:
        c = self._clip
        x0, y0, x1, y1 = c[0], c[1], c[2], c[3]
        if rect is not None:
            r = rect_of(rect)
            x0, y0, x1, y1 = max(x0, r.x), max(y0, r.y), min(x1, r.x + r.w), min(y1, r.y + r.h)
            if x1 <= x0 or y1 <= y0: return Rect(r.x, r.y, 0, 0)
        self._touch()
        o = self._o + y0 * self._p + x0
        if special_flags == 0: _pixels.fill(self._px, o, self._p, x1 - x0, y1 - y0, self._color(color))
        else: _pixels.fill_mode(self._px, o, self._p, x1 - x0, y1 - y0, argb(color), _kind(special_flags), special_flags, not self._alpha)
        return Rect(x0, y0, x1 - x0, y1 - y0)
    # Draws another surface. dest: the place of its left upper corner, or a rectangle; area: only this part of it. Gives the rectangle that has changed
    def blit(self, source: Surface, dest=(0, 0), area=None, special_flags: int = 0) -> Rect:
        if isinstance(dest, Rect): x, y = dest.x, dest.y
        else: x, y = int(dest[0]), int(dest[1])
        return Rect(self._blit(source, x, y, area, special_flags))
    def _blit(self, source: Surface, dx: int, dy: int, area, flags: int) -> (int, int, int, int):
        x, y = dx, dy
        u0, v0, u1, v1 = 0, 0, source.width, source.height
        if area is not None:
            r = rect_of(area)
            u0, v0, u1, v1 = r.x, r.y, r.x + r.w, r.y + r.h
            if u0 < 0:
                x -= u0
                u0 = 0
            if v0 < 0:
                y -= v0
                v0 = 0
            u1, v1 = min(u1, source.width), min(v1, source.height)
        c = self._clip
        if x < c[0]:
            u0 += c[0] - x
            x = c[0]
        if y < c[1]:
            v0 += c[1] - y
            y = c[1]
        w, h = min(u1 - u0, c[2] - x), min(v1 - v0, c[3] - y)
        if w <= 0 or h <= 0: return (x, y, 0, 0)
        self._changes += 1
        if self._parent is not None: self._touch()
        kind = _kind(flags) if flags else _OVER if source._alpha else _COPY if source._fade == 255 else _EVEN if not self._alpha else _OVER
        px, o, p = source._px, source._o + v0 * source._p + u0, source._p
        if px is self._px and (kind != _COPY or source._key >= 0):      # onto itself: the pixels must not change while they are read
            px = [u32(0)] * (w * h)
            _pixels.blit(px, 0, w, source._px, o, p, w, h, _COPY, 0, False, 255, -1)
            o, p = 0, w
        _pixels.blit(self._px, self._o + y * self._p + x, self._p, px, o, p, w, h, kind, flags, not self._alpha, source._fade, source._key)
        return (x, y, w, h)
    # Many at once: tuples (source, dest), (source, dest, area) or (source, dest, area, flags)
    def blits(self, blit_sequence, doreturn: bool = True) -> list[Rect]:
        out: list[Rect] = []
        for t in blit_sequence:
            r = _one_blit(self, t)
            if doreturn: out.append(r)
        return out
    # The fastest way for many surfaces: pairs (source, (x, y))
    def fblits(self, blit_sequence, special_flags: int = 0):
        for s, d in blit_sequence:
            if isinstance(d, Rect): self._blit(s, d.x, d.y, None, special_flags)
            else: self._blit(s, int(d[0]), int(d[1]), None, special_flags)
    # Moves the picture; what is not covered stays as it was
    def scroll(self, dx: int = 0, dy: int = 0):
        c = self._clip
        w, h = c[2] - c[0] - abs(dx), c[3] - c[1] - abs(dy)
        if w <= 0 or h <= 0: return
        self._touch()
        s = self._o + (c[1] + max(-dy, 0)) * self._p + c[0] + max(-dx, 0)
        _pixels.blit(self._px, s + dy * self._p + dx, self._p, self._px, s, self._p, w, h, _COPY, 0, False, 255, -1)

    # ------------------------------------------------ single pixels
    def get_at(self, pos) -> Color:
        x, y = int(pos[0]), int(pos[1])
        if x < 0 or y < 0 or x >= self.width or y >= self.height: raise IndexError("pixel index out of range")
        return Color(self._px[self._o + y * self._p + x])
    def set_at(self, pos, color):
        x, y = int(pos[0]), int(pos[1])
        c = self._clip
        if x < c[0] or y < c[1] or x >= c[2] or y >= c[3]: return
        self._changes += 1
        if self._parent is not None: self._touch()
        self._px[self._o + y * self._p + x] = self._color(color)
    # Colours as numbers 0xAARRGGBB
    def get_at_mapped(self, pos) -> int: return int(self.get_at(pos)._v)
    def map_rgb(self, color) -> int: return int(self._color(color))
    def unmap_rgb(self, mapped_int: int) -> Color: return Color(u32(mapped_int))
    # The smallest rectangle with everything that is not transparent
    def get_bounding_rect(self, min_alpha: int = 1) -> Rect:
        x0, y0, x1, y1 = self.width, self.height, 0, 0
        for y in range(self.height):
            for x in range(self.width):
                v = int(self._px[self._o + y * self._p + x])
                if v >> 24 < min_alpha or (self._key >= 0 and v & 0xFFFFFF == self._key): continue
                x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + 1), max(y1, y + 1)
        return Rect(x0, y0, x1 - x0, y1 - y0) if x1 > x0 else Rect(0, 0, 0, 0)
    # The bytes of the pixels, in the order blue, green, red, alpha
    def get_buffer(self) -> bytes:
        out = [u8(0)] * (self.width * self.height * 4)
        _pixels.to_bytes(out, self._px, self._o, self._p, self.width, self.height, 4, True, False)
        return out

def _kind(flags: int) -> int:
    if 1 <= flags <= 9 or flags == 16: return _MODE
    if flags == 17: return _PRE
    if flags == 18: return _OVER
    raise ValueError(f"unknown special_flags {flags}")
def _one_blit(on: Surface, t) -> Rect:
    rest = t[2:]
    if isinstance(rest, ((),)): return on.blit(t[0], t[1])
    else:
        more = rest[1:]
        if isinstance(more, ((),)): return on.blit(t[0], t[1], rest[0])
        else: return on.blit(t[0], t[1], rest[0], more[0])
# A surface around pixels that somebody has made
def _around(px: list[u32], w: int, h: int, alpha: bool) -> Surface:
    s = Surface((0, 0), SRCALPHA if alpha else 0)
    s._px = px
    s._p = w
    s.width = w
    s.height = h
    s._clip = (0, 0, w, h)
    return s
