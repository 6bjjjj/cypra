# Three of the loops of loops.cyp, written a little better and just as simply: no blocks, no shared memory, nothing that only an expert of the card knows.
#     cypra run better.cyp
import gpu
import time

struct Body:
    x: f32
    y: f32
    z: f32
    mass: f32
struct Speed:
    x: f32
    y: f32
    z: f32
struct Particle:
    x: f32
    y: f32
    vx: f32
    vy: f32

# 1 / sqrt(d) once instead of a root and a division
@gpu
def attract(bodies, speeds, dt: f32):
    parallel for i in range(len(bodies)):
        me = bodies[i]
        x = y = z = f32(0)
        for o in bodies:
            dx, dy, dz = o.x - me.x, o.y - me.y, o.z - me.z
            r = 1.0 / gpu.sqrt(dx * dx + dy * dy + dz * dz + 0.0001)
            f = o.mass * r * r * r
            x += dx * f
            y += dy * f
            z += dz * f
        speeds[i].x += x * dt
        speeds[i].y += y * dt
        speeds[i].z += z * dt
@gpu
def move(bodies, speeds, dt: f32):
    parallel for i in range(len(bodies)):
        bodies[i].x += speeds[i].x * dt
        bodies[i].y += speeds[i].y * dt
        bodies[i].z += speeds[i].z * dt

# 1 4 6 4 1 along a row, and the same down the five rows: no table of weights, no loops
def across(p, y, x): return p[y, x - 2] + p[y, x + 2] + 4.0 * (p[y, x - 1] + p[y, x + 1]) + 6.0 * p[y, x]
@gpu
def blur(src, dst):
    h, w = src.shape
    parallel for y in range(2, h - 2):
        for x in range(2, w - 2):
            dst[y, x] = (across(src, y - 2, x) + across(src, y + 2, x) + 4.0 * (across(src, y - 1, x) + across(src, y + 1, x)) + 6.0 * across(src, y, x)) / 256.0

@gpu
def particles(ps, suns, dt: f32):
    parallel for i in range(len(ps)):
        p = ps[i]
        for s in suns:
            dx, dy = s.x - p.x, s.y - p.y
            r = 1.0 / gpu.sqrt(dx * dx + dy * dy + 0.01)
            f = s.mass * dt * r * r * r
            p.vx += dx * f
            p.vy += dy * f
        p.x += p.vx * dt
        p.y += p.vy * dt
        if p.x < 0 or p.x > 1: p.vx = -p.vx
        if p.y < 0 or p.y > 1: p.vy = -p.vy
        ps[i] = p

print("on", gpu.name(), "|", gpu.reason())
def report(name: str, check: float, rounds: int, f):
    time.sleep(1)  # the card is allowed 70 W: every calculation of every program starts after the same rest
    f()
    gpu.sync()
    all: list[float] = []
    until = time.perf_counter() + 1.0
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
bodies = gpu.array([Body(rng.random(), rng.random(), rng.random(), 0.001) for i in range(N)])
speeds = gpu.full(N, Speed(0, 0, 0))
def step():
    attract(bodies, speeds, 0.001)
    move(bodies, speeds, 0.001)
step()
report("nbody", float(bodies[5].x), 1, step)

src, dst = gpu.zeros((4096, 4096)), gpu.zeros((4096, 4096))
for y in range(4096):
    for x in range(4096): src[y, x] = f32((x * 13 + y * 7) % 256)
blur(src, dst)
report("blur", float(dst[1000, 1000]), 1, lambda: blur(src, dst))

ps = gpu.array([Particle(rng.random(), rng.random(), 0, 0) for i in range(1000000)])
suns = gpu.array([Body(0.3, 0.3, 0, 0.01), Body(0.7, 0.4, 0, 0.02), Body(0.5, 0.8, 0, 0.01), Body(0.2, 0.7, 0, 0.005)])
def steps():
    for k in range(10): particles(ps, suns, 0.001)
particles(ps, suns, 0.001)
report("particles", float(ps[77].x), 10, steps)
