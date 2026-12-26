# list[Particle], a struct of two f32 vectors
from rng import xs_next, xs_mod
N = 200000                               # BENCH_N
STEPS = 200

struct Vec3:
    x: f32
    y: f32
    z: f32
    def __add__(self, o: Vec3) -> Vec3: return Vec3(self.x + o.x, self.y + o.y, self.z + o.z)

struct Particle:
    pos: Vec3
    vel: Vec3

GRAVITY = Vec3(0, -0.0625, 0)

# A position is a whole number below 1024, a velocity a multiple of 1/16 between -8 and 8.
def random_particle(r: u64) -> Particle:
    pos = Vec3(f32(xs_mod(r, 1024)), f32(xs_mod(r >> 12, 1024)), f32(xs_mod(r >> 24, 1024)))
    vel = Vec3(f32((xs_mod(r >> 36, 256) - 128) / 16), f32((xs_mod(r >> 44, 256) - 128) / 16), f32((xs_mod(r >> 52, 256) - 128) / 16))
    return Particle(pos, vel)

def step(ps: list[Particle]):
    for i, p in enumerate(ps):
        p.vel += GRAVITY
        p.pos += p.vel
        if p.pos.y < 0:                  # it bounces and loses half of its speed
            p.pos.y = -p.pos.y
            p.vel.y = -p.vel.y / 2
        ps[i] = p

def main():
    ps: list[Particle] = []
    r: u64 = 12345
    for _ in range(N):
        r = xs_next(r)
        ps.append(random_particle(r))
    for _ in range(STEPS): step(ps)
    print(len(ps))
    print(sum(int(p.pos.x * 16) + int(p.pos.y * 16) + int(p.pos.z * 16) for p in ps))
main()
