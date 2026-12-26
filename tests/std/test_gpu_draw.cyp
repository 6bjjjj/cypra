# needs OpenGL (3.3; without a window)
# Drawing functions on the graphics card. A @fragment function is an ordinary function, too: what the card draws must be what it returns here.
import gpu
import math
import moderngl
from glm import vec2, vec3, vec4, ivec2, mat3, mat4, dot, normalize, mix, clamp, smoothstep, reflect, length

ctx = moderngl.create_standalone_context()

struct Screen:
    position: vec4
    uv: vec2
@vertex
def whole(corner: vec2) -> Screen: return Screen(vec4(corner, 0, 1), corner * 0.5 + 0.5)

W, H = 64, 48
def pixels_of(fbo: moderngl.Framebuffer) -> list[f32]:
    b = ctx.buffer(reserve=W * H * 16)
    fbo.read_into(b, components=4, dtype="f4")
    return b.read_list(f32)
# Draws the function into a picture of floats and compares every pixel with the call on the processor
def compare(fragment, uniforms, call, eps: float = 2e-3):
    prog = gpu.program(ctx, whole, fragment)
    uniforms(prog)
    fbo = ctx.framebuffer([ctx.texture((W, H), 4, dtype="f4")])
    fbo.use()
    fbo.clear()
    ctx.vertex_array(prog, [(ctx.buffer([f32(-1), f32(-1), f32(3), f32(-1), f32(-1), f32(3)]), "2f", "corner")]).render(moderngl.TRIANGLES)
    data = pixels_of(fbo)
    for y in range(H):
        for x in range(W):
            v = Screen(vec4(f32(x) + 0.5, f32(y) + 0.5, 0.5, 1), vec2((x + 0.5) / W, (y + 0.5) / H))
            want = call(v)
            for k in range(4):
                a, b = data[(y * W + x) * 4 + k], float(want[k])
                assert abs(a - b) <= eps * max(1.0, abs(b)), f"pixel {x}, {y}, part {k}: {a} on the card, {b} on the processor"

# ---------------------------------------------------------------- calculations

def wave(p: vec2, t: f32) -> f32: return gpu.sin(p.x * 7 + t) * gpu.cos(p.y * 5 - t)
@fragment
def colors(v: Screen, time: f32, tint: vec3, turn: mat3, count: int, on: bool) -> vec4:
    p = v.uv * 2.0 - 1.0
    h = wave(p, time)
    n = normalize(vec3(p, 1.5))
    r = reflect(n, normalize(vec3(0.3, 1, 0.2)))
    c = turn * tint * (0.5 + 0.5 * h)
    for k in range(count):
        if k * 0.2 > v.uv.x: break
        c = mix(c, vec3(r.x, r.y, abs(r.z)), 0.3)
    if not on: return vec4(0)
    if v.uv.y < 0.1: return vec4(c, smoothstep(0.0, 0.1, v.uv.y))
    return vec4(clamp(c, 0.0, 1.0), 1)
test "colors from uniforms, vectors and loops":
    turn = mat3(1, 0, 0, 0, 0.6, 0.8, 0, -0.8, 0.6)
    def set_(p):
        p["time"], p["tint"], p["turn"], p["count"], p["on"] = 1.25, vec3(1, 0.5, 0.25), turn, 4, True
    compare(colors, set_, lambda v: colors(v, 1.25, vec3(1, 0.5, 0.25), turn, 4, True))

@fragment
def floats(v: Screen, scale: float) -> vec4:
    x = float(v.uv.x) * scale
    return vec4(math.sin(x), math.sqrt(x + 1), x ** 1.5, math.atan2(x, 2.0) + math.pi)
test "float has 32 bits in a drawing function":
    def set_(p): p["scale"] = 3.0
    compare(floats, set_, lambda v: floats(v, 3.0))

