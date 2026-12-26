# What the way between processor and card costs, compared with C++ (calls.cpp). Every row: the shortest of some rounds, in nanoseconds for one operation.
import gpu, moderngl, time, sys
from gpu import Array
def clock(name: str, many: int, f):
    best = 1e30
    for r in range(400 // many if many < 40 else 15):
        t = time.perf_counter()
        f()
        best = min(best, time.perf_counter() - t)
    print(f"{name:<34}{best / many * 1e9:14.1f}")

@gpu
def scale(a: Array[f32], k: f32):
    parallel for i in range(len(a)): a[i] = a[i] * k + 1
@gpu
def total(a: Array[f32]) -> f32:
    s = f32(0)
    parallel for i in range(len(a)): s += a[i]
    return s

ctx = moderngl.create_context(standalone=True)
gpu._all(True)
print("card:", gpu.name())
a = gpu.zeros(4096)
scale(a, 1)
gpu.sync()
def starts():
    for i in range(100): scale(a, 0.5)
    gpu.sync()
clock("start of a loop", 100, starts)
def waits():
    for i in range(10):
        scale(a, 0.5)
        gpu.sync()
clock("start and wait", 10, waits)
def look():
    s = f32(0)
    for i in range(10):
        scale(a, 0.5)
        s += a[i]
    assert s > 0
clock("start and read one number", 10, look)
def sums():
    s = f32(0)
    for i in range(10): s += total(a)
    assert s > 0
clock("sum of 4096 numbers", 10, sums)

N = 1 << 20
numbers = [f32(i % 1000) for i in range(N)]
def up():
    b = gpu.array(numbers)
clock("4 MB into a new array", 1, up)
big = gpu.array(numbers)
back = [f32(0)] * N
def down():
    back = big.tolist()
clock("4 MB out into a new list", 1, down)
def into():
    big.read_into(back)
clock("4 MB out into the same list", 1, into)

prog = ctx.program(vertex_shader="""#version 330
in vec2 p; uniform mat4 m; uniform vec4 c; out vec4 v;
void main() { gl_Position = m * vec4(p, 0.0, 1.0); v = c; }""", fragment_shader="""#version 330
in vec4 v; out vec4 f; void main() { f = v; }""")
points = ctx.buffer([f32(x) for x in (0, 0, 0.01, 0, 0, 0.01)])
vao = ctx.vertex_array(prog, [(points, "2f", "p")])
vao2 = ctx.vertex_array(prog, [(points, "2f", "p")])
fbo = ctx.simple_framebuffer((64, 64))
fbo.use()
prog["m"] = (1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
prog["c"] = (1, 0, 0, 1)
def draws():
    for i in range(1000): vao.render()
    ctx.finish()
clock("draw", 1000, draws)
c = prog["c"]
def colours():
    for i in range(1000):
        c.value = (f32(i & 1), 0, 0, 1)
        vao.render()
    ctx.finish()
clock("draw with a new colour", 1000, colours)
def switches():
    for i in range(1000):
        if i & 1: vao.render()
        else: vao2.render()
    ctx.finish()
clock("draw with another vertex array", 1000, switches)
small = ctx.buffer(reserve=65536, dynamic=True)
some = [f32(i) for i in range(16)]
def writes():
    for i in range(1000): small.write(some, offset=(i & 1023) * 64)
    ctx.finish()
clock("64 bytes into a buffer", 1000, writes)
stream = ctx.stream_buffer(1 << 20)
def streams():
    stream.begin()
    for i in range(1000): stream.write(some)
    stream.end()
    ctx.finish()
clock("64 bytes into a stream buffer", 1000, streams)
picture = ctx.texture((256, 256), 4)
pixels = [u8(i & 255) for i in range(256 * 256 * 4)]
def pictures():
    for i in range(20): picture.write(pixels)
    ctx.finish()
clock("picture of 256 x 256", 20, pictures)
def reads():
    for i in range(20): fbo.read(components=4)
clock("64 x 64 pixels back", 20, reads)
