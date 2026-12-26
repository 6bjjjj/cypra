# needs OpenGL (3.3; without a window)
import moderngl, json

VS = """#version 330
in vec2 in_pos;
in vec3 in_color;
out vec3 v_color;
uniform vec2 shift;
void main() { gl_Position = vec4(in_pos + shift, 0.0, 1.0); v_color = in_color; }"""
FS = """#version 330
in vec3 v_color;
out vec4 f_color;
void main() { f_color = vec4(v_color, 1.0); }"""
# One triangle that covers everything, without a buffer
FULL = """#version 330
out vec2 uv;
void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); uv = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }"""

ctx = moderngl.create_context(standalone=True, debug=True)

def pixel(fbo: moderngl.Framebuffer, x: int, y: int, attachment: int = 0) -> list[int]: return [int(b) for b in fbo.read((x, y, 1, 1), 4, attachment=attachment)]
def fails(f) -> str:
    try: f()
    except Exception as e: return e.message
    return ""
def near(a: list[int], b: list[int], d: int = 2) -> bool: return len(a) == len(b) and all(abs(x - y) <= d for x, y in zip(a, b))
def target(size: (int, int) = (8, 8)) -> moderngl.Framebuffer:
    f = ctx.simple_framebuffer(size)
    f.use()
    f.clear()
    return f

test "the context":
    assert ctx.version_code >= 330 and ctx.error == "GL_NO_ERROR" and "GL_VENDOR" in ctx.info and len(ctx.extensions) > 10 and ctx.max_texture_units > 15
    assert moderngl.get_context() is ctx and ctx.debug
    assert "990" in fails(lambda: moderngl.create_context(require=990))

test "buffers":
    b = ctx.buffer([1.0, 2.0, 3.0])
    assert b.size == 12 and b.read_list(f32) == [f32(1), f32(2), f32(3)] and len(b.read()) == 12
    b.write([f32(9)], offset=4)
    assert b.read_list(f32, 1, offset=4) == [f32(9)] and b.read_list(f32)[2] == 3.0
    c = ctx.buffer(reserve=16, dynamic=True)
    c.clear()
    assert c.read() == bytes(16)
    c.clear(chunk=b"\x01\x02\x03\x04")
    assert c.read() == b"\x01\x02\x03\x04" * 4
    c.clear(8, offset=8, chunk=[u16(7)])
    assert c.read_list(u16) == [u16(0x201), u16(0x403), u16(0x201), u16(0x403), u16(7), u16(7), u16(7), u16(7)]
    ctx.copy_buffer(c, b, 8, read_offset=4, write_offset=8)
    assert c.read_list(f32, 2, offset=8) == [f32(9), f32(3)]
    c.orphan(64)
    assert c.size == 64
    c.write_chunks([1, 2, 3], 0, 16, 3)
    assert c.read_list(i32, 1, offset=16) == [i32(2)] and c.read_chunks(4, 0, 16, 3) == [u8(1), u8(0), u8(0), u8(0), u8(2), u8(0), u8(0), u8(0), u8(3), u8(0), u8(0), u8(0)]
    c.write_part([u32(1), u32(2), u32(3)], 1, 2)
    assert c.read_list(u32, 2) == [u32(2), u32(3)]
    out = [u8(0)] * 8
    c.read_into(out, 4, write_offset=4)
    assert out == b"\x00\x00\x00\x00\x02\x00\x00\x00"
    assert ctx.buffer([4000000000, -1]).read_list(u32) == [u32(4000000000), u32(4294967295)]
test "mistakes with buffers":
    b = ctx.buffer(reserve=16)
    assert "20 bytes at 0" in fails(lambda: b.write([1, 2, 3, 4, 5]))
    assert "at 14" in fails(lambda: b.write([1], offset=14)) and "at -4" in fails(lambda: b.write([1], offset=-4))
    assert "17 bytes" in fails(lambda: print(b.read(17))) and "at 17" in fails(lambda: print(b.read(offset=17)))
    assert "at least one byte" in fails(lambda: print(ctx.buffer(b""))) and "reserve" in fails(lambda: print(ctx.buffer()))
    assert "pattern" in fails(lambda: b.clear(chunk=b"abc"))
    b.release()
    b.release()
    assert "released" in fails(lambda: b.write([1]))
    # the driver itself speaks in a debug context
    assert "GL_INVALID" in fails(lambda: ctx.enable_direct(1))
    assert ctx.error == "GL_NO_ERROR"
