# Text, boxes and pictures over a scene of moderngl: scores, menus, inventories. Everything between begin() and end() needs a few draws in all.
#
#     ui = gl2d.Canvas(ctx)
#     ui.begin(ctx.screen.size)
#     ui.rect((20, 20, 300, 80), (0, 0, 0, 150), radius=12)
#     ui.text("Score: 120", (300, 60), 28, "white", align="right")      # places are pixels from the left upper corner
#     ui.image(icons, (40, 40, 32, 32), (0, 0, 16, 16))                   # a part of a texture
#     ui.end()
#
# Letters come from the fonts of the system (see pygame.font), Arabic is joined and runs from right to left. Each glyph is drawn once at its exact size into
# a texture and used from there. font="pixel" is Cypra's own font of dots.

import moderngl
from pygame.color import argb
from pygame.font import Font, SysFont, Placed

_VS = """#version 330
in vec4 in_box; in vec4 in_uv; in vec4 in_color; in vec2 in_kind;
uniform vec2 size;
out vec2 uv; out vec2 at; flat out vec4 color; flat out vec2 kind; flat out vec2 half_size;
void main() {
    vec2 c = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    uv = in_uv.xy + c * in_uv.zw;
    half_size = in_box.zw * 0.5;
    at = (c - 0.5) * in_box.zw;
    vec2 p = (in_box.xy + c * in_box.zw) / size * 2.0 - 1.0;
    gl_Position = vec4(p.x, -p.y, 0.0, 1.0);
    color = in_color; kind = in_kind;
}"""
# kind.x: 0 a letter, 1 a box with the radius kind.y, 2 a picture; from 3 on a border of kind.x - 3 pixels
_FS = """#version 330
in vec2 uv; in vec2 at; flat in vec4 color; flat in vec2 kind; flat in vec2 half_size;
uniform sampler2D letters; uniform sampler2D picture;
out vec4 f_color;
void main() {
    vec4 c = vec4(color.rgb * color.a, color.a);
    if (kind.x < 0.5) c *= texelFetch(letters, ivec2(uv), 0).r;
    else if (kind.x > 1.5 && kind.x < 2.5) { vec4 t = texture(picture, uv); c *= vec4(t.rgb * t.a, t.a); }
    if (kind.x > 0.5) {
        vec2 q = abs(at) - half_size + kind.y;
        float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - kind.y;
        if (kind.y > 0.0 || kind.x > 2.5) c *= clamp(0.5 - d, 0.0, 1.0);
        if (kind.x > 2.5) c *= clamp(d + kind.x - 3.0 + 0.5, 0.0, 1.0);
    }
    f_color = c;
}"""

struct _Spot:                       # where a glyph lies in the texture
    x: int
    y: int
    w: int
    h: int
    left: int
    top: int
class _Face:
    font: Font
    number: int
_SIDE = 2048
_ROOM = 8192                        # boxes per draw
_BYTES = 48
# One box as the card reads it, see in_box ... in_kind above
struct _Quad:
    x: f32
    y: f32
    w: f32
    h: f32
    u: f32
    v: f32
    uw: f32
    vh: f32
    color: u32                      # the bytes R, G, B, A
    kind: f32
    radius: f32
    rest: f32

