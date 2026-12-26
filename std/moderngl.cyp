# OpenGL 4.6 in the manner of Python's moderngl: programs, buffers, textures and framebuffers of the graphics card as objects.
#
#     import moderngl
#     ctx = moderngl.create_context(standalone=True)     # without a window; after pygame.display.set_mode(size, pygame.OPENGL): create_context()
#     prog = ctx.program(vertex_shader="...", fragment_shader="...")
#     vbo = ctx.buffer([0.0, 0.8, -0.6, -0.8, 0.6, -0.8])
#     vao = ctx.vertex_array(prog, [(vbo, "2f", "in_pos")])
#     fbo = ctx.simple_framebuffer((512, 512))
#     fbo.use()
#     fbo.clear(0.1, 0.1, 0.2)
#     prog["color"] = (1.0, 0.5, 0.0)
#     vao.render(moderngl.TRIANGLES)
#     pixels = fbo.read(components=3)                    # bytes, the lowest row first
#
# Wrong use raises moderngl.Error or ValueError with a clear text; accesses beyond the end of a buffer inside of a shader give zeros. In a program
# compiled with --debug the driver checks every call at once, and the call stack names the line of the program. Objects of the card are
# deleted when nothing refers to them any more, or by release().
#
# Beyond the Python package, for programs with much to draw:
#     ctx.texture_array((16, 16, 500), 4, data), .build_mipmaps(), .anisotropy, .layer(i)     one layer as a target of drawing
#     vao.render(base_vertex=, base_instance=), vao.render_indirect(commands, count=, counts=)     many draws in one call
#     ctx.buffer_storage(size), ctx.mapped_buffer(size), ctx.stream_buffer(size)     fixed size; memory shared with the card; a ring with fences
#     ctx.depth_texture(size, bits=32), ctx.reversed_depth()     depth without flicker in the distance
#     ctx.fence(), ctx.timer(), query.ready     waiting and measuring without a halt
#     ctx.external_program(number), external_buffer, external_texture     things that other modules have made
#
# Differences from Python:
# * Numbers on the card have 4 bytes: a list of floats is sent as f32, a list of ints as i32. Lists of u8, u16, f32 ... and of structs go as they are.
# * prog["name"].value reads a tuple of floats, also for a single number. Unknown names raise KeyError.
# * buffer.read() gives bytes, buffer.read_list(f32) numbers.
# * A context belongs to the thread that made it.

import json

extern "glcore.h" def cygl_failed() -> bool
extern "glcore.h" def cygl_ok() -> bool
extern "glcore.h" def cygl_reason() -> str
extern "glcore.h" def cygl_last_error(c: int) -> str
extern "glcore.h" def cygl_own(c: int, kind: int, name: int, bytes: int) -> File
extern "glcore.h" def cygl_release(cell: File)
extern "glcore.h" def cygl_debugging() -> bool
extern "glcore.h" def cygl_attach() -> int
extern "glcore.h" def cygl_open(version: int, debug: bool, share: int) -> int
extern "glcore.h" def cygl_here() -> int
extern "glcore.h" def cygl_close(c: int)
extern "glcore.h" def cygl_is_open(c: int) -> bool
extern "glcore.h" def cygl_version(c: int) -> int
extern "glcore.h" def cygl_is_debug(c: int) -> bool
extern "glcore.h" def cygl_is_robust(c: int) -> bool
extern "glcore.h" def cygl_was_reset() -> bool
extern "glcore.h" def cygl_changed(c: int)
extern "glcore.h" def cygl_string(c: int, name: int, i: int) -> str
extern "glcore.h" def cygl_int(c: int, name: int, i: int) -> int
extern "glcore.h" def cygl_int64(c: int, name: int) -> int
extern "glcore.h" def cygl_float(c: int, name: int, i: int) -> float
extern "glcore.h" def cygl_push_group(c: int, text: str)
extern "glcore.h" def cygl_pop_group(c: int)
extern "glcore.h" def cygl_enable(c: int, what: int, on: bool)
extern "glcore.h" def cygl_blend_func(c: int, i: int, a: int, b: int, a2: int, b2: int)
extern "glcore.h" def cygl_blend_equation(c: int, i: int, a: int, b: int)
extern "glcore.h" def cygl_blend_color(c: int, r: float, g: float, b: float, a: float)
extern "glcore.h" def cygl_set(c: int, what: int, v: int)
extern "glcore.h" def cygl_line_width(c: int, v: float)
extern "glcore.h" def cygl_point_size(c: int, v: float)
extern "glcore.h" def cygl_polygon_offset(c: int, factor: float, units: float)
extern "glcore.h" def cygl_clip_control(c: int, origin: int, depth: int)
extern "glcore.h" def cygl_viewport(c: int, x: int, y: int, w: int, h: int)
extern "glcore.h" def cygl_scissor(c: int, x: int, y: int, w: int, h: int)
extern "glcore.h" def cygl_color_mask(c: int, i: int, r: bool, g: bool, b: bool, a: bool)
extern "glcore.h" def cygl_finish(c: int)
extern "glcore.h" def cygl_flush(c: int)
extern "glcore.h" def cygl_barrier(c: int, bits: int, region: bool)
extern "glcore.h" def cygl_buffer(c: int, size: int, data: ptr, start: int, use: int) -> int
extern "glcore.h" def cygl_buffer_orphan(c: int, b: int, size: int, often: bool)
extern "glcore.h" def cygl_buffer_write(c: int, b: int, at: int, data: ptr, start: int, n: int)
extern "glcore.h" def cygl_buffer_read(c: int, b: int, at: int, data: ptr, start: int, n: int)
extern "glcore.h" def cygl_buffer_copy(c: int, to: int, to_at: int, b: int, at: int, n: int)
extern "glcore.h" def cygl_buffer_clear(c: int, b: int, at: int, n: int, pattern: ptr, size: int)
extern "glcore.h" def cygl_buffer_bind(c: int, target: int, index: int, b: int, at: int, n: int)
extern "glcore.h" def cygl_buffer_size(c: int, b: int) -> int
extern "glcore.h" def cygl_map(c: int, cell: File, size: int) -> bool
extern "glcore.h" def cygl_map_write(cell: File, at: int, data: ptr, start: int, n: int)
extern "glcore.h" def cygl_map_u32(cell: File, at: int, v: u32)
extern "glcore.h" def cygl_map_f32(cell: File, at: int, v: f32)
extern "glcore.h" def cygl_vertex_array(c: int) -> int
extern "glcore.h" def cygl_vertex_buffer(c: int, v: int, slot: int, b: int, at: int, stride: int, divisor: int)
extern "glcore.h" def cygl_vertex_attribute(c: int, v: int, location: int, slot: int, count: int, type: int, kind: int, at: int)
extern "glcore.h" def cygl_index_buffer(c: int, v: int, b: int)
extern "glcore.h" def cygl_draw(c: int, program: int, v: int, mode: int, type: int, first: int, count: int, instances: int, base_vertex: int, base_instance: int)
extern "glcore.h" def cygl_draw_indirect(c: int, program: int, v: int, mode: int, type: int, b: int, at: int, count: int, stride: int, counts: int, counts_at: int)
extern "glcore.h" def cygl_has_counts() -> bool
extern "glcore.h" def cygl_feedback_begin(c: int, program: int, mode: int, without_drawing: bool)
extern "glcore.h" def cygl_feedback_end(c: int)
extern "glcore.h" def cygl_dispatch(c: int, program: int, gx: int, gy: int, gz: int)
extern "glcore.h" def cygl_dispatch_indirect(c: int, program: int, b: int, at: int)
extern "glcore.h" def cygl_shader(c: int, kind: int, source: str) -> int
extern "glcore.h" def cygl_shader_delete(c: int, s: int)
extern "glcore.h" def cygl_link(c: int, shaders: ptr, n: int, outputs: list[str], one: bool, targets: list[str]) -> int
extern "glcore.h" def cygl_program_int(c: int, p: int, name: int, i: int) -> int
extern "glcore.h" def cygl_is_program(c: int, p: int) -> bool
extern "glcore.h" def cygl_members(c: int, p: int, interface: int) -> int
extern "glcore.h" def cygl_member_name(c: int, p: int, interface: int, i: int) -> str
extern "glcore.h" def cygl_member(c: int, p: int, interface: int, i: int, what: int) -> int
extern "glcore.h" def cygl_block_binding(c: int, p: int, i: int, binding: int, storage: bool)
extern "glcore.h" def cygl_args_begin(c: int)
extern "glcore.h" def cygl_push(c: int, v: float)
extern "glcore.h" def cygl_args(c: int) -> int
extern "glcore.h" def cygl_arg(c: int, i: int) -> float
extern "glcore.h" def cygl_type_size(t: int) -> int
extern "glcore.h" def cygl_type_kind(t: int) -> int
extern "glcore.h" def cygl_uniform_write(c: int, p: int, at: int, type: int, n: int, data: ptr, start: int)
extern "glcore.h" def cygl_uniform(c: int, p: int, at: int, type: int)
extern "glcore.h" def cygl_uniform_read(c: int, p: int, at: int, type: int, n: int)
extern "glcore.h" def cygl_uniform_handle(c: int, p: int, at: int, handle: int)
extern "glcore.h" def cygl_binary_size(c: int, p: int) -> int
extern "glcore.h" def cygl_binary(c: int, p: int, out: ptr, size: int) -> int
extern "glcore.h" def cygl_program_from(c: int, format: int, data: ptr, start: int, size: int) -> int
extern "glcore.h" def cygl_texture(c: int, target: int, levels: int, internal: int, w: int, h: int, d: int, samples: int, format: int, type: int) -> int
extern "glcore.h" def cygl_texture_write(c: int, t: int, flat: bool, level: int, x: int, y: int, z: int, w: int, h: int, d: int, format: int, type: int, align: int, data: ptr, start: int, b: int)
extern "glcore.h" def cygl_texture_read(c: int, t: int, level: int, x: int, y: int, z: int, w: int, h: int, d: int, format: int, type: int, align: int, data: ptr, start: int, size: int, b: int)
extern "glcore.h" def cygl_texture_fill(c: int, t: int, level: int, x: int, y: int, z: int, w: int, h: int, d: int, format: int, type: int, pixel: ptr)
extern "glcore.h" def cygl_texture_mipmaps(c: int, t: int)
extern "glcore.h" def cygl_texture_int(c: int, t: int, name: int, v: int)
extern "glcore.h" def cygl_texture_float(c: int, t: int, name: int, v: float)
extern "glcore.h" def cygl_texture_swizzle(c: int, t: int, r: int, g: int, b: int, a: int)
extern "glcore.h" def cygl_texture_border(c: int, t: int, r: float, g: float, b: float, a: float)
extern "glcore.h" def cygl_texture_level_int(c: int, t: int, level: int, name: int) -> int
extern "glcore.h" def cygl_texture_use(c: int, unit: int, t: int)
extern "glcore.h" def cygl_image_use(c: int, unit: int, t: int, level: int, layer: int, access: int, format: int)
extern "glcore.h" def cygl_has_handles() -> bool
extern "glcore.h" def cygl_texture_handle(c: int, t: int, resident: bool) -> int
extern "glcore.h" def cygl_sampler(c: int) -> int
extern "glcore.h" def cygl_sampler_int(c: int, s: int, name: int, v: int)
extern "glcore.h" def cygl_sampler_float(c: int, s: int, name: int, v: float)
extern "glcore.h" def cygl_sampler_border(c: int, s: int, r: float, g: float, b: float, a: float)
extern "glcore.h" def cygl_sampler_use(c: int, unit: int, s: int)
extern "glcore.h" def cygl_renderbuffer(c: int, internal: int, w: int, h: int, samples: int) -> int
extern "glcore.h" def cygl_framebuffer(c: int) -> int
extern "glcore.h" def cygl_attach_texture(c: int, f: int, where: int, t: int, level: int, layer: int)
extern "glcore.h" def cygl_attach_renderbuffer(c: int, f: int, where: int, r: int)
extern "glcore.h" def cygl_framebuffer_size(c: int, f: int, w: int, h: int, samples: int)
extern "glcore.h" def cygl_framebuffer_done(c: int, f: int, n: int) -> int
extern "glcore.h" def cygl_framebuffer_status(c: int, f: int) -> int
extern "glcore.h" def cygl_framebuffer_use(c: int, f: int)
extern "glcore.h" def cygl_framebuffer_now(c: int) -> int
extern "glcore.h" def cygl_clear(c: int, f: int, kind: int, i: int, r: float, g: float, b: float, a: float)
extern "glcore.h" def cygl_read_pixels(c: int, f: int, attachment: int, x: int, y: int, w: int, h: int, format: int, type: int, align: int, data: ptr, start: int, size: int, b: int)
extern "glcore.h" def cygl_blit(c: int, to: int, start: int, x0: int, y0: int, x1: int, y1: int, u0: int, v0: int, u1: int, v1: int, what: int, smooth: bool)
extern "glcore.h" def cygl_read_buffer(c: int, f: int, i: int)
extern "glcore.h" def cygl_draw_buffers(c: int, f: int, only: int, n: int)
extern "glcore.h" def cygl_discard(c: int, f: int, where: int)
extern "glcore.h" def cygl_query(c: int, target: int) -> int
extern "glcore.h" def cygl_query_begin(c: int, target: int, q: int)
extern "glcore.h" def cygl_query_end(c: int, target: int)
extern "glcore.h" def cygl_query_time(c: int, q: int)
extern "glcore.h" def cygl_query_ready(c: int, q: int) -> bool
extern "glcore.h" def cygl_query_value(c: int, q: int) -> int
extern "glcore.h" def cygl_conditional(c: int, q: int, begin: bool)
extern "glcore.h" def cygl_fence(c: int) -> File
extern "glcore.h" def cygl_fence_wait(c: int, cell: File, ns: int) -> bool

class Error(Exception): pass

# ---------------------------------------------------------------- constants

NOTHING = 0
BLEND = 1
DEPTH_TEST = 2
CULL_FACE = 4
RASTERIZER_DISCARD = 8
PROGRAM_POINT_SIZE = 16
# These three are not in the Python package: nothing is cut off at the near and far plane; targets with an sRGB format convert linear colours;
# the largest index of a u8 or u16 index buffer begins a new strip (for u32 it always does)
DEPTH_CLAMP = 32
FRAMEBUFFER_SRGB = 64
PRIMITIVE_RESTART = 128
_FLAGS = [0x0BE2, 0x0B71, 0x0B44, 0x8C89, 0x8642, 0x864F, 0x8DB9, 0x8D69]

POINTS = 0
LINES = 1
LINE_LOOP = 2
LINE_STRIP = 3
TRIANGLES = 4
TRIANGLE_STRIP = 5
TRIANGLE_FAN = 6
LINES_ADJACENCY = 10
LINE_STRIP_ADJACENCY = 11
TRIANGLES_ADJACENCY = 12
TRIANGLE_STRIP_ADJACENCY = 13
PATCHES = 14

NEAREST = 0x2600
LINEAR = 0x2601
NEAREST_MIPMAP_NEAREST = 0x2700
LINEAR_MIPMAP_NEAREST = 0x2701
NEAREST_MIPMAP_LINEAR = 0x2702
LINEAR_MIPMAP_LINEAR = 0x2703