test "mapped buffers and streams":
    m = ctx.mapped_buffer(64)
    m.write([f32(1), f32(2)], offset=8)
    m.set_u32(0, 77)
    m.set_f32(4, 2.5)
    assert m.read_list(u32, 1) == [u32(77)] and m.read_list(f32, 3, offset=4) == [f32(2.5), f32(1), f32(2)]
    assert "68 bytes" in fails(lambda: m.write([0] * 17)) and "at 62" in fails(lambda: m.set_u32(62, 1)) and "at -1" in fails(lambda: m.set_u32(-1, 1))
    f = ctx.fence()
    assert f.wait() and f.done
    s = ctx.stream_buffer(1000, frames=2)
    places: set[int] = set()
    for i in range(6):
        s.begin()
        at = s.write([i, i + 1])
        assert at % 16 == 0 and s.write([u8(5)] * 3) == at + 16
        assert s.buffer.read_list(i32, 2, offset=at) == [i32(i), i32(i + 1)]
        places.add(at)
        if i == 0: assert "full" in fails(lambda: print(s.write([u8(0)] * 1100)))
        s.end()
    assert len(places) == 2
    m.release()
    assert "released" in fails(lambda: m.set_u32(0, 1))

test "drawing with colours in the vertices":
    prog = ctx.program(vertex_shader=VS, fragment_shader=FS)
    fbo = target()
    vbo = ctx.buffer([-1.0, -1.0, 1.0, 0.0, 0.0, 3.0, -1.0, 1.0, 0.0, 0.0, -1.0, 3.0, 1.0, 0.0, 0.0])
    vao = ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos", "in_color")])
    assert vao.vertices == 3 and vao.instances == 1
    vao.render()
    assert pixel(fbo, 4, 4) == [255, 0, 0, 255]
    fbo.clear()
    prog["shift"].value = (1.0, 0.0)
    vao.render()
    assert pixel(fbo, 1, 4) == [0, 0, 0, 0] and pixel(fbo, 6, 4) == [255, 0, 0, 255] and prog["shift"].value == (1.0, 0.0)
    # the short form, names in one text, an index buffer, part of the vertices
    prog["shift"] = (0, 0)
    for v in [ctx.vertex_array(prog, vbo, "in_pos", "in_color"), ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos in_color")]), ctx.simple_vertex_array(prog, vbo, "in_pos", "in_color"),
              ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos", "in_color")], ctx.buffer([0, 1, 2])), ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos", "in_color")], index_buffer=ctx.buffer([u8(0), u8(1), u8(2)]), index_element_size=1)]:
        fbo.clear()
        v.render(moderngl.TRIANGLES, 3)
        assert pixel(fbo, 7, 7) == [255, 0, 0, 255]
    assert "4 vertices from 0" in fails(lambda: vao.render(vertices=4)) and "from 1" in fails(lambda: vao.render(vertices=3, first=1))
    # tuples of different lengths: two buffers, one with a value per instance
    pos = ctx.buffer([-1.0, -1.0, 3.0, -1.0, -1.0, 3.0])
    col = ctx.buffer([u8(0), u8(255), u8(0), u8(0), u8(0), u8(0), u8(255), u8(0)])
    prog2 = ctx.program(vertex_shader="""#version 330
        in vec2 in_pos; in vec4 in_color; out vec3 v_color;
        void main() { gl_Position = vec4(in_pos, 0.0, 1.0); v_color = in_color.rgb; }""", fragment_shader=FS)
    v2 = ctx.vertex_array(prog2, [(pos, "2f", "in_pos"), (col, "4f1/i", "in_color")])
    assert v2.instances == 2
    v2.render()
    assert pixel(fbo, 4, 4) == [0, 0, 255, 255]
    v2.render(instances=1)
    assert pixel(fbo, 4, 4) == [0, 255, 0, 255]
    v2.render(instances=1, base_instance=1)
    assert pixel(fbo, 4, 4) == [0, 0, 255, 255]
    assert "2 instances from 1" in fails(lambda: v2.render(instances=2, base_instance=1))
    mixed = ctx.vertex_array(prog, [(pos, "2f", "in_pos"), (vbo, "2x4 3f", "in_color")])
    mixed.render()
    assert pixel(fbo, 4, 4) == [255, 0, 0, 255]
    three = ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos", "in_color"), (pos, "2x4")])
    assert three.vertices == 3