class Canvas:
    font: str                       # used when text() names none
    def __init__(self, ctx: moderngl.Context, font: str = "segoeui"):
        self.ctx = ctx
        self.font = font
        self._prog = ctx.program(vertex_shader=_VS, fragment_shader=_FS)
        self._prog["letters"] = 0
        self._prog["picture"] = 1
        self._stream = ctx.stream_buffer(_ROOM * _BYTES * 4, frames=3, align=_BYTES)
        self._vao = ctx.vertex_array(self._prog, [(self._stream.buffer, "4f 4f 4f1 2f 4x/i", "in_box in_uv in_color in_kind")], mode=moderngl.TRIANGLE_STRIP)
        self._letters = ctx.texture((_SIDE, _SIDE), 1)
        self._letters.filter = (moderngl.NEAREST, moderngl.NEAREST)
        self._spots: dict[int, _Spot] = {}
        self._faces: dict[str, _Face] = {}
        self._x = self._y = self._row = 0
        self._data: list[_Quad] = []
        self._picture: moderngl._Picture? = None
        self._drawn = 0             # boxes of this frame
        self._size = (1, 1)
        self._flags = 0
        self._blend = ctx.blend_func
    # size: of the target in pixels; the origin is its left upper corner
    def begin(self, size: (int, int)):
        c = self.ctx
        self._size = size
        self._flags, self._blend = c._flags, c.blend_func
        c.enable_only(moderngl.BLEND)
        c.blend_func = (moderngl.ONE, moderngl.ONE_MINUS_SRC_ALPHA)
        self._prog["size"] = size
        self._stream.begin()
        self._drawn = 0
    def end(self):
        self._flush()
        self._stream.end()
        self.ctx.enable_only(self._flags)
        self.ctx.blend_func = self._blend
    def _flush(self):
        n = len(self._data)
        if n == 0: return
        if self._drawn + n > _ROOM * 4:         # more than the room of a frame: wait for the card
            self._stream.end()
            self._stream.begin()
            self._drawn = 0
        first = self._stream.write(self._data) // _BYTES
        self._letters.use(0)
        p = self._picture
        if p is not None: p.use(1)
        self._vao.render(vertices=4, instances=n, base_instance=first)
        self._drawn += n
        self._data.clear()
    def _box(self, x: float, y: float, w: float, h: float, u: float, v: float, uw: float, vh: float, color: u32, kind: float, radius: float):
        if len(self._data) == _ROOM: self._flush()
        self._data.append(_Quad(f32(x), f32(y), f32(w), f32(h), f32(u), f32(v), f32(uw), f32(vh), color & 0xFF00FF00 | color >> 16 & 0xFF | (color & 0xFF) << 16, f32(kind), f32(radius), f32(0)))
    # A box with round corners; border > 0 draws only its edge
    def rect(self, rect, color, radius: float = 0.0, border: float = 0.0):
        w, h = float(rect[2]), float(rect[3])
        self._box(float(rect[0]), float(rect[1]), w, h, 0.0, 0.0, 0.0, 0.0, argb(color), 1.0 if border <= 0 else 3.0 + border, min(radius, w / 2, h / 2))
    # A texture, or its part `area` in pixels, in a rectangle. The first row of the texture is at the top. color dyes it
    def image(self, texture: moderngl.Texture, rect, area=None, color="white", radius: float = 0.0):
        if self._picture is not texture:
            self._flush()
            self._picture = texture
        u, v, uw, vh = 0.0, 0.0, 1.0, 1.0
        if area is not None: u, v, uw, vh = area[0] / texture.width, area[1] / texture.height, area[2] / texture.width, area[3] / texture.height
        self._box(float(rect[0]), float(rect[1]), float(rect[2]), float(rect[3]), u, v, uw, vh, argb(color), 2.0, radius)
    def _face(self, name: str, size: int) -> _Face:
        key = f"{name}|{size}"
        f = self._faces.get(key)
        if f is None:
            f = _Face(Font("pixel", size) if name == "pixel" else SysFont(name.removesuffix(" bold"), size, bold=name.endswith(" bold")), len(self._faces))
            self._faces[key] = f
        return f
    def _spot(self, f: _Face, key: int) -> _Spot:
        k = f.number << 32 | key
        s = self._spots.get(k)
        if s is not None: return s
        g = f.font.glyph(key)
        if self._x + g.width + 1 > _SIDE: self._x, self._y, self._row = 0, self._y + self._row + 1, 0
        if self._y + g.height + 1 > _SIDE:      # full: start again, the letters in use come back by themselves
            self._flush()
            self.ctx.finish()
            self._spots.clear()
            self._x = self._y = self._row = 0
        t = _Spot(self._x, self._y, g.width, g.height, g.left, g.top)
        if g.width > 0: self._letters.write(g.mask, (t.x, t.y, g.width, g.height))
        self._x += g.width + 1
        self._row = max(self._row, g.height)
        self._spots[k] = t
        return t
    # One or more lines. align: which side of the text is at pos: "left", "center" or "right"; the first line begins below pos. Gives width and height.
    # font: a name of pygame.font.get_fonts(), with " bold" behind it if wanted, or "pixel". shadow: colour of a second text below, moved by a 16th of the size
    def text(self, text: str, pos, size: int = 20, color="white", align: str = "left", font: str = "", shadow=None) -> (int, int):
        f = self._face(font if font else self.font, size)
        c = argb(color)
        up, step = f.font.get_ascent(), f.font.get_linesize()
        widest = n = 0
        for line in text.split("\n"):
            places, w = f.font.layout(line)
            x, y = int(pos[0]) - (w // 2 if align == "center" else w if align == "right" else 0), int(pos[1]) + up + n * step
            if shadow is not None: self._line(f, places, x + max(size // 16, 1), y + max(size // 16, 1), argb(shadow))
            self._line(f, places, x, y, c)
            widest = max(widest, w)
            n += 1
        return (widest, n * step)
    def _line(self, f: _Face, places: list[Placed], x: int, y: int, c: u32):
        for p in places:
            s = self._spot(f, p.key)
            if s.w > 0: self._box(float(x + p.x + s.left), float(y + p.y - s.top), float(s.w), float(s.h), float(s.x), float(s.y), float(s.w), float(s.h), c, 0.0, 0.0)
    # What text() would need
    def text_size(self, text: str, size: int = 20, font: str = "") -> (int, int):
        f = self._face(font if font else self.font, size)
        lines = text.split("\n")
        return (max([f.font.layout(l)[1] for l in lines]), len(lines) * f.font.get_linesize())