ZERO = 0
ONE = 1
SRC_COLOR = 0x300
ONE_MINUS_SRC_COLOR = 0x301
SRC_ALPHA = 0x302
ONE_MINUS_SRC_ALPHA = 0x303
DST_ALPHA = 0x304
ONE_MINUS_DST_ALPHA = 0x305
DST_COLOR = 0x306
ONE_MINUS_DST_COLOR = 0x307
CONSTANT_COLOR = 0x8001
ONE_MINUS_CONSTANT_COLOR = 0x8002
DEFAULT_BLENDING = (0x302, 0x303)
ADDITIVE_BLENDING = (1, 1)
PREMULTIPLIED_ALPHA = (0x302, 1)
FUNC_ADD = 0x8006
FUNC_SUBTRACT = 0x800A
FUNC_REVERSE_SUBTRACT = 0x800B
MIN = 0x8007
MAX = 0x8008

FIRST_VERTEX_CONVENTION = 0x8E4D
LAST_VERTEX_CONVENTION = 0x8E4E

VERTEX_ATTRIB_ARRAY_BARRIER_BIT = 1
ELEMENT_ARRAY_BARRIER_BIT = 2
UNIFORM_BARRIER_BIT = 4
TEXTURE_FETCH_BARRIER_BIT = 8
SHADER_IMAGE_ACCESS_BARRIER_BIT = 0x20
COMMAND_BARRIER_BIT = 0x40
PIXEL_BUFFER_BARRIER_BIT = 0x80
TEXTURE_UPDATE_BARRIER_BIT = 0x100
BUFFER_UPDATE_BARRIER_BIT = 0x200
FRAMEBUFFER_BARRIER_BIT = 0x400
TRANSFORM_FEEDBACK_BARRIER_BIT = 0x800
ATOMIC_COUNTER_BARRIER_BIT = 0x1000
SHADER_STORAGE_BARRIER_BIT = 0x2000
ALL_BARRIER_BITS = 0xFFFFFFFF

# For ctx.texture(..., internal_format=)
SRGB8 = 0x8C41
SRGB8_ALPHA8 = 0x8C43
R11F_G11F_B10F = 0x8C3A
RGB10_A2 = 0x8059
RGB9_E5 = 0x8C3D

# Kinds of objects in glcore.h
_BUFFER = 1
_TEXTURE = 2
_SAMPLER = 3
_RENDERBUFFER = 4
_PROGRAM = 5
_VERTEX_ARRAY = 7
_FRAMEBUFFER = 8
_QUERY = 9

# ---------------------------------------------------------------- mistakes

def _raise(what: str) -> Never: raise Error(f"{what}: {cygl_reason()}" if what else cygl_reason())
# After an operation: in a debug context the driver has said by now what is wrong
@inline
def _done():
    if cygl_failed(): _raise("")
# After making something: always asks
def _made(what: str):
    if not cygl_ok(): _raise(what)
def _inside(at: int, n: int, size: int, what: str):
    if at < 0 or n < 0 or n > size - at: raise ValueError(f"{n} bytes at {at} are not inside of {what} of {size} bytes" if size else f"{what} has been released, or is empty")

# ---------------------------------------------------------------- data on its way to the card

def _small(x: int) -> i32: return i32(x if x < 0x80000000 else x - 0x100000000)
# A list whose memory is what the card gets
def _plain(data):
    if isinstance(data, list[float]): return [f32(x) for x in data]
    elif isinstance(data, list[int]): return [_small(x) for x in data]
    elif isinstance(data, list): return data
    elif hasattr(data, "_d"): return _plain(data.copy()._d)          # an array of numpy
    elif hasattr(data, "to_bytes"): return data.to_bytes()           # vectors and matrices of glm
    elif hasattr(data, "tobytes"): return data.tobytes()
    elif isinstance(data, tuple): return _plain([x for x in data])
    else: static_error(f"{type(data)} cannot be sent to the graphics card: give bytes, a list of numbers or structs, or an array")
def _size(xs) -> int:
    if isinstance(xs, (list[u8], list[i8], list[bool])): return len(xs)
    elif isinstance(xs, (list[u16], list[i16])): return len(xs) * 2
    elif isinstance(xs, (list[f32], list[i32], list[u32])): return len(xs) * 4
    else: return len(xs) * __itemsize(xs)

# Numbers of any shape, one after the other into the space for uniforms
def _push(c: int, v):
    if isinstance(v, bool): cygl_push(c, 1.0 if v else 0.0)
    elif isinstance(v, (int, float, f32, i32, u32, u8, i8, u16, i16)): cygl_push(c, float(v))
    elif hasattr(v, "c0"):              # matrices of glm
        _push(c, v.c0)
        _push(c, v.c1)
        if hasattr(v, "c2"): _push(c, v.c2)
        if hasattr(v, "c3"): _push(c, v.c3)
    elif hasattr(v, "x"):               # vectors
        _push(c, v.x)
        if hasattr(v, "y"): _push(c, v.y)
        if hasattr(v, "z"): _push(c, v.z)
        if hasattr(v, "w"): _push(c, v.w)
    elif isinstance(v, ((),)): pass
    elif isinstance(v, tuple):          # (a loop wants elements of similar types)
        _push(c, v[0])
        _push(c, v[1:])
    else:
        for x in v: _push(c, x)
# (width, height) or (x, y, width, height) as the latter; also for things with six numbers
def _area(v) -> list[int]:
    n = [int(x) for x in v]
    if len(n) == 2: return [0, 0, n[0], n[1]]
    if len(n) == 3: return [0, 0, 0, n[0], n[1], n[2]]
    if len(n) != 4 and len(n) != 6: raise ValueError(f"a rectangle has 2 or 4 numbers, not {len(n)}")
    return n
# "a b", ("a", "b") or ["a", "b"] as a list
def _names(x) -> list[str]:
    if isinstance(x, str): return x.split()
    else:
        out: list[str] = []
        for s in x: out.append(s)
        return out

# ---------------------------------------------------------------- buffers