test "mistakes with vertex arrays":
    prog = ctx.program(vertex_shader=VS, fragment_shader=FS)
    vbo = ctx.buffer(reserve=60)
    assert "no attribute 'in_pso'" in fails(lambda: print(ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pso", "in_color")])))
    assert ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pso", "in_color")], skip_errors=True).vertices == 3
    assert "2 elements" in fails(lambda: print(ctx.vertex_array(prog, [(vbo, "2f 3f", "in_pos")])))
    assert "wrong element '3q'" in fails(lambda: print(ctx.vertex_array(prog, [(vbo, "3q", "in_pos")])))
    assert "do not fit" in fails(lambda: print(ctx.vertex_array(prog, [(vbo, "5f", "in_pos")])))
    empty = ctx.vertex_array(ctx.program(vertex_shader=FULL), [])
    assert "vertices=" in fails(lambda: empty.render())

test "programs":
    assert "line 3" in fails(lambda: print(ctx.program(vertex_shader="#version 330\nvoid main() {\n  gl_Position = nothing;\n}")))
    assert "gl_Position = nothing" in fails(lambda: print(ctx.program(vertex_shader="#version 330\nvoid main() {\n  gl_Position = nothing;\n}")))
    assert "do not fit together" in fails(lambda: print(ctx.program(vertex_shader="#version 330\nout vec2 a;\nvoid main() { a = vec2(1); gl_Position = vec4(0); }", fragment_shader="#version 330\nin vec3 a;\nout vec4 c;\nvoid main() { c = vec4(a, 1); }")))
    ctx.includes["half"] = "float half_of(float x) { return x * 0.5; }"
    p = ctx.program(vertex_shader=FULL, fragment_shader="""#version 330
        #include "half"
        uniform float a; uniform int b; uniform uint c; uniform bool d; uniform vec4 e; uniform mat4 m; uniform vec3 many[3]; uniform float single[4]; uniform ivec2 iv;
        out vec4 color;
        void main() { color = vec4(half_of(a) + float(b) + float(c) + (d ? 1.0 : 0.0)) + m * e + vec4(many[0] + many[1] + many[2], single[0] + single[1] + single[2] + single[3]) + vec4(iv, 0, 0); }""")
    p["a"] = 2
    p["b"].value = -3
    p["c"] = 4000000000
    p["d"] = True
    p["e"] = (1.0, 2.0, 3.0, 4.0)
    p["iv"] = (5, -6)
    p["m"] = ((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0.5, 0, 0, 1))
    p["many"] = [(1, 2, 3), (4, 5, 6)]
    p["single"].write([f32(1), f32(2), f32(3), f32(4)])
    assert p["a"].value == (2.0,) and p["b"].value == (-3.0,) and p["c"].value == (4000000000.0,) and p["d"].value == (1.0,) and p["iv"].value == (5.0, -6.0)
    assert p["m"].value[12] == 0.5 and p["m"].dimension == 16 and p["many"].array_length == 3 and p["many"].value[:6] == (1.0, 2.0, 3.0, 4.0, 5.0, 6.0) and p["single"].value == (1.0, 2.0, 3.0, 4.0)
    assert "it needs 4 numbers, not 3" in fails(lambda: set_e(p))
    assert "'nothing'" in fails(lambda: print(p["nothing"])) and "a" in p and "z" not in p and p.get("z") is None and not p.set("z", 1) and p.set("a", 1.5) and p["a"].value == (1.5,)
    fbo = target()
    v = ctx.vertex_array(p, [], mode=moderngl.TRIANGLES)
    v.render(vertices=3)
    format, data = p.binary()
    if data:
        q = ctx.program_binary(format, data)
        assert q is not None
        assert "many" in q!
def set_e(p: moderngl.Program): p["e"] = (1, 2, 3)

test "blocks of uniforms and storage":
    if ctx.version_code < 430:              # storage buffers are younger: the message says so
        assert "4.30, this driver knows" in fails(lambda: print(ctx.program(vertex_shader=FULL, fragment_shader="#version 430\nlayout(std430) buffer Data { float xs[]; };\nout vec4 c;\nvoid main() { c = vec4(xs[1]); }")))
        return
    p = ctx.program(vertex_shader=FULL, fragment_shader="""#version 430
        layout(std140) uniform Light { vec4 color; float power; };
        layout(std430) buffer Data { float xs[]; };
        out vec4 c;
        void main() { c = color * power * xs[1]; }""")
    assert p["Light"].kind == "uniform block" and p["Light"].size >= 20 and p["Data"].kind == "storage block"
    p["Light"].binding = 3
    p["Data"] = 2
    u = ctx.buffer([0.0, 1.0, 0.5, 1.0, 0.5, 0.0, 0.0, 0.0])
    s = ctx.buffer([5.0, 2.0])
    u.bind_to_uniform_block(3)
    s.bind_to_storage_buffer(2)
    fbo = target()
    ctx.vertex_array(p, []).render(vertices=3)
    assert near(pixel(fbo, 0, 0), [0, 255, 128, 255])
    assert "uniform block" in fails(lambda: p["Light"].write([1.0]))
    assert "not inside" in fails(lambda: u.bind_to_uniform_block(1, offset=16, size=32))

test "textures":
    show = ctx.program(vertex_shader=FULL, fragment_shader="""#version 330
        uniform sampler2D tex; in vec2 uv; out vec4 c;
        void main() { c = texture(tex, uv); }""")
    v = ctx.vertex_array(show, [])
    fbo = target((2, 2))
    t = ctx.texture((2, 2), 3, b"\xff\x00\x00\x00\xff\x00\x00\x00\xff\xff\xff\xff")
    t.filter = (moderngl.NEAREST, moderngl.NEAREST)
    show["tex"] = 5
    t.use(5)
    v.render(vertices=3)
    assert pixel(fbo, 0, 0) == [255, 0, 0, 255] and pixel(fbo, 1, 0) == [0, 255, 0, 255] and pixel(fbo, 0, 1) == [0, 0, 255, 255] and pixel(fbo, 1, 1) == [255, 255, 255, 255]
    assert t.read() == b"\xff\x00\x00\x00\xff\x00\x00\x00\xff\xff\xff\xff" and fbo.read(components=3) == t.read()
    t.swizzle = "BGR"
    v.render(vertices=3)
    assert pixel(fbo, 0, 0) == [0, 0, 255, 255] and t.swizzle == "BGRA"
    t.write(b"\x01\x02\x03", (1, 1, 1, 1))
    assert t.read()[9:] == b"\x01\x02\x03"
    t.build_mipmaps()
    assert t.levels == 2 and near([int(x) for x in t.read(level=1)], [64, 64, 64], 1)
    assert "are 12 bytes, but the data has 11" in fails(lambda: t.write(bytes(11))) and "not inside" in fails(lambda: t.write(b"abc", (2, 1, 1, 1)))
    # numbers, from and into buffers
    f = ctx.texture((3, 2), 1, [1.0, 2.0, 3.0, 4.0, 5.0, 6.0], dtype="f4")
    b = ctx.buffer(reserve=28)
    f.read_into(b, write_offset=4)
    assert b.read_list(f32, offset=4) == [f32(k + 1) for k in range(6)]
    b.write([f32(8)], offset=4)
    f.write(b, offset=4)
    pb = ctx.buffer(reserve=6)
    assert f.read()[:4] == b"\x00\x00\x00\x41"
    k = ctx.texture((2, 1), 2, [u32(1), u32(2), u32(3), u32(4000000000)], dtype="u4")
    assert len(k.read()) == 16 and k.filter == (moderngl.NEAREST, moderngl.NEAREST)
    k.clear([u32(7), u32(8)])
    assert k.read()[8] == 7
    three = ctx.texture((3, 1), 3, bytes(12), alignment=4)
    assert len(three.read(alignment=4)) == 12 and len(three.read()) == 9
    assert "wrong dtype" in fails(lambda: print(ctx.texture((1, 1), 1, dtype="f3"))) and "components" in fails(lambda: print(ctx.texture((1, 1), 5))) and "0 x 1" in fails(lambda: print(ctx.texture((0, 1), 1)))
    assert "picture of 100000" in fails(lambda: print(ctx.texture((100000, 1), 1)))
test "arrays, cubes and boxes of pixels":
    layers = 5
    data: list[u8] = []
    for i in range(layers): data.extend([u8(i * 50), u8(0), u8(255 - i * 50), u8(255)] * 16)
    a = ctx.texture_array((4, 4, layers), 4, data)
    a.build_mipmaps()
    a.anisotropy = 16.0
    assert a.anisotropy > 1.0 and a.levels == 3 and a.size == (4, 4, 5) and a.read_layer(2, level=2) == [u8(100), u8(0), u8(155), u8(255)] and a.read() == data
    p = ctx.program(vertex_shader=FULL, fragment_shader="""#version 330
        uniform sampler2DArray tex; uniform float layer; in vec2 uv; out vec4 c;
        void main() { c = texture(tex, vec3(uv, layer)); }""")
    fbo = target()
    a.use(0)
    for i in range(layers):
        p["layer"] = i
        ctx.vertex_array(p, []).render(vertices=3)
        assert pixel(fbo, 3, 3) == [i * 50, 0, 255 - i * 50, 255]
    # drawing into one layer
    f = ctx.framebuffer(a.layer(3))
    f.clear(0.0, 1.0, 0.0, 1.0)
    assert a.read_layer(3)[:4] == b"\x00\xff\x00\xff" and a.read_layer(2)[:4] == [u8(100), u8(0), u8(155), u8(255)]
    a.write_layer(0, bytes(64))
    a.write(bytes(8), (1, 1, 4, 2, 1, 1))
    assert a.read_layer(0) == bytes(64) and a.read_layer(4)[20:28] == bytes(8) and a.read_layer(4)[16] == 200
    fixed = ctx.texture_array((8, 8, 2), 4, bytes(512), levels=2)
    fixed.build_mipmaps()
    assert fixed.levels == 2 and "layer 5 of 5" in fails(lambda: print(a.layer(5)))
    cube = ctx.texture_cube((2, 2), 3, [u8(i // 12 * 40) for i in range(72)])
    assert cube.read(5)[0] == 200
    cube.write(1, bytes(12))
    assert cube.read(1) == bytes(12)
    box = ctx.texture3d((2, 2, 2), 1, [u8(i) for i in range(8)])
    box.write(b"\x63", (1, 1, 1, 1, 1, 1))
    assert box.read() == b"\x00\x01\x02\x03\x04\x05\x06\x63"
    box.build_mipmaps()
    assert len(box.read(level=1)) == 1

test "several targets, depth and shadows":
    colors = [ctx.texture((4, 4), 4), ctx.texture((4, 4), 4, dtype="f2")]
    depth = ctx.depth_texture((4, 4), bits=32)
    f = ctx.framebuffer(colors, depth)
    p = ctx.program(vertex_shader="""#version 330
        uniform float z; void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(p * 2.0 - 1.0, z, 1.0); }""", fragment_shader="""#version 330
        layout(location = 0) out vec4 a; layout(location = 1) out vec4 b; uniform vec4 color;
        void main() { a = color; b = color.bgra * 10.0; }""")
    v = ctx.vertex_array(p, [])
    f.use()
    f.clear()
    ctx.enable(moderngl.DEPTH_TEST)
    for z, color in [(0.0, (1.0, 0.0, 0.0, 1.0)), (0.5, (0.0, 1.0, 0.0, 1.0)), (-0.5, (0.0, 0.0, 1.0, 1.0))]:
        p["z"] = z
        p["color"] = color
        v.render(vertices=3)
        assert pixel(f, 1, 1) == ([0, 0, 255, 255] if z < 0 else [255, 0, 0, 255])
    assert ctx.buffer(f.read(components=4, attachment=1, dtype="f4")).read_list(f32, 4) == [f32(10), f32(0), f32(0), f32(10)]
    d = ctx.buffer(f.read(attachment=-1)).read_list(f32)
    assert len(d) == 16 and d[0] == 0.25
    # reversed depth: the nearer one has the greater number
    if ctx.version_code >= 450:
        ctx.reversed_depth()
        f.clear(depth=0.0)
        for z, color in [(0.5, (1.0, 0.0, 0.0, 1.0)), (0.25, (0.0, 1.0, 0.0, 1.0))]:
            p["z"] = z
            p["color"] = color
            v.render(vertices=3)
        assert pixel(f, 1, 1) == [255, 0, 0, 255] and ctx.buffer(f.read(attachment=-1)).read_list(f32, 1) == [f32(0.5)]
        ctx.reversed_depth(False)
    else: f.clear(depth=0.5)
    ctx.disable(moderngl.DEPTH_TEST)
    # comparing in the sampler
    depth.compare_func = "<="
    depth.use(0)
    q = ctx.program(vertex_shader=FULL, fragment_shader="""#version 330
        uniform sampler2DShadow shadow; uniform float z; in vec2 uv; out vec4 c;
        void main() { c = vec4(texture(shadow, vec3(uv, z))); }""")
    g = target()
    for z in [0.4, 0.6]:
        q["z"] = z
        ctx.vertex_array(q, []).render(vertices=3)
        assert pixel(g, 4, 4)[0] == (255 if z < 0.5 else 0)
    shadows = ctx.depth_texture_array((16, 16, 3))
    s = ctx.framebuffer(depth_attachment=shadows.layer(1))
    s.clear(depth=0.25)
    assert ctx.buffer(shadows.read_layer(1)).read_list(f32, 1) == [f32(0.25)] or abs(ctx.buffer(shadows.read_layer(1)).read_list(f32, 1)[0] - 0.25) < 0.0001
    assert "one size" in fails(lambda: print(ctx.framebuffer([colors[0], ctx.texture((5, 4), 4)])))
    assert "needs a depth texture" in fails(lambda: print(ctx.framebuffer(colors[0], colors[1]))) and "no colour" in fails(lambda: print(ctx.framebuffer(depth)))
test "framebuffers":
    f = target((4, 4))
    f.clear(1.0, 0.0, 0.0, 1.0)
    f.clear(0.0, 1.0, 0.0, 1.0, viewport=(1, 1, 2, 2))
    assert pixel(f, 0, 0) == [255, 0, 0, 255] and pixel(f, 1, 1) == [0, 255, 0, 255] and pixel(f, 3, 3) == [255, 0, 0, 255]
    f.clear(color=(0.0, 0.0, 1.0))
    assert pixel(f, 2, 2) == [0, 0, 255, 0]
    white = ctx.program(vertex_shader=FULL, fragment_shader="#version 330\nout vec4 c;\nvoid main() { c = vec4(1); }")
    v = ctx.vertex_array(white, [])
    f.clear()
    f.scissor = (0, 0, 1, 4)
    v.render(vertices=3)
    assert pixel(f, 0, 2) == [255] * 4 and pixel(f, 1, 2) == [0] * 4
    f.scissor = None
    f.clear()
    f.viewport = (2, 2, 2, 2)
    f.color_mask = (True, False, True, True)
    v.render(vertices=3)
    assert pixel(f, 3, 3) == [255, 0, 255, 255] and pixel(f, 1, 1) == [0] * 4 and ctx.viewport == (2, 2, 2, 2)
    f.color_mask = (True, True, True, True)
    # several samples: a smooth edge after copying
    m = ctx.simple_framebuffer((4, 4), samples=4)
    m.use()
    m.clear(0.5, 0.5, 0.5, 1.0)
    ctx.copy_framebuffer(f, m)
    assert near(pixel(f, 0, 0), [128, 128, 128, 255])
    t = ctx.texture((4, 4), 4)
    ctx.copy_framebuffer(t, m)
    assert near([int(x) for x in t.read()[:4]], [128, 128, 128, 255])
    b = ctx.buffer(reserve=64)
    f.read_into(b, components=4)
    assert b.read(4) == f.read(components=4)[:4]
    assert ctx.fbo is m and len(f.read(components=1)) == 16 and "no colour 1" in fails(lambda: print(f.read(attachment=1)))

test "blending, culling and flags":
    p = ctx.program(vertex_shader=FULL, fragment_shader="#version 330\nuniform vec4 color;\nout vec4 c;\nvoid main() { c = color; }")
    v = ctx.vertex_array(p, [])
    f = target()
    f.clear(0.0, 0.0, 1.0, 1.0)
    ctx.enable(moderngl.BLEND)
    p["color"] = (1.0, 0.0, 0.0, 0.5)
    v.render(vertices=3)
    assert near(pixel(f, 0, 0)[:3], [128, 0, 128])
    ctx.blend_func = moderngl.ADDITIVE_BLENDING
    v.render(vertices=3)
    assert pixel(f, 0, 0)[0] == 255 and ctx.blend_func == (1, 1, 1, 1)
    ctx.blend_equation = moderngl.FUNC_REVERSE_SUBTRACT
    v.render(vertices=3)
    assert pixel(f, 0, 0)[0] == 0
    ctx.blend_equation = moderngl.FUNC_ADD
    ctx.blend_func = moderngl.DEFAULT_BLENDING
    ctx.disable(moderngl.BLEND)
    f.clear()
    ctx.enable_only(moderngl.CULL_FACE)
    ctx.front_face = "cw"
    v.render(vertices=3)
    assert pixel(f, 0, 0) == [0] * 4
    ctx.front_face = "ccw"
    v.render(vertices=3)
    assert pixel(f, 0, 0)[0] == 255
    ctx.enable_only(moderngl.NOTHING)
    for bad in [lambda: set_state(0), lambda: set_state(1), lambda: set_state(2)]: assert fails(bad) != ""
def set_state(i: int):
    if i == 0: ctx.front_face = "left"
    elif i == 1: ctx.cull_face = "up"
    else: ctx.depth_func = "=<"

test "many draws in one call":
    # gl_DrawID needs 4.6, or the extension for it; the numbers of the draws are not tested without
    many = ctx.version_code >= 430 and fails(lambda: print(ctx.program(vertex_shader="#version 460\nvoid main() { gl_Position = vec4(gl_DrawID); }"))) == ""
    prog = ctx.program(vertex_shader="""#version 460
        in vec2 in_pos; in vec2 in_at; in uint in_id; flat out uint id;
        void main() { gl_Position = vec4((in_pos * 0.5 + in_at) - 1.0, 0.0, 1.0); id = in_id + uint(gl_DrawID) * 10u; }""" if many else """#version 330
        in vec2 in_pos; in vec2 in_at; in uint in_id; flat out uint id;
        void main() { gl_Position = vec4((in_pos * 0.5 + in_at) - 1.0, 0.0, 1.0); id = in_id; }""", fragment_shader="""#version 330
        flat in uint id; out uint c; void main() { c = id; }""")
    quad = ctx.buffer([0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 1.0, 1.0])
    ibo = ctx.buffer([u16(0), u16(1), u16(2), u16(2), u16(1), u16(3)])
    at = ctx.buffer([0.0, 0.0, 0.5, 0.0, 1.0, 0.0, 1.5, 0.0])
    ids = ctx.buffer([u32(1), u32(2), u32(3), u32(4)])
    vao = ctx.vertex_array(prog, [(quad, "2f", "in_pos"), (at, "2f/i", "in_at"), (ids, "1u/i", "in_id")], ibo, index_element_size=2)
    f = ctx.framebuffer(ctx.texture((4, 4), 1, dtype="u4"))
    f.use()
    f.clear()
    commands = ctx.buffer([u32(6), u32(1), u32(0), u32(0), u32(0), u32(6), u32(2), u32(0), u32(0), u32(2)])
    vao.render_indirect(commands)
    row = lambda: ctx.buffer(f.read((0, 0, 4, 1), 1, dtype="u4")).read_list(u32)
    assert row() == ([u32(1), u32(0), u32(13), u32(14)] if many else [u32(1), u32(0), u32(3), u32(4)])
    f.clear()
    vao.render_indirect(commands, count=1, first=1)
    assert row() == [u32(0), u32(0), u32(3), u32(4)]
    f.clear()
    vao.render_indirect(commands, count=2, counts=ctx.buffer([u32(1)]))
    assert row() == [u32(1), u32(0), u32(0), u32(0)]
    assert "not inside" in fails(lambda: vao.render_indirect(commands, count=3))
    f.clear()
    vao.render(instances=1, base_instance=3)
    assert row() == [u32(0), u32(0), u32(0), u32(4)]
    assert "the target has pixels of the type u4" in fails(lambda: print(f.read()))

test "matrices per instance, transform":
    p = ctx.program(vertex_shader="""#version 330
        in float x; in mat4 m; out float y; out vec2 z;
        void main() { vec4 v = m * vec4(x, 0, 0, 1); y = v.x; z = v.yw; }""", varyings=["y", "z"])
    xs = ctx.buffer([1.0, 2.0, 3.0])
    m = ctx.buffer([2.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 10.0, 20.0, 0.0, 1.0])
    v = ctx.vertex_array(p, [(xs, "1f", "x"), (m, "16f/i", "m")])
    out = ctx.buffer(reserve=36)
    v.transform(out, moderngl.POINTS)
    assert out.read_list(f32) == [f32(12), f32(20), f32(1), f32(14), f32(20), f32(1), f32(16), f32(20), f32(1)]

test "compute shaders":
    if ctx.version_code < 430:
        assert "4.3" in fails(lambda: print(ctx.compute_shader("#version 430\nlayout(local_size_x = 1) in;\nvoid main() {}")))
        return
    s = ctx.compute_shader("""#version 430
        layout(local_size_x = 4) in; layout(std430, binding = 0) buffer A { float xs[]; }; uniform float k;
        void main() { xs[gl_GlobalInvocationID.x] = xs[gl_GlobalInvocationID.x] * k + float(gl_WorkGroupID.x); }""")
    b = ctx.buffer([1.0] * 8)
    b.bind_to_storage_buffer(0)
    s["k"] = 3.0
    s.run(2)
    ctx.memory_barrier()
    assert b.read_list(f32) == [f32(3)] * 4 + [f32(4)] * 4 and s.local_size == (4, 1, 1)
    s.run_indirect(ctx.buffer([u32(1), u32(1), u32(1)]))
    ctx.memory_barrier()
    assert b.read_list(f32)[0] == 9.0 and b.read_list(f32)[4] == 4.0
    img = ctx.texture((4, 4), 4)
    w = ctx.compute_shader("""#version 430
        layout(local_size_x = 1) in; layout(rgba8, binding = 1) writeonly uniform image2D img;
        void main() { imageStore(img, ivec2(gl_GlobalInvocationID.xy), vec4(gl_GlobalInvocationID.x / 4.0, 0, 0, 1)); }""")
    img.bind_to_image(1, read=False)
    w.run(4, 4)
    ctx.memory_barrier()
    assert near([int(img.read()[i * 4]) for i in range(4)], [0, 64, 128, 191])
    assert "does not compile" in fails(lambda: print(ctx.compute_shader("#version 430\nlayout(local_size_x = 1) in;\nvoid main() { x = 1; }")))

test "queries and scopes":
    p = ctx.program(vertex_shader=FULL, fragment_shader="#version 330\nout vec4 c;\nvoid main() { c = vec4(1); }")
    v = ctx.vertex_array(p, [])
    f = target((10, 10))
    q = ctx.query(samples=True, time=True, primitives=True)
    with q: v.render(vertices=3)
    assert q.samples == 100 and q.primitives >= 1 and q.elapsed > 0 and q.ready
    hidden = ctx.query(any_samples=True)
    f.scissor = (0, 0, 0, 0)
    with hidden: v.render(vertices=3)
    f.scissor = None
    f.clear()
    with hidden.crender: v.render(vertices=3)
    assert pixel(f, 5, 5) == [0] * 4 and hidden.samples == 0
    t = ctx.timer()
    for i in range(20):
        with t:
            for k in range(5): v.render(vertices=3)
        ctx.finish()
    assert 0.0 < t.ms < 1000.0
    other = ctx.simple_framebuffer((2, 2))
    tex = ctx.texture((1, 1), 4, b"\x01\x02\x03\x04")
    with ctx.scope(other, moderngl.BLEND, textures=[(tex, 0)]):
        assert ctx.fbo is other and ctx._flags == moderngl.BLEND
        with ctx.group("inside"): v.render(vertices=3)
    assert ctx.fbo is f and ctx._flags == 0 and pixel(other, 1, 1) == [255] * 4

test "samplers":
    t = ctx.texture((2, 1), 1, b"\x00\xff")
    p = ctx.program(vertex_shader=FULL, fragment_shader="#version 330\nuniform sampler2D tex;\nout vec4 c;\nvoid main() { c = vec4(texture(tex, vec2(1.75, 0.5)).r, texture(tex, vec2(0.5, 0.5)).r, 0, 1); }")
    s = ctx.sampler(repeat_x=False, filter=(moderngl.NEAREST, moderngl.NEAREST), texture=t)
    v = ctx.vertex_array(p, [])
    f = target()
    s.use(0)
    v.render(vertices=3)
    assert pixel(f, 0, 0)[0] == 255
    s.border_color = (0.0, 0.0, 0.0, 0.0)
    v.render(vertices=3)
    assert pixel(f, 0, 0)[0] == 0
    s.filter = (moderngl.LINEAR, moderngl.LINEAR)
    v.render(vertices=3)
    assert abs(pixel(f, 0, 0)[1] - 128) < 3
    ctx.clear_samplers()

test "things made elsewhere":
    p = ctx.program(vertex_shader=VS, fragment_shader=FS)
    q = ctx.external_program(p.glo)
    assert q["shift"].dimension == 2 and "no program" in fails(lambda: print(ctx.external_program(99999)))
    b = ctx.buffer([1.0, 2.0])
    c = ctx.external_buffer(b.glo)
    assert c.size == 8 and c.read_list(f32) == [f32(1), f32(2)]
    t = ctx.texture((3, 2), 4)
    u = ctx.external_texture(t.glo, (3, 2), 4)
    u.write(bytes(24))
    assert "3 x 2 pixels, not 2 x 2" in fails(lambda: print(ctx.external_texture(t.glo, (2, 2), 4)))
    ctx.changed()

def many(n: int) -> int:
    last = 0
    for i in range(n): last = ctx.buffer(reserve=100000).glo
    return last
test "objects without an owner are deleted":
    a = many(100)
    assert many(20000) < a + 15000

def bind_and_forget(p: moderngl.Program):
    ctx.buffer([0.0, 1.0, 0.0, 1.0]).bind_to_uniform_block(6)
    ctx.texture((1, 1), 4, b"\xff\xff\xff\xff").use(9)
    p["Light"].binding = 6
    p["t"] = 9
test "what is bound stays alive":
    p = ctx.program(vertex_shader=FULL, fragment_shader="#version 330\nlayout(std140) uniform Light { vec4 color; };\nuniform sampler2D t;\nout vec4 c;\nvoid main() { c = color * texture(t, vec2(0.5)); }")
    bind_and_forget(p)
    many(20000)
    fbo = target()
    ctx.vertex_array(p, []).render(vertices=3)
    assert pixel(fbo, 1, 1) == [0, 255, 0, 255]
test "a second context":
    other = moderngl.create_context(standalone=True, share=True)
    b = ctx.buffer([5.0])
    assert other.external_buffer(b.glo).read_list(f32) == [f32(5)]
    c = other.buffer([6.0])
    # objects switch to their own context by themselves
    assert b.read_list(f32) == [f32(5)] and c.read_list(f32) == [f32(6)] and b.read_list(f32) == [f32(5)]
    other.release()
    assert "closed" in fails(lambda: print(c.read())) and b.read_list(f32) == [f32(5)]
