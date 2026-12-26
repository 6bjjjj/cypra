# list[Particle], field by field in place
from rng import xs_next, xs_mod
N = 200000                               # BENCH_N
STEPS = 200

struct Vec3:
    x: f32
    y: f32
    z: f32

struct Particle:
    pos: Vec3
    vel: Vec3

def random_particle(r: u64) -> Particle:
    pos = Vec3(f32(xs_mod(r, 1024)), f32(xs_mod(r >> 12, 1024)), f32(xs_mod(r >> 24, 1024)))
    vel = Vec3(f32(xs_mod(r >> 36, 256) - 128) / 16, f32(xs_mod(r >> 44, 256) - 128) / 16, f32(xs_mod(r >> 52, 256) - 128) / 16)
    return Particle(pos, vel)

def simulate(ps: list[Particle]):
    for _ in range(STEPS):
        for i in range(N):
            ps[i].vel.y -= 0.0625
            ps[i].pos.x += ps[i].vel.x
            ps[i].pos.y += ps[i].vel.y
            ps[i].pos.z += ps[i].vel.z
            if ps[i].pos.y < 0:
                ps[i].pos.y = -ps[i].pos.y
                ps[i].vel.y = -(ps[i].vel.y * 0.5)

def main():
    ps: list[Particle] = []
    ps.reserve(N)
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        ps.append(random_particle(r))
    simulate(ps)
    total = 0
    for p in ps: total += int(p.pos.x * 16) + int(p.pos.y * 16) + int(p.pos.z * 16)
    print(len(ps))
    print(total)
main()