class Buffer:
    ctx: Context
    glo: int
    size: int
    dynamic: bool
    _h: File?                       # None: the buffer belongs to another module
    _fixed: bool = False            # its size cannot change

    def __repr__(self) -> str: return f"<Buffer {self.glo}: {self.size} bytes>"
    def __len__(self) -> int: return self.size
    # What a list with buffers and texts makes of it, see vertex_array()
    def to_json(self) -> json.Value:
        self.ctx._named[self.glo] = self
        return json.of(self.glo)

    def write(self, data, *, offset: int = 0):
        xs = _plain(data)
        n = _size(xs)
        _inside(offset, n, self.size, "a buffer")
        cygl_buffer_write(self.ctx._c, self.glo, offset, xs, 0, n)
        _done()
    # Only the elements [start:start + count] of the list
    def write_part(self, data, start: int, count: int, *, offset: int = 0):
        if start < 0 or count < 0 or count > len(data) - start: raise IndexError(f"{count} elements at {start} are not inside of a list of {len(data)}")
        if len(data) == 0: return
        each = _size(data) // len(data)
        _inside(offset, count * each, self.size, "a buffer")
        cygl_buffer_write(self.ctx._c, self.glo, offset, data, start * each, count * each)
        _done()
    # `count` pieces of the data, the first at `start`, each `step` bytes after the one before
    def write_chunks(self, data, start: int, step: int, count: int):
        xs = _plain(data)
        n = _size(xs)
        if count <= 0 or n % count != 0: raise ValueError(f"{n} bytes cannot be split into {count} pieces")
        for i in range(count):
            _inside(start + i * step, n // count, self.size, "a buffer")
            cygl_buffer_write(self.ctx._c, self.glo, start + i * step, xs, i * (n // count), n // count)
        _done()
    def _count(self, size: int, offset: int) -> int:
        n = self.size - offset if size < 0 else size
        _inside(offset, n, self.size, "a buffer")
        return n
    def read(self, size: int = -1, *, offset: int = 0) -> bytes:
        n = self._count(size, offset)
        out = [u8(0)] * n
        cygl_buffer_read(self.ctx._c, self.glo, offset, out, 0, n)
        _done()
        return out
    # The content as numbers: buffer.read_list(f32), buffer.read_list(u32, 10, offset=40)
    def read_list(self, dtype, count: int = -1, *, offset: int = 0):
        one = [dtype(0)]
        out = one * (count if count >= 0 else self._count(-1, offset) // _size(one))
        self.read_to(out, offset=offset)
        return out
    # Fills a list, also one of structs
    def read_to(self, out, *, offset: int = 0):
        n = self._count(_size(out), offset)
        cygl_buffer_read(self.ctx._c, self.glo, offset, out, 0, n)
        _done()
    def read_chunks(self, chunk_size: int, start: int, step: int, count: int) -> bytes:
        out = [u8(0)] * (chunk_size * count)
        for i in range(count):
            _inside(start + i * step, chunk_size, self.size, "a buffer")
            cygl_buffer_read(self.ctx._c, self.glo, start + i * step, out, i * chunk_size, chunk_size)
        _done()
        return out
    # Into another buffer (on the card), or into bytes
    def read_into(self, buffer, size: int = -1, *, offset: int = 0, write_offset: int = 0):
        n = self._count(size, offset)
        if isinstance(buffer, Buffer):
            _inside(write_offset, n, buffer.size, "a buffer")
            cygl_buffer_copy(self.ctx._c, buffer.glo, write_offset, self.glo, offset, n)
        else:
            _inside(write_offset, n, _size(buffer), "a list")
            cygl_buffer_read(self.ctx._c, self.glo, offset, buffer, write_offset, n)
        _done()
    # Fills with zeros, or with a pattern of 1, 2, 4, 8, 12 or 16 bytes
    def clear(self, size: int = -1, *, offset: int = 0, chunk=None):
        n = self._count(size, offset)
        if chunk is None: xs = [u8(0)]
        else: xs = _plain(chunk)
        k = _size(xs)
        if k not in (1, 2, 4, 8, 12, 16): raise ValueError(f"a pattern has 1, 2, 4, 8, 12 or 16 bytes, not {k}")
        if n % k != 0 or offset % k != 0: raise ValueError(f"{n} bytes at {offset} are not a multiple of a pattern of {k} bytes")
        cygl_buffer_clear(self.ctx._c, self.glo, offset, n, xs, k)
        _done()
    # New memory with undefined content: the card may go on reading the old one
    def orphan(self, size: int = -1):
        if self._fixed: raise Error("the size and the memory of this buffer are fixed")
        if size == 0: raise ValueError("a buffer needs at least one byte")
        if size > 0: self.size = size
        cygl_buffer_orphan(self.ctx._c, self.glo, self.size, self.dynamic)
        _done()
    def _bind(self, target: int, binding: int, offset: int, size: int):
        n = self._count(size, offset)
        if binding < 0: raise ValueError(f"wrong binding {binding}")
        if n == 0: raise ValueError("an empty range cannot be bound")
        cygl_buffer_bind(self.ctx._c, target, binding, self.glo, offset, n)
        _made(f"binding a range of {n} bytes at {offset} to {binding}")
        self.ctx._bound[target << 16 | binding] = self
    def bind_to_uniform_block(self, binding: int = 0, *, offset: int = 0, size: int = -1): self._bind(0x8A11, binding, offset, size)
    def bind_to_storage_buffer(self, binding: int = 0, *, offset: int = 0, size: int = -1): self._bind(0x90D2, binding, offset, size)
    # For ctx.scope(uniform_buffers=...)
    def assign(self, index: int) -> (Buffer, int): return (self, index)
    # Deletes it now; every later use raises
    def release(self):
        h = self._h
        if h is not None: cygl_release(h)
        self.size = 0
        self.glo = 0

# A buffer whose memory the processor sees for as long as it lives: writing is a copy, without a call of the driver. What the card has not read
# yet must not be overwritten: use a fence, or a StreamBuffer that does it by itself.
class MappedBuffer(Buffer):
    def write(self, data, *, offset: int = 0):
        xs = _plain(data)
        cygl_map_write(self._h!, offset, xs, 0, _size(xs))
    def write_part(self, data, start: int, count: int, *, offset: int = 0):
        if start < 0 or count < 0 or count > len(data) - start: raise IndexError(f"{count} elements at {start} are not inside of a list of {len(data)}")
        if len(data) == 0: return
        each = _size(data) // len(data)
        cygl_map_write(self._h!, offset, data, start * each, count * each)
    # Single numbers of 4 bytes; offset in bytes
    @inline
    def set_u32(self, offset: int, v: u32): cygl_map_u32(self._h!, offset, v)
    @inline
    def set_f32(self, offset: int, v: f32): cygl_map_f32(self._h!, offset, v)

# Data that is new in every frame. The buffer has several parts; begin() goes to the next one and waits until the card has read it.
#     stream.begin()
#     at = stream.write(quads)             # the place in the buffer, in bytes
#     vao.render(..., first=at // stride)
#     stream.end()                         # after the draws
class StreamBuffer:
    buffer: MappedBuffer
    size: int                       # bytes of one part
    align: int
    _part: int
    _used: int
    _fences: list[Fence?]
    def begin(self):
        self._part = (self._part + 1) % len(self._fences)
        self._used = 0
        f = self._fences[self._part]
        if f is not None: f.wait()
        self._fences[self._part] = None
    def write(self, data, align: int = 0) -> int:
        a = align if align > 0 else self.align
        xs = _plain(data)
        n = _size(xs)
        at = self._part * self.size + self._used
        at = (at + a - 1) & -a if a & (a - 1) == 0 else -(-at // a) * a       # (a division costs more than the copy)
        if at + n > (self._part + 1) * self.size: raise Error(f"the {self.size} bytes of the stream buffer for one frame are full")
        self.buffer.write(xs, offset=at)
        self._used = at + n - self._part * self.size
        return at
    def end(self): self._fences[self._part] = self.buffer.ctx.fence()
    def release(self): self.buffer.release()

# A mark in the stream of commands. done: has the card come that far?
class Fence:
    ctx: Context
    _h: File
    @property
    def done(self) -> bool: return cygl_fence_wait(self.ctx._c, self._h, 0)
    # False when the time (in seconds) is over
    def wait(self, timeout: float = 10.0) -> bool: return cygl_fence_wait(self.ctx._c, self._h, int(timeout * 1e9))

# ---------------------------------------------------------------- programs

_TYPE_NAMES = {0x1406: "float", 0x8B50: "vec2", 0x8B51: "vec3", 0x8B52: "vec4", 0x1404: "int", 0x8B53: "ivec2", 0x8B54: "ivec3", 0x8B55: "ivec4", 0x1405: "uint",
    0x8DC6: "uvec2", 0x8DC7: "uvec3", 0x8DC8: "uvec4", 0x8B56: "bool", 0x8B57: "bvec2", 0x8B58: "bvec3", 0x8B59: "bvec4", 0x140A: "double", 0x8FFC: "dvec2",
    0x8FFD: "dvec3", 0x8FFE: "dvec4", 0x8B5A: "mat2", 0x8B5B: "mat3", 0x8B5C: "mat4", 0x8B65: "mat2x3", 0x8B66: "mat2x4", 0x8B67: "mat3x2", 0x8B68: "mat3x4",
    0x8B69: "mat4x2", 0x8B6A: "mat4x3"}
def _type_name(t: int) -> str: return _TYPE_NAMES.get(t, "sampler or image")

# What prog["name"] gives: a uniform, a block of uniforms, a storage block, or an input of the vertex shader (`kind` tells which)
class Uniform:
    ctx: Context
    kind: str                       # "uniform", "uniform block", "storage block", "attribute", "varying"
    name: str
    location: int
    array_length: int
    dimension: int                  # numbers in one element: 3 for a vec3
    gl_type: int
    index: int                      # number of the block
    size: int                       # bytes of the block
    _p: int                         # the program
    _h: File?                       # keeps it alive
    _binding: int = 0

    def __repr__(self) -> str: return f"<{self.kind} {self.name}>"
    def _need(self, kind: str):
        if self.kind != kind: raise Error(f"{self.name!r} is a{'n' if self.kind[0] in 'aeiou' and self.kind[1] != 'n' else ''} {self.kind}, not a {kind}")
    # A number, a tuple, a vector or matrix of glm; for arrays a list of them. For a block it is the binding.
    @property
    def value(self) -> tuple[float, ...]:
        if self.kind != "uniform": return tuple([float(self._binding)])
        c = self.ctx._c
        cygl_uniform_read(c, self._p, self.location, self.gl_type, self.array_length)
        return tuple([cygl_arg(c, i) for i in range(cygl_args(c))])
    @value.setter
    def value(self, v):
        c = self.ctx._c
        cygl_args_begin(c)
        _push(c, v)
        self._send(cygl_args(c))
    def _send(self, n: int):
        c = self.ctx._c
        if self.kind != "uniform":
            if n != 1: raise ValueError(f"the binding of the {self.kind} {self.name!r} is one number")
            self.binding = int(cygl_arg(c, 0))
            return
        if n != self.dimension and (n == 0 or n % self.dimension != 0 or n > self.dimension * self.array_length):
            many = f" for each of its {self.array_length} elements" if self.array_length > 1 else ""
            raise ValueError(f"the uniform {self.name!r} is a {_type_name(self.gl_type)}: it needs {self.dimension} number{'s' if self.dimension > 1 else ''}{many}, not {n}")
        cygl_uniform(c, self._p, self.location, self.gl_type)
        _done()
    # The numbers as they lie in memory: 4 bytes each
    def write(self, data):
        self._need("uniform")
        xs = _plain(data)
        n = _size(xs)
        each = self.dimension * (8 if cygl_type_kind(self.gl_type) == 100 else 4)
        if n == 0 or n % each != 0 or n > each * self.array_length: raise ValueError(f"the uniform {self.name!r} is a {_type_name(self.gl_type)}: it has {each * self.array_length} bytes, not {n}")
        cygl_uniform_write(self.ctx._c, self._p, self.location, self.gl_type, n // each, xs, 0)
        _done()
    # The number that texture.use(number) or buffer.bind_to_uniform_block(number) refers to
    @property
    def binding(self) -> int: return self._binding
    @binding.setter
    def binding(self, v: int):
        if self.kind == "uniform": self.value = v
        elif self.kind == "uniform block" or self.kind == "storage block":
            cygl_block_binding(self.ctx._c, self._p, self.index, v, self.kind == "storage block")
            _done()
        else: raise Error(f"the {self.kind} {self.name!r} has no binding")
        self._binding = v
    # A texture by its handle (texture.get_handle()), without a unit
    @property
    def handle(self) -> int: return 0
    @handle.setter
    def handle(self, v: int):
        self._need("uniform")
        cygl_uniform_handle(self.ctx._c, self._p, self.location, v)
        _done()

_STAGES = {"vertex shader": 0x8B31, "fragment shader": 0x8B30, "geometry shader": 0x8DD9, "tessellation control shader": 0x8E88,
    "tessellation evaluation shader": 0x8E87, "compute shader": 0x91B9}

# The number of the line that a message of the driver is about, or 0: "0:12: ...", "0(12) : ...", "ERROR: 0:12: ..."
def _line_of(message: str) -> int:
    at = message.find("0:")
    if at < 0: at = message.find("0(")
    if at < 0 or (at > 0 and message[at - 1].isdigit()): return 0
    n = 0
    for ch in message[at + 2:]:
        if not ch.isdigit(): break
        n = n * 10 + int(ch)
    return n
# The log of the driver, with the lines of the source that it is about
def _explain(log: str, source: str) -> str:
    lines = source.split("\n")
    out: list[str] = []
    seen: set[int] = set()
    for m in log.strip().split("\n"):
        out.append(m.strip())
        n = _line_of(m)
        if 0 < n <= len(lines) and n not in seen:
            seen.add(n)
            out.append(f"    line {n}: {lines[n - 1].strip()}")
    return "\n".join(out)

class Program:
    ctx: Context
    glo: int
    _h: File?
    _members: dict[str, Uniform]
    label: str = ""
    # of a program with a geometry shader
    geometry_input: int = -1
    geometry_output: int = -1
    geometry_vertices: int = 0
    is_transform: bool = False      # has varyings for vao.transform()

    def __repr__(self) -> str: return f"<Program {self.glo}: {', '.join(self._members.keys())}>"
    def __getitem__(self, name: str) -> Uniform:
        m = self._members.get(name)
        if m is None: self._unknown(name)
        return m
    def _unknown(self, name: str) -> Never: raise KeyError(f"the program has no {name!r}; it has: {', '.join(self._members.keys())} (names that no shader uses are removed by the driver)")
    def __setitem__(self, name: str, value): self[name].value = value
    def __contains__(self, name: str) -> bool: return name in self._members
    def __iter__(self) -> Iterator[str]:
        for k in self._members.keys(): yield k
    def __len__(self) -> int: return len(self._members)
    def get(self, name: str, default: Uniform? = None) -> Uniform?: return self._members.get(name) ?? default
    # Sets a value if the program has the name: for code that works with several shaders
    def set(self, name: str, value) -> bool:
        m = self._members.get(name)
        if m is None: return False
        m.value = value
        return True
    # The translated program, to skip the translation the next time: ctx.program_binary(format, data)
    def binary(self) -> (int, bytes):
        n = cygl_binary_size(self.ctx._c, self.glo)
        out = [u8(0)] * n
        if n == 0: return 0, out
        return cygl_binary(self.ctx._c, self.glo, out, n), out
    def release(self):
        h = self._h
        if h is not None: cygl_release(h)

class ComputeShader(Program):
    # Starts group_x * group_y * group_z groups of the size that the shader names
    def run(self, group_x: int = 1, group_y: int = 1, group_z: int = 1):
        if group_x < 0 or group_y < 0 or group_z < 0: raise ValueError("the number of groups is negative")
        cygl_dispatch(self.ctx._c, self.glo, group_x, group_y, group_z)
        _done()
    # The numbers of groups are three u32 in a buffer
    def run_indirect(self, buffer: Buffer, offset: int = 0):
        _inside(offset, 12, buffer.size, "a buffer")
        cygl_dispatch_indirect(self.ctx._c, self.glo, buffer.glo, offset)
        _done()
    @property
    def local_size(self) -> (int, int, int):
        c = self.ctx._c
        return (cygl_program_int(c, self.glo, 0x8267, 0), cygl_program_int(c, self.glo, 0x8267, 1), cygl_program_int(c, self.glo, 0x8267, 2))

# ---------------------------------------------------------------- vertex arrays

# One element of a format like "3f 2f1 4x1": how many numbers of which type
struct _Element:
    count: int
    kind: str                       # f i u x nf ni nu
    size: int                       # bytes of one number
class _Layout:
    elements: list[_Element]
    stride: int
    divisor: int                    # 0: per vertex, n: the same for n instances
def _layout(fmt: str) -> _Layout:
    text, _, per = fmt.partition("/")
    out: list[_Element] = []
    stride = 0
    for word in text.split():
        i = 0
        while i < len(word) and word[i].isdigit(): i += 1
        k = i
        while k < len(word) and word[k].isalpha(): k += 1
        count = int(word[:i]) if i else 1
        kind = word[i:k]
        size = int(word[k:]) if word[k:].isdigit() else 0 if word[k:] else 1 if kind == "x" else 4
        good = kind == "x" and size in (1, 2, 4, 8) or kind == "f" and size in (1, 2, 4, 8) or kind in ("i", "u") and size in (1, 2, 4) or kind in ("ni", "nu") and size in (1, 2, 4)
        if not good or count < 1: raise ValueError(f"wrong element {word!r} in the format {fmt!r}: 3f, 2f2, 4f1, 1i, 4u1, 2nu2, 4x1 ... are possible")
        out.append(_Element(count, kind, size))
        stride += count * size
    per = per.strip()
    divisor = 0
    if per.endswith("i"): divisor = int(per[:-1]) if len(per) > 1 else 1
    elif per == "r": divisor = 0x7FFFFFFF
    elif per not in ("", "v"): raise ValueError(f"wrong ending /{per} of the format {fmt!r}: /v, /i, /2i or /r")
    if not out: raise ValueError("a buffer needs a format like '3f 2f'")
    return _Layout(out, stride, divisor)
def _number_type(e: _Element) -> int:
    if e.kind == "f": return 0x1401 if e.size == 1 else 0x140B if e.size == 2 else 0x1406 if e.size == 4 else 0x140A
    return (0x1400 if e.size == 1 else 0x1402 if e.size == 2 else 0x1404) + (1 if e.kind[-1] == "u" else 0)

struct _Part:
    buffer: Buffer
    fmt: str
    names: list[str]
def _part_of(t) -> _Part:
    if isinstance(t, tuple):
        fmt = ""
        names: list[str] = []
        for x in t:
            if isinstance(x, str):
                if not fmt: fmt = x
                else: names.extend(x.split())
        return _Part(t[0], fmt, names)
    else:                           # [] has elements of no type yet: they get this one
        part: (Buffer, str, str) = t
        return _Part(part[0], part[1], part[2].split())

class VertexArray:
    ctx: Context
    program: Program
    glo: int
    _h: File
    index_buffer: Buffer?
    index_element_size: int
    mode: int
    vertices: int = -1              # how many are drawn when render() does not say it
    instances: int = 1
    _parts: list[_Part] = []
    _strides: list[int] = []
    _starts: list[int] = []
    _divisors: list[int] = []

    def __repr__(self) -> str: return f"<VertexArray {self.glo}: {self.vertices} vertices>"
    def _add(self, p: _Part, skip_errors: bool):
        l = _layout(p.fmt)
        want = sum([1 for e in l.elements if e.kind != "x"])
        if want != len(p.names): raise ValueError(f"the format {p.fmt!r} has {want} elements, but there are {len(p.names)} names")
        slot = len(self._parts)
        at = k = 0
        for e in l.elements:
            if e.kind != "x":
                self._attribute(p.names[k], slot, e, at, skip_errors)
                k += 1
            at += e.count * e.size
        self._slot(p, l.stride, 0, l.divisor)
    def _slot(self, p: _Part, stride: int, start: int, divisor: int):
        if stride > 2048: raise ValueError(f"{stride} bytes for a vertex are too many")
        cygl_vertex_buffer(self.ctx._c, self.glo, len(self._parts), p.buffer.glo, start, stride, divisor)
        self._parts.append(p)
        self._strides.append(stride)
        self._starts.append(start)
        self._divisors.append(divisor)
    def _attribute(self, name: str, slot: int, e: _Element, at: int, skip_errors: bool):
        m = self.program._members.get(name)
        if m is None or m.kind != "attribute":
            if skip_errors: return
            have = ", ".join([x.name for x in self.program._members.values() if x.kind == "attribute"])
            raise Error(f"the program has no attribute {name!r}; it has: {have} (attributes that the shader does not use are removed by the driver; skip_errors=True ignores them)")
        wanted = cygl_type_kind(m.gl_type)      # the letter of the type in the shader
        columns = {0x8B5A: 2, 0x8B5B: 3, 0x8B5C: 4, 0x8B65: 2, 0x8B66: 2, 0x8B67: 3, 0x8B68: 3, 0x8B69: 4, 0x8B6A: 4}.get(m.gl_type, 1) * m.array_length
        if e.count % columns != 0 or e.count // columns > 4: raise ValueError(f"{e.count} numbers do not fit the attribute {name!r}, a {_type_name(m.gl_type)}")
        whole = wanted == ord("i") or wanted == ord("u")
        if whole and e.kind not in ("i", "u"): raise ValueError(f"the attribute {name!r} is a {_type_name(m.gl_type)}: its format is i or u, not {e.kind}")
        kind = 2 if whole else 3 if wanted == ord("d") else 1 if e.kind[0] == "n" or e.kind == "f" and e.size == 1 else 0
        for i in range(columns): cygl_vertex_attribute(self.ctx._c, self.glo, m.location + i, slot, e.count // columns, _number_type(e), kind, at + i * (e.count // columns) * e.size)
    # One attribute from anywhere in a buffer. cls is "f", "i" or "d" as in Python and is found out by itself
    def bind(self, attribute: int, cls: str, buffer: Buffer, fmt: str, *, offset: int = 0, stride: int = 0, divisor: int = 0, normalize: bool = False):
        l = _layout(fmt)
        e = l.elements[0]
        kind = 2 if cls == "i" else 3 if cls == "d" else 1 if normalize or e.kind[0] == "n" else 0
        cygl_vertex_attribute(self.ctx._c, self.glo, attribute, len(self._parts), e.count, _number_type(e), kind, 0)
        self._slot(_Part(buffer, fmt, []), stride if stride > 0 else l.stride, offset, divisor)
        self._measure()
        _made("binding an attribute")
    # How many vertices and instances the buffers hold; -1 when no buffer limits them
    def _room(self, instances: bool) -> int:
        best = -1
        for i in range(len(self._parts)):
            d = self._divisors[i]
            if self._strides[i] == 0 or (d > 0) != instances: continue
            n = (self._parts[i].buffer.size - self._starts[i]) // self._strides[i]
            if instances: n = min(n * d, 0x7FFFFFFF)
            best = n if best < 0 else min(best, n)
        return best
    def _measure(self):
        ib = self.index_buffer
        self.vertices = ib.size // self.index_element_size if ib is not None else self._room(False)
        n = self._room(True)
        self.instances = 1 if n < 0 or n == 0x7FFFFFFF else n
    def _index_type(self) -> int: return 0 if self.index_buffer is None else 0x1405 if self.index_element_size == 4 else 0x1403 if self.index_element_size == 2 else 0x1401

    # Draws. first: number of the first vertex or index; base_vertex is added to every index; gl_BaseInstance and per-instance data begin at base_instance
    def render(self, mode: int? = None, vertices: int = -1, *, first: int = 0, instances: int = -1, base_vertex: int = 0, base_instance: int = 0):
        if self.glo == 0: raise Error("the vertex array has been released")
        n = vertices if vertices >= 0 else self.vertices - first if vertices == -1 and self.vertices >= 0 else -1
        if n < 0: raise Error("the number of vertices is not known: no buffer tells it, so render() needs vertices=")
        k = instances if instances >= 0 else self.instances
        ib = self.index_buffer
        room = ib.size // self.index_element_size if ib is not None else self._room(False)
        if first < 0 or (room >= 0 and n > room - first): raise ValueError(f"{n} {'indices' if ib is not None else 'vertices'} from {first} on were asked for, but the buffers have {room}")
        if base_instance < 0 or n > 0x7FFFFFFF: raise ValueError("wrong number of vertices or instances")
        if self._divisors:
            most = self._room(True)
            if most >= 0 and k > 0 and base_instance + k > most: raise ValueError(f"{k} instances from {base_instance} on were asked for, but the buffers have {most}")
        cygl_draw(self.ctx._c, self.program.glo, self.glo, mode ?? self.mode, self._index_type(), first, n, k, base_vertex, base_instance)
        _done()
    # `count` draws whose numbers stand in a buffer, 5 u32 each: vertices, instances, first, base vertex, base instance. Without an index buffer base vertex
    # is missing from the command of OpenGL, which has only 4: stride=16 or 20 tells how far they are apart. counts: a buffer with a u32 for the number
    # of draws at counts_offset, so that a compute shader can decide it; `count` is the most then.
    def render_indirect(self, buffer: Buffer, mode: int? = None, count: int = -1, *, first: int = 0, stride: int = 20, counts: Buffer? = None, counts_offset: int = 0):
        n = count if count >= 0 else buffer.size // stride - first
        need = 20 if self.index_buffer is not None else 16
        if stride < need or stride % 4 != 0: raise ValueError(f"wrong stride {stride}")
        if n == 0: return
        _inside(first * stride, (n - 1) * stride + need, buffer.size, "a buffer")
        glo = 0
        if counts is not None:
            _inside(counts_offset, 4, counts.size, "a buffer")
            glo = counts.glo
        cygl_draw_indirect(self.ctx._c, self.program.glo, self.glo, mode ?? self.mode, self._index_type(), buffer.glo, first * stride, n, stride, glo, counts_offset)
        _done()
    # Runs the shaders and keeps the varyings of the program in a buffer, or in one buffer for each; nothing is drawn
    def transform(self, buffer, mode: int? = None, vertices: int = -1, *, first: int = 0, instances: int = -1, buffer_offset: int = 0):
        if not self.program.is_transform: raise Error("the program was made without varyings=")
        m = mode ?? self.mode
        out = self.program.geometry_output
        kind = {-1: m, 0: 0, 3: 1, 5: 4}.get(out, 0) if out >= 0 else 0 if m == 0 else 1 if m in (1, 2, 3, 10, 11) else 4
        if isinstance(buffer, Buffer): buffer._bind(0x8C8E, 0, buffer_offset, -1)
        else:
            for i, b in enumerate(buffer): b._bind(0x8C8E, i, buffer_offset, -1)
        cygl_feedback_begin(self.ctx._c, self.program.glo, kind, True)
        try: self.render(m, vertices, first=first, instances=instances)
        finally: cygl_feedback_end(self.ctx._c)
        _made("transform")
    def release(self):
        cygl_release(self._h)
        self.glo = 0

# ---------------------------------------------------------------- pictures: textures and renderbuffers

# How the pixels lie in memory and on the card
struct _Format:
    internal: int
    format: int
    type: int
    pixel: int                      # bytes of a pixel in memory
    kind: str                       # f i u: what a clear needs
def _format_of(components: int, dtype: str, internal: int = 0) -> _Format:
    if not 1 <= components <= 4: raise ValueError(f"a pixel has 1 to 4 components, not {components}")
    k = components - 1
    base = [0x1903, 0x8227, 0x1907, 0x1908][k]
    whole = [0x8D94, 0x8228, 0x8D98, 0x8D99][k]
    r = _Format(0, base, 0x1401, components, "f")
    if dtype == "f1" or dtype == "nu1": r.internal = [0x8229, 0x822B, 0x8051, 0x8058][k]
    elif dtype == "f2": r = _Format([0x822D, 0x822F, 0x881B, 0x881A][k], base, 0x140B, 2 * components, "f")
    elif dtype == "f4": r = _Format([0x822E, 0x8230, 0x8815, 0x8814][k], base, 0x1406, 4 * components, "f")
    elif dtype == "nu2": r = _Format([0x822A, 0x822C, 0x8054, 0x805B][k], base, 0x1403, 2 * components, "f")
    elif dtype == "ni1": r = _Format([0x8F94, 0x8F95, 0x8F96, 0x8F97][k], base, 0x1400, components, "f")
    elif dtype == "ni2": r = _Format([0x8F98, 0x8F99, 0x8F9A, 0x8F9B][k], base, 0x1402, 2 * components, "f")
    elif dtype == "u1": r = _Format([0x8232, 0x8238, 0x8D7D, 0x8D7C][k], whole, 0x1401, components, "u")
    elif dtype == "u2": r = _Format([0x8234, 0x823A, 0x8D77, 0x8D76][k], whole, 0x1403, 2 * components, "u")
    elif dtype == "u4": r = _Format([0x8236, 0x823C, 0x8D71, 0x8D70][k], whole, 0x1405, 4 * components, "u")
    elif dtype == "i1": r = _Format([0x8231, 0x8237, 0x8D8F, 0x8D8E][k], whole, 0x1400, components, "i")
    elif dtype == "i2": r = _Format([0x8233, 0x8239, 0x8D89, 0x8D88][k], whole, 0x1402, 2 * components, "i")
    elif dtype == "i4": r = _Format([0x8235, 0x823B, 0x8D83, 0x8D82][k], whole, 0x1404, 4 * components, "i")
    else: raise ValueError(f"wrong dtype {dtype!r}: f1 f2 f4 u1 u2 u4 i1 i2 i4 nu2 ni1 ni2 are possible")
    if internal: r.internal = internal
    return r
def _depth_format(bits: int) -> _Format:
    if bits not in (16, 24, 32): raise ValueError(f"a depth has 16, 24 or 32 bits, not {bits}")
    return _Format(0x81A5 if bits == 16 else 0x81A6 if bits == 24 else 0x8CAC, 0x1902, 0x1406, 4, "d")
# Bytes of w x h x d pixels whose rows begin at multiples of `alignment`
def _bytes_of(f: _Format, w: int, h: int, d: int, alignment: int) -> int:
    if alignment not in (1, 2, 4, 8): raise ValueError(f"wrong alignment {alignment}: 1, 2, 4 or 8")
    return -(-w * f.pixel // alignment) * alignment * h * d

# Conditions of ctx.depth_func, texture.compare_func ...
def _condition(s: str) -> int:
    i = ["0", "<", "==", "<=", ">", "!=", ">=", "1"].index(s) if s in ("0", "<", "==", "<=", ">", "!=", ">=", "1") else -1
    if i < 0: raise ValueError(f"wrong condition {s!r}: one of 0 < == <= > != >= 1")
    return 0x200 + i

# What a framebuffer can draw into
class Attachment:
    ctx: Context
    glo: int
    width: int
    height: int
    samples: int
    components: int
    dtype: str
    depth: bool
    _f: _Format
    _h: File?
    _level: int = 0
    _layer: int = -1
    _render: bool = False           # a renderbuffer
    def release(self):
        h = self._h
        if h is not None: cygl_release(h)
        self.glo = 0

class Renderbuffer(Attachment):
    @property
    def size(self) -> (int, int): return (self.width, self.height)
    def __repr__(self) -> str: return f"<Renderbuffer {self.glo}: {self.width} x {self.height}>"

# One layer of a texture array, side of a cube or level of a texture, as a target
class Layer(Attachment):
    texture: _Picture
    @property
    def size(self) -> (int, int): return (self.width, self.height)

# What the kinds of textures have in common
class _Picture(Attachment):
    layers: int = 1                 # or the third dimension
    _target: int = 0x0DE1
    _fixed: bool = False            # made with levels=
    levels: int = 1
    _filter: (int, int) = (0x2601, 0x2601)
    _repeat: (bool, bool, bool) = (True, True, True)
    _aniso: float = 1.0
    _swizzle: str = "RGBA"
    _compare: str = ""

    def _flat(self) -> bool: return self._target == 0x0DE1 or self._target == 0x9100
    def _box(self, level: int) -> (int, int, int):
        if self.glo == 0: raise Error("the texture has been released")
        if level < 0 or level > 15: raise ValueError(f"wrong level {level}")
        d = max(1, self.layers >> level) if self._target == 0x806F else self.layers
        return (max(1, self.width >> level), max(1, self.height >> level), d)
    def _put(self, data, x: int, y: int, z: int, w: int, h: int, d: int, level: int, alignment: int, offset: int):
        if self.samples > 0: raise Error("a texture with several samples per pixel cannot be written")
        bw, bh, bd = self._box(level)
        if min(x, y, z, w, h, d) < 0 or w > bw - x or h > bh - y or d > bd - z: raise ValueError(f"{w} x {h} x {d} pixels at ({x}, {y}, {z}) are not inside of {bw} x {bh} x {bd}")
        need = _bytes_of(self._f, w, h, d, alignment)
        if isinstance(data, Buffer):
            _inside(offset, need, data.size, "a buffer")
            cygl_texture_write(self.ctx._c, self.glo, self._flat(), level, x, y, z, w, h, d, self._f.format, self._f.type, alignment, _nothing, offset, data.glo)
        else:
            xs = _plain(data)
            if _size(xs) != need: raise ValueError(f"{w} x {h}{f' x {d}' if d > 1 else ''} pixels of {self._f.pixel} bytes are {need} bytes, but the data has {_size(xs)}")
            cygl_texture_write(self.ctx._c, self.glo, self._flat(), level, x, y, z, w, h, d, self._f.format, self._f.type, alignment, xs, 0, 0)
        _made("writing a texture")
    def _get(self, x: int, y: int, z: int, w: int, h: int, d: int, level: int, alignment: int) -> bytes:
        if self.samples > 0: raise Error("a texture with several samples per pixel cannot be read; copy it into another one with ctx.copy_framebuffer()")
        n = _bytes_of(self._f, w, h, d, alignment)
        out = [u8(0)] * n
        cygl_texture_read(self.ctx._c, self.glo, level, x, y, z, w, h, d, self._f.format, self._f.type, alignment, out, 0, n, 0)
        _made("reading a texture")
        return out
    # Into a buffer on the card, or into bytes
    def _get_into(self, buffer, z: int, d: int, level: int, alignment: int, offset: int):
        w, h, _ = self._box(level)
        n = _bytes_of(self._f, w, h, d, alignment)
        if isinstance(buffer, Buffer):
            _inside(offset, n, buffer.size, "a buffer")
            cygl_texture_read(self.ctx._c, self.glo, level, 0, 0, z, w, h, d, self._f.format, self._f.type, alignment, _nothing, offset, n, buffer.glo)
        else:
            _inside(offset, n, _size(buffer), "a list")
            cygl_texture_read(self.ctx._c, self.glo, level, 0, 0, z, w, h, d, self._f.format, self._f.type, alignment, buffer, offset, n, 0)
        _made("reading a texture")

    # Makes the levels after `base`, each half as big as the one before, up to max_level
    def build_mipmaps(self, base: int = 0, max_level: int = 1000):
        if base < 0 or base > max_level: raise ValueError(f"wrong levels {base} to {max_level}")
        most = max(self.width, self.height, self.layers if self._target == 0x806F else 1).bit_length() - 1
        if self._fixed: most = min(most, self.levels - 1)
        cygl_texture_int(self.ctx._c, self.glo, 0x813C, base)
        cygl_texture_int(self.ctx._c, self.glo, 0x813D, min(most, max_level))
        cygl_texture_mipmaps(self.ctx._c, self.glo)
        _made("mipmaps")
        self.levels = min(most, max_level) + 1
        if most > 0: self.filter = (LINEAR_MIPMAP_LINEAR, LINEAR)
    # The unit that a sampler of a shader looks at
    def use(self, location: int = 0):
        if location < 0 or location >= self.ctx.max_texture_units: raise ValueError(f"wrong texture unit {location}")
        if self.glo == 0: raise Error("the texture has been released")
        cygl_texture_use(self.ctx._c, location, self.glo)
        self.ctx._units[location] = self
        _done()
    def assign(self, index: int) -> (Attachment, int): return (self, index)
    # For image2D and the like in shaders. layer: one layer of an array instead of all
    def bind_to_image(self, unit: int, read: bool = True, write: bool = True, level: int = 0, format: int = 0, layer: int = -1):
        if not read and not write: raise ValueError("an image that is neither read nor written")
        f = format if format else self._f.internal
        cygl_image_use(self.ctx._c, unit, self.glo, level, layer, 0x88BA if read and write else 0x88B8 if read else 0x88B9, f)
        _made("binding an image")
        self.ctx._images[unit] = self
    # A number for shaders with GL_ARB_bindless_texture. After that the texture cannot be changed except for its pixels.
    def get_handle(self, resident: bool = True) -> int:
        if not cygl_has_handles(): raise Error("this driver has no texture handles")
        h = cygl_texture_handle(self.ctx._c, self.glo, resident)
        _made("a texture handle")
        return h
    # Fills everything, or a box (x, y, z, w, h, d), with one pixel, given as in memory
    def clear(self, pixel, *, level: int = 0, box: (int, int, int, int, int, int)? = None):
        xs = _plain(pixel)
        if _size(xs) != self._f.pixel: raise ValueError(f"a pixel of this texture has {self._f.pixel} bytes, not {_size(xs)}")
        w, h, d = self._box(level)
        b = box ?? (0, 0, 0, w, h, d)
        if min(b) < 0 or b[3] > w - b[0] or b[4] > h - b[1] or b[5] > d - b[2]: raise ValueError(f"the box {b} is not inside of {w} x {h} x {d}")
        cygl_texture_fill(self.ctx._c, self.glo, level, b[0], b[1], b[2], b[3], b[4], b[5], self._f.format, self._f.type, xs)
        _made("clearing a texture")
    def _target_of(self, layer: int, level: int) -> Layer:
        w, h, d = self._box(level)
        if layer >= d: raise ValueError(f"layer {layer} of {d}")
        return Layer(self.ctx, self.glo, w, h, self.samples, self.components, self.dtype, self.depth, self._f, self._h, level, layer, False, self)

    @property
    def filter(self) -> (int, int): return self._filter
    @filter.setter
    def filter(self, v: (int, int)):
        if v[0] not in (NEAREST, LINEAR, NEAREST_MIPMAP_NEAREST, LINEAR_MIPMAP_NEAREST, NEAREST_MIPMAP_LINEAR, LINEAR_MIPMAP_LINEAR) or v[1] not in (NEAREST, LINEAR):
            raise ValueError("a filter is a pair: one of the six for making smaller, NEAREST or LINEAR for making bigger")
        cygl_texture_int(self.ctx._c, self.glo, 0x2801, v[0])
        cygl_texture_int(self.ctx._c, self.glo, 0x2800, v[1])
        self._filter = v
        _done()
    @property
    def repeat_x(self) -> bool: return self._repeat[0]
    @repeat_x.setter
    def repeat_x(self, v: bool):
        cygl_texture_int(self.ctx._c, self.glo, 0x2802, 0x2901 if v else 0x812F)
        self._repeat = (v, self._repeat[1], self._repeat[2])
    @property
    def repeat_y(self) -> bool: return self._repeat[1]
    @repeat_y.setter
    def repeat_y(self, v: bool):
        cygl_texture_int(self.ctx._c, self.glo, 0x2803, 0x2901 if v else 0x812F)
        self._repeat = (self._repeat[0], v, self._repeat[2])
    @property
    def repeat_z(self) -> bool: return self._repeat[2]
    @repeat_z.setter
    def repeat_z(self, v: bool):
        cygl_texture_int(self.ctx._c, self.glo, 0x8072, 0x2901 if v else 0x812F)
        self._repeat = (self._repeat[0], self._repeat[1], v)
    # 1 to 16: sharpness of surfaces that are seen from the side
    @property
    def anisotropy(self) -> float: return self._aniso
    @anisotropy.setter
    def anisotropy(self, v: float):
        self._aniso = min(max(v, 1.0), self.ctx.max_anisotropy)
        cygl_texture_float(self.ctx._c, self.glo, 0x84FE, self._aniso)
        _done()
    # Which component the shader sees where: "BGRA", "RRR1"
    @property
    def swizzle(self) -> str: return self._swizzle
    @swizzle.setter
    def swizzle(self, v: str):
        s = v.upper() + "RGBA"[len(v):]
        if len(v) > 4 or any(ch not in "RGBA01" for ch in s): raise ValueError(f"wrong swizzle {v!r}: up to four of the letters RGBA01")
        n = [{"R": 0x1903, "G": 0x1904, "B": 0x1905, "A": 0x1906, "0": 0, "1": 1}[ch] for ch in s]
        cygl_texture_swizzle(self.ctx._c, self.glo, n[0], n[1], n[2], n[3])
        self._swizzle = s
        _done()
    # For sampler2DShadow: "<=" gives the part of the samples whose depth is greater than or equal to the one asked for. "" switches it off
    @property
    def compare_func(self) -> str: return self._compare
    @compare_func.setter
    def compare_func(self, v: str):
        if not self.depth: raise Error("only a depth texture can compare")
        cygl_texture_int(self.ctx._c, self.glo, 0x884C, 0x884E if v else 0)
        if v: cygl_texture_int(self.ctx._c, self.glo, 0x884D, _condition(v))
        self._compare = v
        _done()
    # Colour outside of the picture, instead of repeating it or its edge
    def set_border(self, r: float, g: float = 0.0, b: float = 0.0, a: float = 0.0):
        cygl_texture_border(self.ctx._c, self.glo, r, g, b, a)
        for n in (0x2802, 0x2803, 0x8072): cygl_texture_int(self.ctx._c, self.glo, n, 0x812D)
        _done()

class Texture(_Picture):
    @property
    def size(self) -> (int, int): return (self.width, self.height)
    def __repr__(self) -> str: return f"<Texture {self.glo}: {self.width} x {self.height}, {self.components} x {self.dtype}>"
    # The whole picture, or a part: viewport is (width, height) or (x, y, width, height). The data may be a Buffer
    def write(self, data, viewport=None, *, level: int = 0, alignment: int = 1, offset: int = 0):
        if viewport is None:
            w, h, _ = self._box(level)
            self._put(data, 0, 0, 0, w, h, 1, level, alignment, offset)
        else:
            v = _area(viewport)
            self._put(data, v[0], v[1], 0, v[2], v[3], 1, level, alignment, offset)
    def read(self, *, level: int = 0, alignment: int = 1) -> bytes:
        w, h, _ = self._box(level)
        return self._get(0, 0, 0, w, h, 1, level, alignment)
    def read_into(self, buffer, *, level: int = 0, alignment: int = 1, write_offset: int = 0): self._get_into(buffer, 0, 1, level, alignment, write_offset)
    # A smaller level as a target of drawing
    def level(self, n: int) -> Layer: return self._target_of(-1, n)

# Pictures of one size, numbered: the third coordinate of a sampler2DArray is the number
class TextureArray(_Picture):
    @property
    def size(self) -> (int, int, int): return (self.width, self.height, self.layers)
    def __repr__(self) -> str: return f"<TextureArray {self.glo}: {self.width} x {self.height} x {self.layers}, {self.components} x {self.dtype}>"
    # Everything, or the box (x, y, layer, width, height, layers)
    def write(self, data, viewport=None, *, level: int = 0, alignment: int = 1, offset: int = 0):
        if viewport is None:
            w, h, d = self._box(level)
            self._put(data, 0, 0, 0, w, h, d, level, alignment, offset)
        else:
            v = _area(viewport)
            if len(v) != 6: raise ValueError("a box is (width, height, layers) or (x, y, layer, width, height, layers)")
            self._put(data, v[0], v[1], v[2], v[3], v[4], v[5], level, alignment, offset)
    def write_layer(self, layer: int, data, *, level: int = 0, alignment: int = 1):
        w, h, _ = self._box(level)
        self._put(data, 0, 0, layer, w, h, 1, level, alignment, 0)
    def read(self, *, level: int = 0, alignment: int = 1) -> bytes:
        w, h, d = self._box(level)
        return self._get(0, 0, 0, w, h, d, level, alignment)
    def read_layer(self, layer: int, *, level: int = 0, alignment: int = 1) -> bytes:
        w, h, d = self._box(level)
        if not 0 <= layer < d: raise ValueError(f"layer {layer} of {d}")
        return self._get(0, 0, layer, w, h, 1, level, alignment)
    def read_into(self, buffer, *, level: int = 0, alignment: int = 1, write_offset: int = 0): self._get_into(buffer, 0, self._box(level)[2], level, alignment, write_offset)
    # One layer as a target of drawing: ctx.framebuffer(depth_attachment=shadows.layer(2))
    def layer(self, i: int, level: int = 0) -> Layer:
        if i < 0: raise ValueError(f"wrong layer {i}")
        return self._target_of(i, level)

class Texture3D(TextureArray):
    @property
    def depth_size(self) -> int: return self.layers
    def __repr__(self) -> str: return f"<Texture3D {self.glo}: {self.width} x {self.height} x {self.layers}, {self.components} x {self.dtype}>"

# Six square pictures: right, left, top, bottom, front, back (+x -x +y -y +z -z)
class TextureCube(_Picture):
    @property
    def size(self) -> (int, int): return (self.width, self.height)
    def __repr__(self) -> str: return f"<TextureCube {self.glo}: {self.width} x {self.height}, {self.components} x {self.dtype}>"
    def write(self, face: int, data, viewport=None, *, level: int = 0, alignment: int = 1):
        if not 0 <= face < 6: raise ValueError(f"a cube has the faces 0 to 5, not {face}")
        if viewport is None:
            w, h, _ = self._box(level)
            self._put(data, 0, 0, face, w, h, 1, level, alignment, 0)
        else:
            v = _area(viewport)
            self._put(data, v[0], v[1], face, v[2], v[3], 1, level, alignment, 0)
    def read(self, face: int, *, level: int = 0, alignment: int = 1) -> bytes:
        if not 0 <= face < 6: raise ValueError(f"a cube has the faces 0 to 5, not {face}")
        w, h, _ = self._box(level)
        return self._get(0, 0, face, w, h, 1, level, alignment)
    def face(self, i: int, level: int = 0) -> Layer:
        if i < 0: raise ValueError(f"wrong face {i}")
        return self._target_of(i, level)

_nothing: list[u8] = [u8(0)]

# How a texture is read, apart from the texture: texture.use(3) and sampler.use(3)
class Sampler:
    ctx: Context
    glo: int
    _h: File
    texture: _Picture? = None
    _filter: (int, int) = (0x2601, 0x2601)
    _aniso: float = 1.0
    _compare: str = ""
    _lod: (float, float) = (-1000.0, 1000.0)
    _border: (float, float, float, float) = (0.0, 0.0, 0.0, 0.0)
    _repeat: (bool, bool, bool) = (True, True, True)
    def _wrap(self, name: int, v: bool): cygl_sampler_int(self.ctx._c, self.glo, name, 0x2901 if v else 0x812F)
    @property
    def filter(self) -> (int, int): return self._filter
    @filter.setter
    def filter(self, v: (int, int)):
        cygl_sampler_int(self.ctx._c, self.glo, 0x2801, v[0])
        cygl_sampler_int(self.ctx._c, self.glo, 0x2800, v[1])
        self._filter = v
        _made("the filter of a sampler")
    @property
    def repeat_x(self) -> bool: return self._repeat[0]
    @repeat_x.setter
    def repeat_x(self, v: bool):
        self._wrap(0x2802, v)
        self._repeat = (v, self._repeat[1], self._repeat[2])
    @property
    def repeat_y(self) -> bool: return self._repeat[1]
    @repeat_y.setter
    def repeat_y(self, v: bool):
        self._wrap(0x2803, v)
        self._repeat = (self._repeat[0], v, self._repeat[2])
    @property
    def repeat_z(self) -> bool: return self._repeat[2]
    @repeat_z.setter
    def repeat_z(self, v: bool):
        self._wrap(0x8072, v)
        self._repeat = (self._repeat[0], self._repeat[1], v)
    @property
    def anisotropy(self) -> float: return self._aniso
    @anisotropy.setter
    def anisotropy(self, v: float):
        self._aniso = min(max(v, 1.0), self.ctx.max_anisotropy)
        cygl_sampler_float(self.ctx._c, self.glo, 0x84FE, self._aniso)
    @property
    def compare_func(self) -> str: return self._compare
    @compare_func.setter
    def compare_func(self, v: str):
        on = v != "" and v != "?"
        cygl_sampler_int(self.ctx._c, self.glo, 0x884C, 0x884E if on else 0)
        if on: cygl_sampler_int(self.ctx._c, self.glo, 0x884D, _condition(v))
        self._compare = v if on else ""
    @property
    def border_color(self) -> (float, float, float, float): return self._border
    @border_color.setter
    def border_color(self, v: (float, float, float, float)):
        for n in (0x2802, 0x2803, 0x8072): cygl_sampler_int(self.ctx._c, self.glo, n, 0x812D)
        cygl_sampler_border(self.ctx._c, self.glo, v[0], v[1], v[2], v[3])
        self._border = v
    @property
    def min_lod(self) -> float: return self._lod[0]
    @min_lod.setter
    def min_lod(self, v: float):
        cygl_sampler_float(self.ctx._c, self.glo, 0x813A, v)
        self._lod = (v, self._lod[1])
    @property
    def max_lod(self) -> float: return self._lod[1]
    @max_lod.setter
    def max_lod(self, v: float):
        cygl_sampler_float(self.ctx._c, self.glo, 0x813B, v)
        self._lod = (self._lod[0], v)
    def use(self, location: int = 0):
        if location < 0 or location >= self.ctx.max_texture_units: raise ValueError(f"wrong texture unit {location}")
        t = self.texture
        if t is not None: t.use(location)
        cygl_sampler_use(self.ctx._c, location, self.glo)
        self.ctx._samplers[location] = self
        _done()
    def clear(self, location: int = 0): cygl_sampler_use(self.ctx._c, location, 0)
    def assign(self, index: int) -> (Sampler, int): return (self, index)
    def release(self): cygl_release(self._h)

# ---------------------------------------------------------------- framebuffers

class Framebuffer:
    ctx: Context
    glo: int
    _h: File?                       # None: the window, or one that belongs to somebody else
    color_attachments: list[Attachment]
    depth_attachment: Attachment?
    width: int
    height: int
    samples: int
    _viewport: (int, int, int, int)
    _scissor: (int, int, int, int)? = None
    _mask: (bool, bool, bool, bool) = (True, True, True, True)
    _depth_mask: bool = True

    def __repr__(self) -> str: return f"<Framebuffer {self.glo}: {self.width} x {self.height}>"
    @property
    def size(self) -> (int, int): return (self.width, self.height)
    def _active(self) -> bool: return self.ctx._fbo is self
    # From now on everything is drawn into this one
    def use(self):
        c = self.ctx._c
        cygl_framebuffer_use(c, self.glo)
        self.ctx._fbo = self
        self._apply()
        _done()
    def _apply(self):
        c = self.ctx._c
        v = self._viewport
        cygl_viewport(c, v[0], v[1], v[2], v[3])
        s = self._scissor
        cygl_enable(c, 0x0C11, s is not None)
        if s is not None: cygl_scissor(c, s[0], s[1], s[2], s[3])
        m = self._mask
        for i in range(max(1, len(self.color_attachments))): cygl_color_mask(c, i, m[0], m[1], m[2], m[3])
        cygl_set(c, 8, 1 if self._depth_mask else 0)
    @property
    def viewport(self) -> (int, int, int, int): return self._viewport
    @viewport.setter
    def viewport(self, v):
        n = _area(v)
        if n[2] < 0 or n[3] < 0: raise ValueError("a viewport has no negative size")
        self._viewport = (n[0], n[1], n[2], n[3])
        if self._active(): self._apply()
    # Nothing outside of this rectangle is changed. None: everything
    @property
    def scissor(self) -> (int, int, int, int)?: return self._scissor
    @scissor.setter
    def scissor(self, v: (int, int, int, int)?):
        self._scissor = v
        if self._active(): self._apply()
    @property
    def color_mask(self) -> (bool, bool, bool, bool): return self._mask
    @color_mask.setter
    def color_mask(self, v: (bool, bool, bool, bool)):
        self._mask = v
        if self._active(): self._apply()
    @property
    def depth_mask(self) -> bool: return self._depth_mask
    @depth_mask.setter
    def depth_mask(self, v: bool):
        self._depth_mask = v
        if self._active(): self._apply()
    @property
    def is_complete(self) -> bool: return cygl_framebuffer_status(self.ctx._c, self.glo) == 0x8CD5

    # Fills all colours and the depth. attachment: only that colour
    def clear(self, red: float = 0.0, green: float = 0.0, blue: float = 0.0, alpha: float = 0.0, depth: float = 1.0, *, viewport=None, color=None, attachment: int = -1):
        c = self.ctx._c
        r, g, b, a = red, green, blue, alpha
        if color is not None:
            n = [float(x) for x in color]
            if len(n) < 3: raise ValueError("a colour has 3 or 4 numbers")
            r, g, b = n[0], n[1], n[2]
            if len(n) > 3: a = n[3]
        if viewport is not None:
            cygl_enable(c, 0x0C11, True)
            v = _area(viewport)
            cygl_scissor(c, v[0], v[1], v[2], v[3])
        else: cygl_enable(c, 0x0C11, False)
        if attachment >= max(1, len(self.color_attachments)): raise ValueError(f"there is no colour {attachment}")
        for i in range(max(1, len(self.color_attachments)) if self.color_attachments or self.glo == 0 else 0):
            if attachment >= 0 and attachment != i: continue
            kind = self.color_attachments[i]._f.kind if self.color_attachments else "f"
            cygl_clear(c, self.glo, ord(kind), i, r, g, b, a)
        if attachment < 0 and (self.depth_attachment is not None or self.glo == 0):
            if not self._depth_mask: cygl_set(c, 8, 1)
            cygl_clear(c, self.glo, ord("d"), 0, depth, 0.0, 0.0, 0.0)
        now = self.ctx._fbo
        if now is not None: now._apply()
        _done()
    def _what(self, attachment: int, components: int, dtype: str) -> _Format:
        if attachment < -1 or attachment >= max(1, len(self.color_attachments)): raise ValueError(f"there is no colour {attachment}")
        if attachment < 0: return _depth_format(32)
        f = _format_of(components, dtype)
        if self.color_attachments and (self.color_attachments[attachment]._f.kind == "f") != (f.kind == "f"): raise ValueError(f"the target has pixels of the type {self.color_attachments[attachment].dtype}, not {dtype}")
        return f
    def _area(self, viewport) -> (int, int, int, int):
        if viewport is None: return (0, 0, self.width, self.height)
        else:
            v = _area(viewport)
            return (v[0], v[1], v[2], v[3])
    # The pixels as bytes, the lowest row first. attachment=-1 reads the depth, as f32
    def read(self, viewport=None, components: int = 3, *, attachment: int = 0, alignment: int = 1, dtype: str = "f1", clamp: bool = False) -> bytes:
        f = self._what(attachment, components, dtype)
        x, y, w, h = self._area(viewport)
        n = _bytes_of(f, w, h, 1, alignment)
        out = [u8(0)] * n
        cygl_read_pixels(self.ctx._c, self.glo, attachment, x, y, w, h, f.format, f.type, alignment, out, 0, n, 0)
        _made("reading a framebuffer")
        return out
    def read_into(self, buffer, viewport=None, components: int = 3, *, attachment: int = 0, alignment: int = 1, dtype: str = "f1", write_offset: int = 0):
        f = self._what(attachment, components, dtype)
        x, y, w, h = self._area(viewport)
        n = _bytes_of(f, w, h, 1, alignment)
        if isinstance(buffer, Buffer):
            _inside(write_offset, n, buffer.size, "a buffer")
            cygl_read_pixels(self.ctx._c, self.glo, attachment, x, y, w, h, f.format, f.type, alignment, _nothing, write_offset, n, buffer.glo)
        else:
            _inside(write_offset, n, _size(buffer), "a list")
            cygl_read_pixels(self.ctx._c, self.glo, attachment, x, y, w, h, f.format, f.type, alignment, buffer, write_offset, n, 0)
        _made("reading a framebuffer")
    # The content of an attachment is not needed any more (-1: the depth): the card need not write it to its memory
    def discard(self, attachment: int = -1):
        cygl_discard(self.ctx._c, self.glo, (0x1801 if attachment < 0 else 0x1800) if self.glo == 0 else 0x8D00 if attachment < 0 else 0x8CE0 + attachment)
        _done()
    def release(self):
        h = self._h
        if h is not None:
            if self._active(): self.ctx.screen.use()
            cygl_release(h)

# ---------------------------------------------------------------- questions to the card

# with query: ...draws...      then query.samples, query.primitives, query.elapsed (nanoseconds). Reading waits for the card; `ready` tells before
class Query:
    ctx: Context
    _samples: int = 0
    _any: int = 0
    _time: int = 0
    _primitives: int = 0
    _h: list[File] = []
    def __enter__(self) -> Query:
        c = self.ctx._c
        if self._samples: cygl_query_begin(c, 0x8914, self._samples)
        if self._any: cygl_query_begin(c, 0x8C2F, self._any)
        if self._time: cygl_query_begin(c, 0x88BF, self._time)
        if self._primitives: cygl_query_begin(c, 0x8C87, self._primitives)
        _done()
        return self
    def __exit__(self):
        c = self.ctx._c
        if self._samples: cygl_query_end(c, 0x8914)
        if self._any: cygl_query_end(c, 0x8C2F)
        if self._time: cygl_query_end(c, 0x88BF)
        if self._primitives: cygl_query_end(c, 0x8C87)
        _done()
    def _value(self, q: int, what: str) -> int:
        if not q: raise Error(f"the query was made without {what}=True")
        return cygl_query_value(self.ctx._c, q)
    @property
    def ready(self) -> bool:
        for q in (self._samples, self._any, self._time, self._primitives):
            if q and not cygl_query_ready(self.ctx._c, q): return False
        return True
    @property
    def samples(self) -> int: return self._value(self._samples if self._samples else self._any, "samples")
    @property
    def primitives(self) -> int: return self._value(self._primitives, "primitives")
    @property
    def elapsed(self) -> int: return self._value(self._time, "time")
    # with query.crender: draws only if some samples of the query were visible
    @property
    def crender(self) -> ConditionalRender: return ConditionalRender(self)
class ConditionalRender:
    query: Query
    def __enter__(self) -> ConditionalRender:
        q = self.query
        if not q._samples and not q._any: raise Error("the query was made without samples=True or any_samples=True")
        cygl_conditional(q.ctx._c, q._any if q._any else q._samples, True)
        return self
    def __exit__(self): cygl_conditional(self.query.ctx._c, 0, False)

# The time the card needs for a part of every frame, without waiting for it: `ms` is the newest result that has arrived, a few frames old.
#     with timer: ...draws...
#     print(timer.ms)
class Timer:
    ctx: Context
    _q: list[int]
    _h: list[File]
    _next: int = 0
    _open: int = 0                  # pairs that have not been read
    _ms: float = 0.0
    results: int = 0                # how many have arrived so far
    @property
    def ms(self) -> float:
        self._read()
        return self._ms
    def __enter__(self) -> Timer:
        self._read()
        if self._open * 2 < len(self._q): cygl_query_time(self.ctx._c, self._q[self._next * 2])
        return self
    def __exit__(self):
        if self._open * 2 == len(self._q): return
        cygl_query_time(self.ctx._c, self._q[self._next * 2 + 1])
        self._next = (self._next + 1) % (len(self._q) // 2)
        self._open += 1
    def _read(self):
        n = len(self._q) // 2
        while self._open > 0:
            i = (self._next - self._open) % n
            if not cygl_query_ready(self.ctx._c, self._q[i * 2 + 1]): return
            self._ms = (cygl_query_value(self.ctx._c, self._q[i * 2 + 1]) - cygl_query_value(self.ctx._c, self._q[i * 2])) / 1e6
            self._open -= 1
            self.results += 1

# ---------------------------------------------------------------- scopes

# A framebuffer, flags, textures and buffers that belong together: with scope: ...draws... The flags are as before afterwards
class Scope:
    ctx: Context
    framebuffer: Framebuffer
    enable_only: int
    textures: list[(Attachment, int)]
    uniform_buffers: list[(Buffer, int)]
    storage_buffers: list[(Buffer, int)]
    samplers: list[(Sampler, int)]
    _old: Framebuffer? = None
    _flags: int = 0
    def begin(self):
        self._old = self.ctx._fbo
        self._flags = self.ctx._flags
        self.framebuffer.use()
        if self.enable_only >= 0: self.ctx.enable_only(self.enable_only)
        for t, i in self.textures:
            cygl_texture_use(self.ctx._c, i, t.glo)
            self.ctx._units[i] = t
        for b, i in self.uniform_buffers: b.bind_to_uniform_block(i)
        for b, i in self.storage_buffers: b.bind_to_storage_buffer(i)
        for s, i in self.samplers: s.use(i)
        _done()
    def end(self):
        if self.enable_only >= 0: self.ctx.enable_only(self._flags)
        old = self._old
        if old is not None: old.use()
    def __enter__(self) -> Scope:
        self.begin()
        return self
    def __exit__(self): self.end()

# ---------------------------------------------------------------- the context

class Context:
    _c: int                         # number of the context in glcore.h
    version_code: int
    includes: dict[str, str] = {}   # texts for #include "name" in shaders
    max_texture_units: int = 0
    max_anisotropy: float = 1.0
    _flags: int = 0
    _fbo: Framebuffer? = None
    _screen: Framebuffer? = None
    # What is bound lives as long as it is bound, also when the program has forgotten it
    _bound: dict[int, Buffer] = {}
    _units: list[Attachment?] = []
    _images: dict[int, Attachment] = {}
    _samplers: dict[int, Sampler] = {}
    _named: dict[int, Buffer] = {}  # buffers that are on their way through a list of mixed values
    _depth_func: str = "<"
    _blend: (int, int, int, int) = (0x302, 0x303, 0x302, 0x303)
    _equation: (int, int) = (0x8006, 0x8006)
    _front: str = "ccw"
    _cull: str = "back"
    _wire: bool = False
    _line: float = 1.0
    _point: float = 1.0
    _offset: (float, float) = (0.0, 0.0)
    _patch: int = 3
    _provoking: int = 0x8E4E
    _multisample: bool = True

    def __repr__(self) -> str: return f"<Context OpenGL {self.version_code / 100:.2f}>"
    def __enter__(self) -> Context: return self
    def __exit__(self): pass

    # ------------------------------------------------ information
    # Name of the first error since the last question, "GL_NO_ERROR" if there was none
    @property
    def error(self) -> str: return cygl_last_error(self._c)
    @property
    def info(self) -> dict[str, str]:
        c = self._c
        out = {"GL_VENDOR": cygl_string(c, 0x1F00, -1), "GL_RENDERER": cygl_string(c, 0x1F01, -1), "GL_VERSION": cygl_string(c, 0x1F02, -1)}
        for name, e in [("GL_MAX_TEXTURE_SIZE", 0x0D33), ("GL_MAX_3D_TEXTURE_SIZE", 0x8073), ("GL_MAX_ARRAY_TEXTURE_LAYERS", 0x88FF), ("GL_MAX_VERTEX_ATTRIBS", 0x8869), ("GL_MAX_DRAW_BUFFERS", 0x8824),
            ("GL_MAX_UNIFORM_BLOCK_SIZE", 0x8A30), ("GL_MAX_SHADER_STORAGE_BUFFER_BINDINGS", 0x90DD), ("GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT", 0x8A34),
            ("GL_SHADER_STORAGE_BUFFER_OFFSET_ALIGNMENT", 0x90DF), ("GL_MAX_COMPUTE_WORK_GROUP_INVOCATIONS", 0x90EB)]: out[name] = str(cygl_int(c, e, 0))
        out["GL_MAX_SHADER_STORAGE_BLOCK_SIZE"] = str(cygl_int64(c, 0x90DE))
        return out
    @property
    def extensions(self) -> set[str]: return {cygl_string(self._c, 0x1F03, i) for i in range(cygl_int(self._c, 0x821D, 0))}
    @property
    def max_samples(self) -> int: return cygl_int(self._c, 0x8D57, 0)
    @property
    def max_integer_samples(self) -> int: return cygl_int(self._c, 0x9110, 0)
    @property
    def debug(self) -> bool: return cygl_is_debug(self._c)
    @property
    def robust(self) -> bool: return cygl_is_robust(self._c)
    # Has the card been reset, for example because a shader ran too long? Then everything has to be made again, in a new context
    @property
    def lost(self) -> bool: return cygl_was_reset()

    # ------------------------------------------------ making things
    def buffer(self, data=None, *, reserve: int = 0, dynamic: bool = False) -> Buffer:
        if data is None:
            if reserve <= 0: raise ValueError("a buffer needs data, or reserve= with its size in bytes")
            glo = cygl_buffer(self._c, reserve, _nothing, -1, 1 if dynamic else 0)
            return self._buffer(glo, reserve, dynamic)
        else:
            xs = _plain(data)
            n = _size(xs)
            if n == 0: raise ValueError("a buffer needs at least one byte")
            glo = cygl_buffer(self._c, n, xs, 0, 1 if dynamic else 0)
            return self._buffer(glo, n, dynamic)
    def _buffer(self, glo: int, size: int, dynamic: bool) -> Buffer:
        h = cygl_own(self._c, _BUFFER, glo, size)
        _made(f"a buffer of {size} bytes")
        return Buffer(self, glo, size, dynamic, h)
    # A buffer of a fixed size: the driver can place it better. writable=False: only the card changes it
    def buffer_storage(self, data=None, *, reserve: int = 0, writable: bool = True) -> Buffer:
        n = reserve
        if data is None: glo = cygl_buffer(self._c, max(n, 0), _nothing, -1, 3 if writable else 2)
        else:
            xs = _plain(data)
            n = _size(xs)
            glo = cygl_buffer(self._c, n, xs, 0, 3 if writable else 2)
        h = cygl_own(self._c, _BUFFER, glo, n)
        _made(f"a buffer of {n} bytes")
        return Buffer(self, glo, n, False, h, True)
    def mapped_buffer(self, size: int) -> MappedBuffer:
        if size <= 0: raise ValueError("a buffer needs at least one byte")
        glo = cygl_buffer(self._c, size, _nothing, -1, 4)
        h = cygl_own(self._c, _BUFFER, glo, size)
        _made(f"a buffer of {size} bytes")
        if not cygl_map(self._c, h, size): _made("mapping a buffer")
        return MappedBuffer(self, glo, size, True, h, True)
    # size: the bytes that one frame needs at most
    def stream_buffer(self, size: int, frames: int = 3, align: int = 16) -> StreamBuffer:
        if frames < 1 or align < 1: raise ValueError("wrong number of frames or alignment")
        none: list[Fence?] = [None] * frames
        part = -(-size // 256) * 256
        return StreamBuffer(self.mapped_buffer(part * frames), part, align, frames - 1, 0, none)

    def _source(self, text: str, depth: int = 0) -> str:
        if "#include" not in text: return text
        if depth > 20: raise Error("the texts in ctx.includes include each other in a circle")
        out: list[str] = []
        for line in text.split("\n"):
            s = line.strip()
            if s.startswith("#include"):
                name = s[8:].strip().strip('"<>')
                t = self.includes.get(name)
                if t is None: raise Error(f"cannot include {name!r}: ctx.includes has no such text")
                out.append(self._source(t, depth + 1))
            else: out.append(line)
        return "\n".join(out)
    def _link(self, sources: dict[str, str], varyings: list[str], one: bool, targets: list[str]) -> int:
        made: list[int] = []
        try:
            for stage, text in sources.items():
                full = self._source(text).strip()
                s = cygl_shader(self._c, _STAGES[stage], full)
                if s == 0: raise Error(f"the {stage} does not compile:\n{_explain(cygl_reason(), full)}")
                made.append(s)
            p = cygl_link(self._c, made, len(made), varyings, one, targets)
            if p == 0: raise Error(f"the shaders do not fit together:\n{cygl_reason()}")
            return p
        finally:
            for s in made: cygl_shader_delete(self._c, s)
    # The names of a program that has been linked, and where they live
    def _members_of(self, p: int, h: File?) -> dict[str, Uniform]:
        c = self._c
        out: dict[str, Uniform] = {}
        for interface, kind in [(0x92E1, "uniform"), (0x92E3, "attribute"), (0x92E2, "uniform block"), (0x92E6, "storage block")]:
            for i in range(cygl_members(c, p, interface)):
                name = cygl_member_name(c, p, interface, i).removesuffix("[0]")
                if name.startswith("gl_"): continue
                block = kind.endswith("block")
                at = 0 if block else cygl_member(c, p, interface, i, 0x930E)
                if at < 0: continue             # inside of a block
                t = 0 if block else cygl_member(c, p, interface, i, 0x92FA)
                n = 1 if block else cygl_member(c, p, interface, i, 0x92FB)
                m = Uniform(self, kind, name, at, n, cygl_type_size(t), t, i, cygl_member(c, p, interface, i, 0x9303) if block else 0, p, h)
                if block: m._binding = cygl_member(c, p, interface, i, 0x9302)
                if name not in out: out[name] = m
        return out
    def program(self, *, vertex_shader: str, fragment_shader: str? = None, geometry_shader: str? = None, tess_control_shader: str? = None, tess_evaluation_shader: str? = None,
            varyings=(), fragment_outputs=(), varyings_capture_mode: str = "interleaved") -> Program:
        sources = {"vertex shader": vertex_shader}
        if fragment_shader is not None: sources["fragment shader"] = fragment_shader
        if geometry_shader is not None: sources["geometry shader"] = geometry_shader
        if tess_control_shader is not None: sources["tessellation control shader"] = tess_control_shader
        if tess_evaluation_shader is not None: sources["tessellation evaluation shader"] = tess_evaluation_shader
        if varyings_capture_mode not in ("interleaved", "separate"): raise ValueError("varyings_capture_mode is 'interleaved' or 'separate'")
        names = _names(varyings)
        p = self._link(sources, names, varyings_capture_mode == "interleaved", _names(fragment_outputs))
        h = cygl_own(self._c, _PROGRAM, p, 20000)
        r = Program(self, p, h, self._members_of(p, h))
        r.is_transform = len(names) > 0
        if geometry_shader is not None:
            r.geometry_input = cygl_program_int(self._c, p, 0x8917, 0)
            r.geometry_output = cygl_program_int(self._c, p, 0x8918, 0)
            r.geometry_vertices = cygl_program_int(self._c, p, 0x8916, 0)
        return r
    def compute_shader(self, source: str) -> ComputeShader:
        none: list[str] = []
        p = self._link({"compute shader": source}, none, True, none)
        h = cygl_own(self._c, _PROGRAM, p, 20000)
        return ComputeShader(self, p, h, self._members_of(p, h))
    # What program.binary() gave; None when the driver does not accept it any more (after an update)
    def program_binary(self, format: int, data: bytes) -> Program?:
        if not data: return None
        p = cygl_program_from(self._c, format, data, 0, len(data))
        if p == 0: return None
        h = cygl_own(self._c, _PROGRAM, p, 20000)
        return Program(self, p, h, self._members_of(p, h))

    # ctx.vertex_array(prog, [(vbo, "3f 2f", "in_pos", "in_uv"), (instances, "16f/i", "in_model")], ibo), or for one buffer of f32
    # ctx.vertex_array(prog, vbo, "in_pos", "in_uv"). skip_errors: names that the program does not have are ignored
    def vertex_array(self, program: Program, content, *attributes, index_buffer: Buffer? = None, index_element_size: int = 4, mode: int = 4, skip_errors: bool = False) -> VertexArray:
        parts: list[_Part] = []
        ib = index_buffer
        if isinstance(content, Buffer):
            names: list[str] = []
            for a in attributes: names.append(a)
            parts.append(self._simple(program, content, names))
        else:
            for a in attributes: ib = a
            if isinstance(content, json.Value): parts = self._mixed(content)
            else:
                for t in content: parts.append(_part_of(t))
        if index_element_size not in (1, 2, 4): raise ValueError(f"an index has 1, 2 or 4 bytes, not {index_element_size}")
        glo = cygl_vertex_array(self._c)
        v = VertexArray(self, program, glo, cygl_own(self._c, _VERTEX_ARRAY, glo, 1000), ib, index_element_size, mode)
        for p in parts: v._add(p, skip_errors)
        if ib is not None: cygl_index_buffer(self._c, glo, ib.glo)
        v._measure()
        _made("a vertex array")
        return v
    def _simple(self, program: Program, buffer: Buffer, names: list[str]) -> _Part:
        fmt: list[str] = []
        for n in names:
            m = program[n]
            k = cygl_type_kind(m.gl_type)
            fmt.append(f"{m.dimension * m.array_length}{'i' if k == ord('i') else 'u' if k == ord('u') else 'f8' if k == ord('d') else 'f'}")
        return _Part(buffer, " ".join(fmt), names)
    def simple_vertex_array(self, program: Program, buffer: Buffer, *attributes: str, index_buffer: Buffer? = None, index_element_size: int = 4, mode: int = 4) -> VertexArray:
        names: list[str] = []
        for a in attributes: names.append(a)
        p = self._simple(program, buffer, names)
        return self.vertex_array(program, [(p.buffer, p.fmt, " ".join(names))], index_buffer=index_buffer, index_element_size=index_element_size, mode=mode)
    # A list whose tuples have different lengths arrives as json.Value, with the number of the buffer in the first place
    def _mixed(self, content: json.Value) -> list[_Part]:
        parts: list[_Part] = []
        for t in content.as_list():
            xs = t.as_list()
            b = self._named.get(xs[0].as_int())
            if b is None: raise ValueError("the content of a vertex array is a list of tuples (buffer, format, name, name ...)")
            parts.append(_Part(b, xs[1].as_str(), [x.as_str() for x in xs[2:]]))
        self._named.clear()
        return parts

    # ------------------------------------------------ pictures
    def _picture(self, target: int, w: int, h: int, d: int, levels: int, f: _Format, samples: int) -> int:
        if w < 1 or h < 1 or d < 1: raise ValueError(f"a picture of {w} x {h}{f' x {d}' if d != 1 else ''} pixels")
        most = max(w, h, d if target == 0x806F else 1).bit_length()
        if levels < 0 or levels > most: raise ValueError(f"{w} x {h} pixels have at most {most} levels, not {levels}")
        t = cygl_texture(self._c, target, levels, f.internal, w, h, d, samples, f.format, f.type)
        _made(f"a picture of {w} x {h}{f' x {d}' if d > 1 else ''} pixels")
        if samples == 0:
            smooth = 0x2601 if f.kind == "f" else 0x2600
            cygl_texture_int(self._c, t, 0x2801, smooth)
            cygl_texture_int(self._c, t, 0x2800, smooth)
            cygl_texture_int(self._c, t, 0x813D, max(levels - 1, 0))
        return t
    # levels: 0 makes one level and lets build_mipmaps() add the others as in Python; n fixes the number once and for all, which suits the driver best
    def texture(self, size: (int, int), components: int, data=None, *, samples: int = 0, alignment: int = 1, dtype: str = "f1", internal_format: int = 0, levels: int = 0) -> Texture:
        f = _format_of(components, dtype, internal_format)
        target = 0x9100 if samples else 0x0DE1
        t = self._picture(target, size[0], size[1], 1, levels, f, samples)
        n = size[0] * size[1] * f.pixel * max(samples, 1)
        r = Texture(self, t, size[0], size[1], samples, components, dtype, False, f, cygl_own(self._c, _TEXTURE, t, n), 0, -1, False, 1, target, levels > 0, max(levels, 1))
        if f.kind != "f": r._filter = (NEAREST, NEAREST)
        if data is not None: r.write(data, alignment=alignment)
        return r
    # (width, height, layers)
    def texture_array(self, size: (int, int, int), components: int, data=None, *, samples: int = 0, alignment: int = 1, dtype: str = "f1", internal_format: int = 0, levels: int = 0) -> TextureArray:
        f = _format_of(components, dtype, internal_format)
        target = 0x9102 if samples else 0x8C1A
        t = self._picture(target, size[0], size[1], size[2], levels, f, samples)
        r = TextureArray(self, t, size[0], size[1], samples, components, dtype, False, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * size[2] * f.pixel), 0, -1, False, size[2], target, levels > 0, max(levels, 1))
        if f.kind != "f": r._filter = (NEAREST, NEAREST)
        if data is not None: r.write(data, alignment=alignment)
        return r
    def texture3d(self, size: (int, int, int), components: int, data=None, *, alignment: int = 1, dtype: str = "f1", internal_format: int = 0, levels: int = 0) -> Texture3D:
        f = _format_of(components, dtype, internal_format)
        t = self._picture(0x806F, size[0], size[1], size[2], levels, f, 0)
        r = Texture3D(self, t, size[0], size[1], 0, components, dtype, False, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * size[2] * f.pixel), 0, -1, False, size[2], 0x806F, levels > 0, max(levels, 1))
        if f.kind != "f": r._filter = (NEAREST, NEAREST)
        if data is not None: r.write(data, alignment=alignment)
        return r
    # data: the six pictures one after the other
    def texture_cube(self, size: (int, int), components: int, data=None, *, alignment: int = 1, dtype: str = "f1", internal_format: int = 0, levels: int = 0) -> TextureCube:
        if size[0] != size[1]: raise ValueError("the sides of a cube are squares")
        f = _format_of(components, dtype, internal_format)
        t = self._picture(0x8513, size[0], size[1], 1, levels, f, 0)
        r = TextureCube(self, t, size[0], size[1], 0, components, dtype, False, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * 6 * f.pixel), 0, -1, False, 6, 0x8513, levels > 0, max(levels, 1))
        if data is not None: r._put(data, 0, 0, 0, size[0], size[1], 6, 0, alignment, 0)
        return r
    # bits: 16, 24, or 32 for floating point. For shadows: compare_func = "<=" and a sampler2DShadow
    def depth_texture(self, size: (int, int), data=None, *, samples: int = 0, alignment: int = 4, bits: int = 24) -> Texture:
        f = _depth_format(bits)
        target = 0x9100 if samples else 0x0DE1
        t = self._picture(target, size[0], size[1], 1, 1, f, samples)
        r = Texture(self, t, size[0], size[1], samples, 1, "f4", True, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * 4 * max(samples, 1)), 0, -1, False, 1, target, True)
        if data is not None: r.write(data, alignment=alignment)
        return r
    # Several depth textures of one size, for shadows in steps: .layer(i) is a target, sampler2DArrayShadow reads them
    def depth_texture_array(self, size: (int, int, int), *, bits: int = 24) -> TextureArray:
        f = _depth_format(bits)
        t = self._picture(0x8C1A, size[0], size[1], size[2], 1, f, 0)
        return TextureArray(self, t, size[0], size[1], 0, 1, "f4", True, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * size[2] * 4), 0, -1, False, size[2], 0x8C1A, True)
    def depth_texture_cube(self, size: (int, int), *, bits: int = 24) -> TextureCube:
        f = _depth_format(bits)
        t = self._picture(0x8513, size[0], size[1], 1, 1, f, 0)
        return TextureCube(self, t, size[0], size[1], 0, 1, "f4", True, f, cygl_own(self._c, _TEXTURE, t, size[0] * size[1] * 24), 0, -1, False, 6, 0x8513, True)
    def _renderbuffer(self, size: (int, int), components: int, samples: int, dtype: str, f: _Format, depth: bool) -> Renderbuffer:
        r = cygl_renderbuffer(self._c, f.internal, size[0], size[1], samples)
        h = cygl_own(self._c, _RENDERBUFFER, r, size[0] * size[1] * f.pixel * max(samples, 1))
        _made(f"a picture of {size[0]} x {size[1]} pixels")
        return Renderbuffer(self, r, size[0], size[1], samples, components, dtype, depth, f, h, 0, -1, True)
    # A target that no shader reads
    def renderbuffer(self, size: (int, int), components: int = 4, *, samples: int = 0, dtype: str = "f1") -> Renderbuffer: return self._renderbuffer(size, components, samples, dtype, _format_of(components, dtype), False)
    def depth_renderbuffer(self, size: (int, int), *, samples: int = 0, bits: int = 24) -> Renderbuffer: return self._renderbuffer(size, 1, samples, "f4", _depth_format(bits), True)
    def sampler(self, repeat_x: bool = True, repeat_y: bool = True, repeat_z: bool = True, filter: (int, int)? = None, anisotropy: float = 1.0, compare_func: str = "?", border_color: (float, float, float, float)? = None,
            min_lod: float = -1000.0, max_lod: float = 1000.0, texture: _Picture? = None) -> Sampler:
        glo = cygl_sampler(self._c)
        s = Sampler(self, glo, cygl_own(self._c, _SAMPLER, glo, 100), texture)
        s.filter = filter ?? (LINEAR, LINEAR)
        s.repeat_x = repeat_x
        s.repeat_y = repeat_y
        s.repeat_z = repeat_z
        s.anisotropy = anisotropy
        s.compare_func = compare_func
        s.min_lod = min_lod
        s.max_lod = max_lod
        if border_color is not None: s.border_color = border_color
        return s
    def clear_samplers(self, start: int = 0, end: int = -1):
        for i in range(start, end if end >= 0 else min(self.max_texture_units, 64)): cygl_sampler_use(self._c, i, 0)

    # ------------------------------------------------ targets
    # color_attachments: a texture, a renderbuffer, a layer, or a list of up to eight. Without any attachment give size=
    def framebuffer(self, color_attachments=(), depth_attachment: Attachment? = None, *, size: (int, int)? = None) -> Framebuffer:
        colors: list[Attachment] = []
        if isinstance(color_attachments, Attachment): colors.append(color_attachments)
        else:
            for a in color_attachments: colors.append(a)
        if len(colors) > 8: raise ValueError(f"{len(colors)} colours, 8 are possible")
        w = h = samples = -1
        for a in colors + ([depth_attachment] if depth_attachment is not None else []):
            if w >= 0 and (a.width != w or a.height != h or a.samples != samples): raise ValueError(f"the attachments of a framebuffer have one size and one number of samples, not {w} x {h} ({samples}) and {a.width} x {a.height} ({a.samples})")
            w, h, samples = a.width, a.height, a.samples
        if w < 0:
            if size is None: raise ValueError("a framebuffer needs an attachment, or size=")
            w, h = size
            samples = 0
        c = self._c
        f = cygl_framebuffer(c)
        r = Framebuffer(self, f, cygl_own(c, _FRAMEBUFFER, f, 1000), colors, depth_attachment, w, h, samples, (0, 0, w, h))
        for i, a in enumerate(colors):
            if a.depth: raise ValueError("a depth texture is no colour")
            self._attach(f, 0x8CE0 + i, a)
        if depth_attachment is not None:
            if not depth_attachment.depth: raise ValueError("depth_attachment needs a depth texture or a depth renderbuffer")
            self._attach(f, 0x8D00, depth_attachment)
        if not colors and depth_attachment is None: cygl_framebuffer_size(c, f, w, h, 0)
        status = cygl_framebuffer_done(c, f, len(colors))
        if status != 0x8CD5:
            why = {0x8CD6: "an attachment cannot be drawn into", 0x8CD7: "there is no attachment", 0x8CDD: "the driver does not support this combination of formats", 0x8D56: "the numbers of samples differ"}
            raise Error(f"the framebuffer is not complete: {why.get(status, hex(status))}")
        _made("a framebuffer")
        return r
    def _attach(self, f: int, where: int, a: Attachment):
        if a._render: cygl_attach_renderbuffer(self._c, f, where, a.glo)
        else: cygl_attach_texture(self._c, f, where, a.glo, a._level, a._layer)
    # With a colour and a depth buffer
    def simple_framebuffer(self, size: (int, int), components: int = 4, *, samples: int = 0, dtype: str = "f1") -> Framebuffer:
        return self.framebuffer(self.renderbuffer(size, components, samples=samples, dtype=dtype), self.depth_renderbuffer(size, samples=samples))
    # The window. Without one, a framebuffer that nobody sees
    @property
    def screen(self) -> Framebuffer: return self._screen!
    @property
    def fbo(self) -> Framebuffer: return self._fbo!
    # The one that other code has bound
    def detect_framebuffer(self, glo: int = -1) -> Framebuffer:
        f = glo if glo >= 0 else cygl_framebuffer_now(self._c)
        now = self._fbo
        if now is not None and now.glo == f: return now
        if f == 0: return self.screen
        none: list[Attachment] = []
        v = [cygl_int(self._c, 0x0BA2, i) for i in range(4)]
        return Framebuffer(self, f, None, none, None, v[2], v[3], 0, (v[0], v[1], v[2], v[3]))
    def clear(self, red: float = 0.0, green: float = 0.0, blue: float = 0.0, alpha: float = 0.0, depth: float = 1.0, *, viewport=None, color=None): self.fbo.clear(red, green, blue, alpha, depth, viewport=viewport, color=color)
    # Copies the picture (and the depth when both have one of the same kind). dst may be a texture. smooth: bilinear when the sizes differ
    def copy_framebuffer(self, dst, src: Framebuffer, *, smooth: bool = False, depth: bool = False):
        c = self._c
        if isinstance(dst, Framebuffer):
            n = max(1, len(dst.color_attachments)) if dst.color_attachments or dst.glo == 0 else 0
            m = max(1, len(src.color_attachments)) if src.color_attachments or src.glo == 0 else 0
            for i in range(min(n, m)):
                cygl_read_buffer(c, src.glo, i)
                if n > 1: cygl_draw_buffers(c, dst.glo, i, n)
                cygl_blit(c, dst.glo, src.glo, 0, 0, src.width, src.height, 0, 0, dst.width, dst.height, 1, smooth and src.samples == 0)
            if n > 1: cygl_draw_buffers(c, dst.glo, -1, n)
            both = (dst.depth_attachment is not None or dst.glo == 0) and (src.depth_attachment is not None or src.glo == 0)
            if both and (depth or min(n, m) == 0): cygl_blit(c, dst.glo, src.glo, 0, 0, src.width, src.height, 0, 0, dst.width, dst.height, 2, False)
        else:
            t = self.framebuffer(dst)
            cygl_blit(c, t.glo, src.glo, 0, 0, src.width, src.height, 0, 0, t.width, t.height, 1, smooth and src.samples == 0)
            t.release()
        _made("copying a framebuffer")
    def copy_buffer(self, dst: Buffer, src: Buffer, size: int = -1, *, read_offset: int = 0, write_offset: int = 0): src.read_into(dst, size, offset=read_offset, write_offset=write_offset)

    # ------------------------------------------------ things that somebody else has made; they are not deleted here
    def external_buffer(self, glo: int, size: int = -1) -> Buffer:
        n = cygl_buffer_size(self._c, glo)
        _made(f"the buffer {glo}")
        if size > n: raise ValueError(f"the buffer {glo} has {n} bytes, not {size}")
        return Buffer(self, glo, size if size >= 0 else n, True, None, True)
    def external_texture(self, glo: int, size: (int, int), components: int, samples: int = 0, dtype: str = "f1") -> Texture:
        w = cygl_texture_level_int(self._c, glo, 0, 0x1000)
        h = cygl_texture_level_int(self._c, glo, 0, 0x1001)
        _made(f"the texture {glo}")
        if (w, h) != size: raise ValueError(f"the texture {glo} has {w} x {h} pixels, not {size[0]} x {size[1]}")
        f = _format_of(components, dtype)
        f.internal = cygl_texture_level_int(self._c, glo, 0, 0x1003)
        return Texture(self, glo, w, h, samples, components, dtype, False, f, None, 0, -1, False, 1, 0x9100 if samples else 0x0DE1, True)
    # A linked program, for example one that the module gpu made of Cypra functions
    def external_program(self, glo: int) -> Program:
        if not cygl_is_program(self._c, glo): raise Error(f"there is no program {glo}")
        return Program(self, glo, None, self._members_of(glo, None))
    def external_compute_shader(self, glo: int) -> ComputeShader:
        if not cygl_is_program(self._c, glo): raise Error(f"there is no program {glo}")
        return ComputeShader(self, glo, None, self._members_of(glo, None))
    # Call it after other code has made OpenGL calls of its own: nothing that was bound is taken for granted
    def changed(self):
        cygl_changed(self._c)
        now = self._fbo
        if now is not None: now.use()

    # ------------------------------------------------ settings
    def enable_only(self, flags: int):
        for i in range(8): cygl_enable(self._c, _FLAGS[i], flags >> i & 1 != 0)
        self._flags = flags & 255
        _done()
    def enable(self, flags: int):
        for i in range(8):
            if flags >> i & 1: cygl_enable(self._c, _FLAGS[i], True)
        self._flags |= flags & 255
        _done()
    def disable(self, flags: int):
        for i in range(8):
            if flags >> i & 1: cygl_enable(self._c, _FLAGS[i], False)
        self._flags &= ~flags
        _done()
    # A number of OpenGL
    def enable_direct(self, enum: int):
        cygl_enable(self._c, enum, True)
        _made("enable")
    def disable_direct(self, enum: int):
        cygl_enable(self._c, enum, False)
        _made("disable")
    @property
    def depth_func(self) -> str: return self._depth_func
    @depth_func.setter
    def depth_func(self, v: str):
        cygl_set(self._c, 0, _condition(v))
        self._depth_func = v
    # (source, target), or four numbers: the last two for alpha
    @property
    def blend_func(self) -> (int, int, int, int): return self._blend
    @blend_func.setter
    def blend_func(self, v):
        n: list[int] = [x for x in v]
        self._blend = (n[0], n[1], n[-2], n[-1])
        b = self._blend
        cygl_blend_func(self._c, -1, b[0], b[1], b[2], b[3])
        _made("blend_func")
    @property
    def blend_equation(self) -> (int, int): return self._equation
    @blend_equation.setter
    def blend_equation(self, v):
        if isinstance(v, int): self._equation = (v, v)
        else: self._equation = (v[0], v[-1])
        cygl_blend_equation(self._c, -1, self._equation[0], self._equation[1])
        _made("blend_equation")
    # Different blending for the colour i of a framebuffer with several
    def blend_target(self, i: int, func: (int, int, int, int), equation: (int, int) = (0x8006, 0x8006)):
        cygl_blend_func(self._c, i, func[0], func[1], func[2], func[3])
        cygl_blend_equation(self._c, i, equation[0], equation[1])
        _made("blend_target")
    def blend_color(self, r: float, g: float, b: float, a: float): cygl_blend_color(self._c, r, g, b, a)
    @property
    def front_face(self) -> str: return self._front
    @front_face.setter
    def front_face(self, v: str):
        if v not in ("ccw", "cw"): raise ValueError("front_face is 'ccw' or 'cw'")
        cygl_set(self._c, 2, 0x901 if v == "ccw" else 0x900)
        self._front = v
    @property
    def cull_face(self) -> str: return self._cull
    @cull_face.setter
    def cull_face(self, v: str):
        if v not in ("front", "back", "front_and_back"): raise ValueError("cull_face is 'front', 'back' or 'front_and_back'")
        cygl_set(self._c, 1, 0x404 if v == "front" else 0x405 if v == "back" else 0x408)
        self._cull = v
    @property
    def wireframe(self) -> bool: return self._wire
    @wireframe.setter
    def wireframe(self, v: bool):
        cygl_set(self._c, 3, 0x1B01 if v else 0x1B02)
        self._wire = v
    @property
    def line_width(self) -> float: return self._line
    @line_width.setter
    def line_width(self, v: float):
        if v <= 0: raise ValueError("a line is wider than 0")
        cygl_line_width(self._c, v)
        self._line = v
    @property
    def point_size(self) -> float: return self._point
    @point_size.setter
    def point_size(self, v: float):
        if v <= 0: raise ValueError("a point is bigger than 0")
        cygl_point_size(self._c, v)
        self._point = v
    # (factor, units): moves the depth of what is drawn, against flicker of decals and shadows. (0, 0) switches it off
    @property
    def polygon_offset(self) -> (float, float): return self._offset
    @polygon_offset.setter
    def polygon_offset(self, v: (float, float)):
        for e in (0x8037, 0x2A02, 0x2A01): cygl_enable(self._c, e, v != (0.0, 0.0))
        cygl_polygon_offset(self._c, v[0], v[1])
        self._offset = v
    @property
    def patch_vertices(self) -> int: return self._patch
    @patch_vertices.setter
    def patch_vertices(self, v: int):
        cygl_set(self._c, 4, v)
        self._patch = v
        _made("patch_vertices")
    @property
    def provoking_vertex(self) -> int: return self._provoking
    @provoking_vertex.setter
    def provoking_vertex(self, v: int):
        cygl_set(self._c, 5, v)
        self._provoking = v
        _made("provoking_vertex")
    @property
    def multisample(self) -> bool: return self._multisample
    @multisample.setter
    def multisample(self, v: bool):
        cygl_enable(self._c, 0x809D, v)
        self._multisample = v
    @property
    def viewport(self) -> (int, int, int, int): return self.fbo.viewport
    @viewport.setter
    def viewport(self, v): self.fbo.viewport = v
    @property
    def scissor(self) -> (int, int, int, int)?: return self.fbo.scissor
    @scissor.setter
    def scissor(self, v: (int, int, int, int)?): self.fbo.scissor = v
    # Depth from 1 (near) to 0 (far): with a depth texture of 32 bits distant surfaces do not flicker. The projection has to map near to 1
    # and far to 0, for example glm.perspectiveZO(fov, aspect, far, near); clear with depth=0.0. on=False goes back to normal
    def reversed_depth(self, on: bool = True):
        self.clip_control(on)
        self.depth_func = ">=" if on else "<"
    # Depth in the space of the clipping goes from 0 to 1 instead of from -1 to 1
    def clip_control(self, zero_to_one: bool): cygl_clip_control(self._c, 0x8CA1, 0x935F if zero_to_one else 0x935E)

    # ------------------------------------------------ the rest
    def query(self, *, samples: bool = False, any_samples: bool = False, time: bool = False, primitives: bool = False) -> Query:
        if not (samples or any_samples or time or primitives): return self.query(samples=True, time=True, primitives=True)
        q = Query(self)
        if samples: q._samples = self._question(0x8914, q._h)
        if any_samples: q._any = self._question(0x8C2F, q._h)
        if time: q._time = self._question(0x88BF, q._h)
        if primitives: q._primitives = self._question(0x8C87, q._h)
        return q
    def _question(self, target: int, owners: list[File]) -> int:
        q = cygl_query(self._c, target)
        owners.append(cygl_own(self._c, _QUERY, q, 100))
        _made("a query")
        return q
    def timer(self, frames: int = 5) -> Timer:
        owners: list[File] = []
        q = [self._question(0x8E28, owners) for i in range(2 * max(frames, 1))]
        return Timer(self, q, owners)
    def fence(self) -> Fence: return Fence(self, cygl_fence(self._c))
    def scope(self, framebuffer: Framebuffer? = None, enable_only: int = -1, *, textures=None, uniform_buffers=None, storage_buffers=None, samplers=None) -> Scope:
        s = Scope(self, framebuffer ?? self.screen, enable_only, [], [], [], [])
        if textures is not None:
            for t, i in textures: s.textures.append((t, i))
        if uniform_buffers is not None:
            for b, i in uniform_buffers: s.uniform_buffers.append((b, i))
        if storage_buffers is not None:
            for b, i in storage_buffers: s.storage_buffers.append((b, i))
        if samplers is not None:
            for x, i in samplers: s.samplers.append((x, i))
        return s
    # What shaders have written into buffers and images is seen by everything after this
    def memory_barrier(self, barriers: int = ALL_BARRIER_BITS, by_region: bool = False): cygl_barrier(self._c, barriers, by_region)
    # Waits until the card has done everything
    def finish(self): cygl_finish(self._c)
    def flush(self): cygl_flush(self._c)
    # with ctx.group("shadows"): a name for the tools that show what happens on the card
    def group(self, name: str) -> _Group: return _Group(self._c, name)
    def gc(self) -> int: return 0
    # Closes a context made with standalone=True; the others belong to their window
    def release(self): cygl_close(self._c)

class _Group:
    c: int
    name: str
    def __enter__(self): cygl_push_group(self.c, self.name)
    def __exit__(self): cygl_pop_group(self.c)

_known: dict[int, Context] = {}

def _wrap(c: int) -> Context:
    old = _known.get(c)
    if old is not None: return old
    ctx = Context(c, cygl_version(c))
    ctx.max_texture_units = cygl_int(c, 0x8B4D, 0)
    ctx._units = [None] * ctx.max_texture_units
    ctx.max_anisotropy = cygl_float(c, 0x84FF, 0)
    none: list[Attachment] = []
    w = cygl_int(c, 0x0BA2, 2)
    h = cygl_int(c, 0x0BA2, 3)
    screen = Framebuffer(ctx, 0, None, none, None, w, h, 0, (cygl_int(c, 0x0BA2, 0), cygl_int(c, 0x0BA2, 1), w, h))
    ctx._screen = screen
    ctx._fbo = screen
    cygl_enable(c, 0x8F9D, True)            # as in the Python package: the index 0xFFFFFFFF begins a new strip
    cygl_set(c, 6, 0xFFFFFFFF)
    cygl_blend_func(c, -1, 0x302, 0x303, 0x302, 0x303)
    _known[c] = ctx
    return ctx
def _tidy():
    for c in list(_known.keys()):
        if not cygl_is_open(c): del _known[c]

# The context of the window (see pygame.display), or with standalone=True one of its own without a window. require: the lowest version, 450 for 4.5.
# share=True: it can use the buffers, textures and programs of the present one. debug: every call is checked at once; this is the case anyway
# in a program compiled with --debug
def create_context(require: int = 0, standalone: bool = False, share: bool = False, debug: bool = False) -> Context:
    _tidy()
    if standalone: c = cygl_open(require if require > 450 else 0, debug or cygl_debugging(), cygl_here() if share else -1)
    else: c = cygl_attach()
    if c < 0: raise Error(cygl_reason() + ("" if standalone else ": open a window with pygame.display.set_mode(size, pygame.OPENGL | pygame.DOUBLEBUF) first, or call create_context(standalone=True)"))
    if cygl_version(c) < require: raise Error(f"OpenGL {require} was asked for, there is only {cygl_version(c)}")
    return _wrap(c)
def create_standalone_context(require: int = 0) -> Context: return create_context(require, standalone=True)
def get_context() -> Context: return create_context()