CORNERS = [vec2(-1, -1), vec2(3, -1), vec2(-1, 3)]
SHADES = [vec3(1, 0.5, 0.25), vec3(0.25, 0.5, 1), vec3(0, 1, 0)]
FACTOR = 0.5
SUN = normalize(vec3(3, 0, 4))
@vertex
def without_buffer() -> Screen:
    p = CORNERS[gpu.vertex_id()]
    return Screen(vec4(p, 0, 1), p * 0.5 + 0.5)
@fragment
def shades(v: Screen) -> vec4: return vec4(SHADES[int(v.uv.x * 3)] * FACTOR, SUN.z + 0.2)
test "constants of the module, corners without a buffer":
    compare(shades, lambda p: None, lambda v: shades(v))
    prog = gpu.program(ctx, without_buffer, shades)
    fbo = ctx.framebuffer([ctx.texture((W, H), 4, dtype="f4")])
    fbo.use()
    fbo.clear()
    ctx.vertex_array(prog, []).render(moderngl.TRIANGLES, vertices=3)
    assert pixels_of(fbo)[:4] == [0.5, 0.25, 0.125, 1.0]

struct Light:
    place: vec3
    power: f32
struct Lights:
    first: Light
    second: Light
    count: i32
@fragment
def lit(v: Screen, *, lights: Lights) -> vec4:
    s = f32(0)
    for l in (lights.first, lights.second): s += l.power / (1 + length(l.place - vec3(v.uv, 0)))
    return vec4(s, f32(lights.count), 0, 1)
test "structs as uniforms":
    ls = Lights(Light(vec3(0, 0, 1), 2), Light(vec3(1, 1, 0.5), 3), 7)
    def set_(p):
        p["lights.first.place"], p["lights.first.power"] = ls.first.place, ls.first.power
        p["lights.second.place"], p["lights.second.power"] = ls.second.place, ls.second.power
        p["lights.count"] = 7
    compare(lit, set_, lambda v: lit(v, lights=ls))

struct Ball:
    at: vec2
    size: f32
    kind: u8
    color: vec3
@fragment
def balls(v: Screen, all_: list[Ball], weights: gpu.Array[f32]) -> vec4:
    c = vec3(0.1)
    for i, b in enumerate(all_):
        if length(b.at - v.uv) < b.size: c = b.color * weights[int(b.kind)]
        elif i == 2: c.x += 0.05
    return vec4(c, len(all_))
test "lists and arrays in storage buffers":
    if ctx.version_code >= 430:
        xs = [Ball(vec2(0.3, 0.4), 0.2, 1, vec3(1, 0, 0)), Ball(vec2(0.7, 0.6), 0.25, 0, vec3(0, 1, 0)), Ball(vec2(0.5, 0.1), 0.1, 2, vec3(0, 0, 1))]
        w = gpu.array([1.0, 0.5, 2.0], f32)
        def set_(p):
            ctx.buffer(xs).bind_to_storage_buffer(8)
            w.bind(9)
        # (the edge of a ball may fall on the other side)
        compare(balls, set_, lambda v: balls(v, xs, w), 2.0)

test "the text of a shader":
    s = gpu.glsl(colors)
    assert "uniform mat3 turn;" in s and "in vec2 v_uv;" in s and "out vec4 f_color;" in s
    assert "in vec2 corner;" in gpu.glsl(whole) and "gl_Position" in gpu.glsl(whole)

# ---------------------------------------------------------------- pictures

@fragment
def pictures(v: Screen, tex: gpu.Texture, many: gpu.TextureArray, layer: int) -> vec4:
    w, h = tex.size()
    a = tex.sample(v.uv * 1.7 - 0.3)
    b = many.sample(v.uv, layer) * 0.5
    c = tex.fetch(int(v.uv.x * f32(w)), int(v.uv.y * f32(h)))
    return vec4(a.x + b.x, a.y + c.y, b.z, f32(w * 100 + h))
