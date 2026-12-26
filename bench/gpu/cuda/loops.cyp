# Six loops, each written once: on the graphics card, on all cores and on one core (CYPRA_THREADS=1). loops.cpp has the same in C++.
#     cypra run loops.cyp card|processor
import gpu
import sys
import time

@gpu
def mandelbrot(out: gpu.Array2[i32], limit: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            cx, cy = f32(x) / f32(w) * 3.5 - 2.5, f32(y) / f32(h) * 2.0 - 1.0
            a = b = f32(0)
            n = 0
            while n < limit and a * a + b * b <= 4.0:
                a, b = a * a - b * b + cx, 2.0 * a * b + cy
                n += 1
            out[y, x] = i32(n)

struct Body:
    x: f32
    y: f32
    z: f32
    mass: f32
struct Speed:
    x: f32
    y: f32
    z: f32
@gpu
def attract(bodies: gpu.Array[Body], speeds: gpu.Array[Speed], dt: f32):
    parallel for i in range(len(bodies)):
        me = bodies[i]
        x = y = z = f32(0)
        for o in bodies:
            dx, dy, dz = o.x - me.x, o.y - me.y, o.z - me.z
            d = dx * dx + dy * dy + dz * dz + 0.0001
            f = o.mass / (d * gpu.sqrt(d))
            x += dx * f
            y += dy * f
            z += dz * f
        speeds[i].x += x * dt
        speeds[i].y += y * dt
        speeds[i].z += z * dt
@gpu
def move(bodies: gpu.Array[Body], speeds: gpu.Array[Speed], dt: f32):
    parallel for i in range(len(bodies)):
        bodies[i].x += speeds[i].x * dt
        bodies[i].y += speeds[i].y * dt
        bodies[i].z += speeds[i].z * dt

@gpu
def product(a: gpu.Array2[f32], b: gpu.Array2[f32], c: gpu.Array2[f32]):
    n, m = c.shape
    inner = a.shape[1]
    parallel for i in range(n):
        for j in range(m):
            s = f32(0)
            for k in range(inner): s += a[i, k] * b[k, j]
            c[i, j] = s

@gpu
def blur(src: gpu.Array2[f32], dst: gpu.Array2[f32]):
    h, w = src.shape
    weights = [f32(1), f32(4), f32(6), f32(4), f32(1)]
    parallel for y in range(2, h - 2):
        for x in range(2, w - 2):
            s = f32(0)
            for dy in range(5):
                for dx in range(5): s += src[y + dy - 2, x + dx - 2] * weights[dy] * weights[dx]
            dst[y, x] = s / 256.0

@gpu
def life(old: gpu.Array2[u8], new: gpu.Array2[u8]):
    h, w = old.shape
    parallel for y in range(h):
        up, down = (y + h - 1) % h, (y + 1) % h
        for x in range(w):
            l, r = (x + w - 1) % w, (x + 1) % w
            n = int(old[up, l]) + int(old[up, x]) + int(old[up, r]) + int(old[y, l]) + int(old[y, r]) + int(old[down, l]) + int(old[down, x]) + int(old[down, r])
            new[y, x] = u8(1) if n == 3 or (n == 2 and old[y, x] == 1) else u8(0)

struct Particle:
    x: f32
    y: f32
    vx: f32
    vy: f32
@gpu
def particles(ps: gpu.Array[Particle], suns: gpu.Array[Body], dt: f32):
    parallel for i in range(len(ps)):
        p = ps[i]
        for s in suns:
            dx, dy = s.x - p.x, s.y - p.y
            d = dx * dx + dy * dy + 0.01
            f = s.mass * dt / (d * gpu.sqrt(d))
            p.vx += dx * f
            p.vy += dy * f
        p.x += p.vx * dt
        p.y += p.vy * dt
        if p.x < 0 or p.x > 1: p.vx = -p.vx
        if p.y < 0 or p.y > 1: p.vy = -p.vy
        ps[i] = p

card = len(sys.argv) < 2 or sys.argv[1] == "card"
gpu.use(card)
if card: print("on", gpu.name(), "|", gpu.reason())
def report(name: str, check: float, rounds: int, f):
    if card: time.sleep(1)  # the card is allowed 70 W: every calculation of every program starts after the same rest
    f()
    gpu.sync()
    all: list[float] = []
    until = time.perf_counter() + (1.0 if card else 4.0)
    while len(all) < 2 or time.perf_counter() < until:
        t = time.perf_counter()
        f()
        gpu.sync()
        all.append(time.perf_counter() - t)
    all.sort()
    print(f"{name} {all[0] / rounds * 1000:.4f} {check:.6g}")  # the quickest, and the one in the middle
    print(f"~{name} {all[len(all) // 2] / rounds * 1000:.4f} {check:.6g}")

N = 16384
rng = gpu.Random(7)
picture = gpu.zeros((1080, 1920), i32)
mandelbrot(picture, 1000)
report("mandelbrot", float(sum([int(x) for x in picture.ravel()])), 1, lambda: mandelbrot(picture, 1000))

bodies = gpu.array([Body(rng.random(), rng.random(), rng.random(), 0.001) for i in range(N)])
speeds = gpu.full(N, Speed(0, 0, 0))
def step():
    attract(bodies, speeds, 0.001)
    move(bodies, speeds, 0.001)
step()
report("nbody", float(bodies[5].x), 1, step)

M = 1024
a = gpu.array([[f32((i * 7 + j * 3) % 10) for j in range(M)] for i in range(M)])
b = gpu.array([[f32((i + j * 5) % 7) for j in range(M)] for i in range(M)])
c = gpu.zeros((M, M))
product(a, b, c)
report("product", float(c[17, 33]), 1, lambda: product(a, b, c))

src, dst = gpu.zeros((4096, 4096)), gpu.zeros((4096, 4096))
for y in range(4096):
    for x in range(4096): src[y, x] = f32((x * 13 + y * 7) % 256)
blur(src, dst)
report("blur", float(dst[1000, 1000]), 1, lambda: blur(src, dst))

cells = [gpu.zeros((4096, 4096), u8), gpu.zeros((4096, 4096), u8)]
for y in range(4096):
    for x in range(4096): cells[0][y, x] = u8(1) if (x * x + y * 31 + x * y) % 7 < 3 else u8(0)
def generations():
    for k in range(5):
        life(cells[0], cells[1])
        life(cells[1], cells[0])
life(cells[0], cells[1])
report("life", float(sum([int(x) for x in cells[1].ravel()])), 10, generations)

ps = gpu.array([Particle(rng.random(), rng.random(), 0, 0) for i in range(1000000)])
suns = gpu.array([Body(0.3, 0.3, 0, 0.01), Body(0.7, 0.4, 0, 0.02), Body(0.5, 0.8, 0, 0.01), Body(0.2, 0.7, 0, 0.005)])
def steps():
    for k in range(10): particles(ps, suns, 0.001)
particles(ps, suns, 0.001)
report("particles", float(ps[77].x), 10, steps)