test "pictures":
    def pixels(seed: int) -> list[vec4]: return [vec4(f32((x * 7 + seed) % 11) / 10, f32((x * 3 + seed) % 5) / 4, f32((x + seed) % 3) / 2, 1) for x in range(8 * 4)]
    def raw(xs: list[vec4]) -> list[f32]:
        out: list[f32] = []
        for p in xs: out.extend([p.x, p.y, p.z, p.w])
        return out
    a, b, c = pixels(1), pixels(2), pixels(5)
    tex = ctx.texture((8, 4), 4, raw(a), dtype="f4")
    many = ctx.texture_array((8, 4, 2), 4, raw(b) + raw(c), dtype="f4")
    def set_(p):
        tex.use(0)
        many.use(1)
        p["tex"], p["many"], p["layer"] = 0, 1, 1
    if not gpu._longs():                    # `layer` is an int
        try:
            gpu.program(ctx, whole, pictures)
            assert False
        except moderngl.Error as e: assert "64 bits" in e.message
        return
    t, m = gpu.Texture(a, 8, 4), gpu.TextureArray([gpu.Texture(b, 8, 4), gpu.Texture(c, 8, 4)])
    compare(pictures, set_, lambda v: pictures(v, t, m, 1), 8e-3)

# ---------------------------------------------------------------- corners

struct Corner:
    pos: vec3
    kind: u8
    size: i16
    color: vec3
struct Handed:
    position: vec4
    color: vec3
    number: i32
@vertex
def place(c: Corner, camera: mat4, shift: list[vec2]) -> Handed:
    s = shift[gpu.instance_id()]
    return Handed(camera * vec4(c.pos + vec3(s, 0), 1), c.color * f32(c.size), i32(c.kind) + i32(gpu.vertex_id()) * 10)
@fragment
def numbers(h: Handed) -> vec4: return vec4(h.color, f32(h.number))
test "corners from a list of structs, a buffer for the instances, whole numbers":
    if ctx.version_code >= 430:
        cs = [Corner(vec3(-1, -1, 0), 3, 2, vec3(1, 0, 0.25)), Corner(vec3(3, -1, 0), 3, 2, vec3(1, 0, 0.25)), Corner(vec3(-1, 3, 0), 3, 2, vec3(1, 0, 0.25))]
        prog = gpu.program(ctx, place, numbers)
        prog["camera"] = mat4(1)
        ctx.buffer([vec2(0, 0), vec2(1, 0)]).bind_to_storage_buffer(0)
        fbo = ctx.framebuffer([ctx.texture((W, H), 4, dtype="f4")])
        fbo.use()
        fbo.clear()
        gpu.mesh(ctx, prog, cs, [u32(0), u32(1), u32(2)]).render(instances=2)
        data = pixels_of(fbo)
        # a flat number comes from the last corner of the triangle
        assert data[:4] == [2.0, 0.0, 0.5, 23.0]
        assert gpu.layout(cs) == ("3f4 1u1 1x1 1i2 3f4", "pos kind size color")

@gpu
def corners_of(out: gpu.Array[Corner], size: f32):
    parallel for i in range(len(out)):
        x, y = f32(i % 2) * size - 1, f32(i // 2) * size - 1
        out[i] = Corner(vec3(x, y, 0), 1, 1, vec3(0, 1, 0))
test "the card calculates the corners that it draws":
    if ctx.version_code >= 430 and gpu.available():
        cs = gpu.full(3, Corner(vec3(0), 0, 0, vec3(0)))
        corners_of(cs, 4)
        prog = gpu.program(ctx, place, numbers)
        prog["camera"] = mat4(1)
        ctx.buffer([vec2(0, 0)]).bind_to_storage_buffer(0)
        fbo = ctx.framebuffer([ctx.texture((W, H), 4, dtype="f4")])
        fbo.use()
        fbo.clear()
        gpu.mesh(ctx, prog, cs).render()
        data = pixels_of(fbo)
        assert data[:4] == [0.0, 1.0, 0.0, 21.0]
