# Loops in which every iteration changes only its own elements, started again and again: on NVIDIA's cards many starts may be one (compiler/src/gpu/own.rs, std/gpuown.h).
# Whatever the card does, the arrays must hold bit for bit what single starts give, after any number of them, and whatever happens between them. CYPRA_PTX_OWN=off
# switches it off, CYPRA_PTX_OWN=patient holds starts back however slowly they come; all ways have to pass.
import gpu
import random

gpu._all(True)          # also the short loops, for which the processor would be chosen
random.seed(21)

# the same steps, once in a row and once with a wait behind every start (then each of them runs alone); `n` steps, a look, `n` steps ...
def same(make, step, look, counts: list[int]):
    a, b = make(), make()
    for n in counts:
        for k in range(n): step(a, k)
        for k in range(n):
            step(b, k)
            gpu.sync()
        x, y = look(a), look(b)
        assert x == y, f"after {n} of {counts}"
# ... and against the processor, for loops that calculate with whole numbers only
def same_there(make, step, look, counts: list[int]):
    same(make, step, look, counts)
    old = gpu.use(True)
    a = make()
    for n in counts:
        for k in range(n): step(a, k)
    x = look(a)
    gpu.use(False)
    b = make()
    for n in counts:
        for k in range(n): step(b, k)
    y = look(b)
    gpu.use(old)
    assert x == y, "not as on the processor"
MANY = [1, 2, 3, 10, 10, 10, 7, 12, 64, 65, 130, 1, 1, 5]

def number(v: f32) -> float: return float(v)         # (exact)
def numbers(a: gpu.Array[f32]) -> list[float]: return [number(v) for v in a.tolist()]

# ---------------------------------------------------------------- the rule applies

struct Sun:
    x: f32
    y: f32
    mass: f32
struct Particle:
    x: f32
    y: f32
    vx: f32
    vy: f32
suns = gpu.array([Sun(0.3, 0.3, 0.01), Sun(0.7, 0.4, 0.02), Sun(0.5, 0.8, 0.01)])
@gpu
def fly(ps: gpu.Array[Particle], suns: gpu.Array[Sun], dt: f32):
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
start = [Particle(f32(random.random()), f32(random.random()), 0, 0) for i in range(1000)]
def swarm(): return gpu.array(start)
def look_swarm(ps: gpu.Array[Particle]) -> list[float]:
    out: list[float] = []
    for p in ps.tolist(): out += [number(p.x), number(p.y), number(p.vx), number(p.vy)]
    return out
def fly_same(ps: gpu.Array[Particle], k: int): fly(ps, suns, 0.01)
def fly_other(ps: gpu.Array[Particle], k: int): fly(ps, suns, 0.001 * f32(k + 1))
def fly_two(ps: gpu.Array[Particle], k: int): fly(ps, suns, 0.01 if k < 20 else 0.02)
test "particles": same(swarm, fly_same, look_swarm, MANY)
test "another time step in every start": same(swarm, fly_other, look_swarm, MANY)
test "another time step from some start on": same(swarm, fly_two, look_swarm, [10, 30, 25, 40, 40])
test "no suns, one particle":
    none = gpu.array([Sun(0, 0, 0)] * 0)
    def alone(ps: gpu.Array[Particle], k: int): fly(ps, none, 0.01)
    same(lambda: gpu.array(start[:1]), alone, look_swarm, [1, 5, 5])
    same(lambda: gpu.array(start[:257]), fly_same, look_swarm, [9, 9])

# two lists that are written, one that is read at the same place, one number of it only now and then
struct Springs:
    at: gpu.Array[f32]
    speed: gpu.Array[f32]
    rest: gpu.Array[f32]
@gpu
def swing(at: gpu.Array[f32], speed: gpu.Array[f32], rest: gpu.Array[f32], k: f32, dt: f32):
    parallel for i in range(len(at)):
        speed[i] += (rest[i] - at[i]) * k * dt
        speed[i] *= 0.999
        at[i] += speed[i] * dt
def springs() -> Springs:
    n = 700
    return Springs(gpu.array([f32(i % 17) * 0.1 for i in range(n)]), gpu.zeros(n), gpu.array([f32(i % 5) * 0.3 for i in range(n)]))
def swing_same(s: Springs, k: int): swing(s.at, s.speed, s.rest, 3.0, 0.01)
def look_springs(s: Springs) -> list[float]: return numbers(s.at) + numbers(s.speed) + numbers(s.rest)
test "springs, two lists": same(springs, swing_same, look_springs, MANY)

# a product that goes into memory and is added to later: here and in single starts it is rounded twice
@gpu
def rounded(a: gpu.Array[f32], b: gpu.Array[f32], c: gpu.Array[f32]):
    parallel for i in range(len(a)):
        a[i] = a[i] + b[i]
        a[i] = a[i] * c[i]
@gpu
def rounded2(a: gpu.Array[f32], b: gpu.Array[f32], c: gpu.Array[f32]):
    parallel for i in range(len(a)):
        a[i] = a[i] * c[i]
        a[i] = a[i] + b[i]
def rounded_same(s: Springs, k: int): rounded(s.at, s.rest, s.speed)
def rounded2_same(s: Springs, k: int): rounded2(s.at, s.rest, s.speed)
def rounding(): return Springs(gpu.array([f32(random_at(i)) for i in range(600)]), gpu.array([0.3 + 0.7 * random_at(i + 7) for i in range(600)]), gpu.array([random_at(i + 13) for i in range(600)]))
def random_at(i: int) -> f32: return gpu.Random(5, i).random()
test "products and sums": 
    same(rounding, rounded_same, look_springs, MANY)
    same(rounding, rounded2_same, look_springs, MANY)

@gpu
def spin(v: gpu.Array[f32], dt: f32):       # three numbers of a point in one list
    parallel for i in range(len(v) // 3):
        x, y, z = v[3 * i], v[3 * i + 1], v[3 * i + 2]
        v[3 * i] = x + dt * (10.0 * (y - x))
        v[3 * i + 1] = y + dt * (x * (28.0 - z) - y)
        v[3 * i + 2] = z + dt * (x * y - 2.6666667 * z)
def points(): return gpu.array([1.0 + random_at(i) for i in range(3 * 333 + 1)])
def spin_same(v: gpu.Array[f32], k: int): spin(v, 0.005)
test "three places of one list": same(points, spin_same, numbers, MANY)

@gpu
def cool(a: gpu.Array2[f32], b: gpu.Array2[f32], f: f32):
    h, w = a.shape
    parallel for y in range(h):
        for x in range(w): a[y, x] = a[y, x] * f + b[y, x]
struct Pair:
    a: gpu.Array2[f32]
    b: gpu.Array2[f32]
def cool_same(p: Pair, k: int): cool(p.a, p.b, 0.9)
def cool_other(p: Pair, k: int): cool(p.a, p.b, 0.9 + 0.01 * f32(k % 7))
def look_pair(p: Pair) -> list[float]: return [number(v) for v in p.a.ravel()] + [number(v) for v in p.b.ravel()]
def fields(h: int, w: int) -> Pair: return Pair(gpu.array([[random_at(y * w + x) for x in range(w)] for y in range(h)]), gpu.array([[random_at(y + x * h) for x in range(w)] for y in range(h)]))
test "two dimensions, short and long rows":
    same(lambda: fields(20, 33), cool_same, look_pair, [1, 9, 9, 20])
    same(lambda: fields(33, 20), cool_other, look_pair, [1, 9, 9, 20])
    same(lambda: fields(3, 700), cool_same, look_pair, [9, 9])
    same(lambda: fields(4, 256), cool_other, look_pair, [9, 9])

@gpu
def walk(a: gpu.Array[i32], b: gpu.Array[u32], step: int):         # a random walk with the number of the step, as gpu.Random is used
    parallel for i in range(len(a)):
        r = gpu.Random(step, i)
        d = i32(r.bits() & 3)
        x = a[i]
        if d == 0 and x < 100: x += 1
        elif d == 1 and x > -100: x -= 1
        a[i] = x
        b[i] = (b[i] ^ (b[i] << 13)) *% 5 +% r.bits()
struct Walk:
    a: gpu.Array[i32]
    b: gpu.Array[u32]
def walkers(): return Walk(gpu.zeros(900, i32), gpu.array([u32(i * 77 + 1) for i in range(900)]))
def walk_on(w: Walk, k: int): walk(w.a, w.b, k)
def walk_back(w: Walk, k: int): walk(w.a, w.b, -k)
def look_walk(w: Walk) -> list[int]: return [int(v) for v in w.a.tolist()] + [int(v) for v in w.b.tolist()]
test "a random walk, the number of the step": 
    same(walkers, walk_on, look_walk, MANY)
    same(walkers, walk_back, look_walk, [3, 10, 10])

# numbers of all kinds in a struct, some of which only a few iterations write; an iteration that ends early; a variable that not every way sets; a local list
struct Mixed:
    a: u8
    b: i16
    c: bool
    d: u32
    e: i64
    f: f64
    g: f32
@gpu
def mix(m: gpu.Array[Mixed], t: gpu.Array[i32], limit: int, on: bool):
    parallel for i in range(len(m)):
        if m[i].d % 7 == 3 and on:
            m[i].d ^= 0x55
            continue
        last = [i32(0), i32(0), i32(0), i32(0)]
        for k in range(4): last[k] = t[i] + i32(k) * i32(m[i].b & 15)
        if m[i].c: extra = last[int(m[i].a & 3)]
        else: extra = i32(5)
        m[i].d = (m[i].d *% 1664525 +% 1013904223) ^ u32(extra & 0xFFFF)
        m[i].a = u8(m[i].d >> 24)
        m[i].c = m[i].d & 1024 != 0
        if i < limit: m[i].b = i16(int(m[i].d & 0x7FFF) - 1000)
        m[i].e ^= i64(m[i].d) << 7
        m[i].g = m[i].g * 0.5 + 1.0
struct Mixture:
    m: gpu.Array[Mixed]
    t: gpu.Array[i32]
def mixture(): return Mixture(gpu.array([Mixed(u8(i & 255), i16(i - 300), i % 3 == 0, u32(i * 991), i64(i) << 33, i * 0.25, f32(i)) for i in range(500)]), gpu.array([i32(i % 50) for i in range(500)]))
def mix_same(x: Mixture, k: int): mix(x.m, x.t, 250, True)
def mix_other(x: Mixture, k: int): mix(x.m, x.t, 10 * k, k % 3 == 0)
def look_mix(x: Mixture) -> list[str]: return [repr(v) for v in x.m.tolist()]
test "numbers of all kinds":
    same_there(mixture, mix_same, look_mix, [1, 2, 9, 9, 30])
    same_there(mixture, mix_other, look_mix, [1, 2, 9, 9, 30])

@gpu(f64=True)
def slow(a: gpu.Array[f64], b: gpu.Array[int], times: int):
    parallel for i in range(len(a)):
        for k in range(times): a[i] = a[i] * 0.75 + f64(k)
        b[i] ^= i64(a[i]) << 3
struct Doubles:
    a: gpu.Array[f64]
    b: gpu.Array[int]
def doubles(): return Doubles(gpu.array([i * 0.1 for i in range(300)]), gpu.zeros(300, int))
def slow_same(x: Doubles, k: int): slow(x.a, x.b, 6)
def slow_other(x: Doubles, k: int): slow(x.a, x.b, k % 9)
def look_doubles(x: Doubles) -> list[str]: return [repr(v) for v in x.a.tolist()] + [str(v) for v in x.b.tolist()]
test "64 bits, and a loop with another number of rounds in every start":
    same(doubles, slow_same, look_doubles, [1, 3, 9, 9])
    same(doubles, slow_other, look_doubles, [1, 3, 9, 9, 20])

@gpu
def by_lists(a: list[u32], b: list[u32], times: int):      # lists of the program, and all starts inside of one call
    for k in range(times):
        parallel for i in range(len(a)): a[i] = (a[i] ^ (a[i] >> 3)) *% 7 +% b[i]
test "lists, inside of one function":
    a, b = [u32(i) for i in range(400)], [u32(i * i) for i in range(400)]
    c = a.copy()
    by_lists(a, b, 13)
    for k in range(13):
        for i in range(400): c[i] = (c[i] ^ (c[i] >> 3)) *% 7 +% b[i]
    assert a == c

# ---------------------------------------------------------------- what happens between the starts

@gpu
def turn(a: gpu.Array[u32], b: gpu.Array[u32], c: int):
    parallel for i in range(len(a)): a[i] = (a[i] *% 5 +% b[i]) ^ (a[i] >> 7) ^ u32(c & 0xFFFF)
@gpu
def neighbours(a: gpu.Array[u32], out: gpu.Array[u32]):
    n = len(a)
    parallel for i in range(n): out[i] = a[(i + 1) % n] ^ a[i]
def fresh(n: int): return gpu.array([u32(i * 7919 + 1) for i in range(n)])
def between() -> list[u32]:
    a, b, c, out = fresh(600), fresh(600), gpu.zeros(600, u32), [u32(0)] * 0
    for k in range(5): turn(a, b, 1)
    neighbours(a, c)                    # another loop reads what is still held back
    for k in range(5): turn(a, b, 1)
    out += [a[3], a[599]]               # the processor reads
    for k in range(5): turn(a, b, 1)
    a[7] = 5                            # ... and writes
    for k in range(5): turn(a, b, 1)
    b[7] = 6                            # ... into the list that is only read
    for k in range(5): turn(a, b, 1)
    for k in range(5): turn(b, a, 1)    # the lists have changed their places
    for k in range(3):
        turn(a, b, 1)
        turn(b, a, 2)
        turn(c, a, 3)
    for k in range(4): turn(a, b, 1)
    d = a.copy()
    for k in range(4): turn(a, b, 1)
    b.fill(3)
    for k in range(4): turn(a, b, 1)
    a.set([u32(i) for i in range(600)])
    for k in range(4): turn(a, b, 1)
    e = fresh(300)
    for k in range(4): turn(e, b, 1)     # another length
    for k in range(4): turn(a, b, 70000 * k)
    return out + a.tolist() + b.tolist() + c.tolist() + d.tolist() + e.tolist()
def there(f):
    old = gpu.use(True)
    x, y = f(), f()
    gpu.use(False)
    z = f()
    gpu.use(old)
    assert x == z and y == z
test "other work between the starts": there(between)

def gone() -> list[u32]:
    out: list[u32] = []
    b = fresh(500)
    for i in range(8):
        a = fresh(500)
        for k in range(4 + i): turn(a, b, k)
        if i % 2 == 0: out += a.tolist()        # nobody ever waits for the others, and new arrays take their memory
    return out
test "arrays that nobody needs any more": there(gone)

def pictures() -> list[u32]:                    # one step, or a few, for each picture
    a, b, out = fresh(400), fresh(400), [u32(0)] * 0
    for p in range(12):
        for k in range([1, 1, 1, 3, 3, 3, 3, 5, 2, 1, 1, 9][p]): turn(a, b, 9)
        out.append(a[p])
    return out + a.tolist()
test "some steps for each picture": there(pictures)

def turned(n: int):
    a, b = fresh(500), fresh(500)
    for k in range(n): turn(a, b, k)
    return a
# the main thread has not waited: the other one must see all starts (with OpenGL it has to wait, as always). Other threads see only what never changes again
one, two, three = turned(3), turned(7), turned(12)
if not gpu._teams(): gpu.sync()
def look(i: int) -> list[u32]: return one.tolist() if i == 0 else two.tolist() if i == 1 else three.tolist()
seen = [t.join() for t in [spawn look(i % 3) for i in range(6)]]
test "another thread reads":
    for i in range(6): assert seen[i] == turned([3, 7, 12][i % 3]).tolist()

def alone(n: int) -> int:                       # its own arrays: loops of a thread that is not the card's run on the processor
    a, b = fresh(n), fresh(n)
    for k in range(5): turn(a, b, k)
    return sum([int(x) for x in a.tolist()]) + sum([int(x) for x in (b * u32(2)).tolist()[:3]])
test "every thread has arrays of its own":
    got = [t.join() for t in [spawn alone(400 + i) for i in range(6)]]
    assert got == [alone(400 + i) for i in range(6)]

# ---------------------------------------------------------------- the rule must not apply

@gpu
def pass_on(a: gpu.Array[u32], b: gpu.Array[u32]):         # every round needs what its neighbours have made
    n = len(a)
    parallel for i in range(n): b[i] = a[(i + 1) % n] +% b[i]
def passing() -> list[u32]:
    a, b = fresh(300), fresh(300)
    for k in range(9):
        pass_on(a, b)
        pass_on(b, a)
    for k in range(9): pass_on(a, b)            # (here it does: a does not change)
    return a.tolist() + b.tolist()
test "neighbours in turns": there(passing)

@gpu
def looks_far(a: gpu.Array[i32], to: gpu.Array[i32]):      # an index out of a list that may be wrong
    parallel for i in range(len(a)): a[i] = (a[i] + to[int(a[i])]) % 100
def wrong_index() -> str:
    a, to = gpu.array([i32(i % 90) for i in range(300)]), gpu.array([i32(3) for i in range(95)])
    try:
        for k in range(20): looks_far(a, to)
        gpu.sync()
    except IndexError as e: return e.message
    return "no error"
test "an index that is wrong in a later start": assert "out of range" in wrong_index() or "out of bounds" in wrong_index(), wrong_index()

@gpu
def grows(a: gpu.Array[i32]):
    parallel for i in range(len(a)): a[i] = a[i] * 3 + 1
def too_large() -> str:
    a = gpu.array([i32(i) for i in range(300)])
    try:
        for k in range(25): grows(a)
        gpu.sync()
    except OverflowError as e: return "overflow"
    return "no error"
test "a number that becomes too large": assert too_large() == "overflow"

@gpu
def divides(a: gpu.Array[i32], b: gpu.Array[i32]):
    parallel for i in range(len(a)):
        b[i] = 100 // a[i]
        a[i] = (a[i] - 1) & 0xFFFF
def by_zero(n: int) -> str:
    a = gpu.array([i32(i + 6) for i in range(300)])
    b = gpu.zeros(300, i32)
    try:
        for k in range(n): divides(a, b)
        gpu.sync()
    except ZeroDivisionError as e: return "division"
    return str(sum([int(x) for x in b.tolist()]))
@gpu
def both_ways(a: gpu.Array[i32], b: gpu.Array[i32], times: int):   # two mistakes that can happen, behind a loop with an unknown number of rounds
    parallel for i in range(len(a)):
        for k in range(times): b[i] ^= i32(k)
        if i % 2 == 0: a[i] = a[i] * 2 + 1
        else: b[i] = 100 // (a[i] - 40)
        a[i] = a[i] + 1
def which(first: int, second: int, n: int) -> str:
    a, b = gpu.array([i32(0) for i in range(300)]), gpu.zeros(300, i32)
    a[10], a[11] = i32(first), i32(second)
    try:
        for k in range(n): both_ways(a, b, 5)
        gpu.sync()
    except ZeroDivisionError as e: return "division"
    except OverflowError as e: return "overflow"
    return "none"
test "the first mistake is reported":
    # number 10 doubles until it is too large, number 11 goes up to 40
    gpu.sync()
    assert which(0, 0, 8) == "none"
    assert which(1 << 29, 38, 12) == "overflow"     # in start 2, the other one in start 3
    assert which(1 << 20, 37, 12) == "division"     # 4 and 11
    assert which(1 << 20, 31, 12) == "division"     # 10 and 11
    assert which(1 << 24, 31, 12) == "overflow"     # 7 and 10
test "a division by zero in the seventh start":
    assert by_zero(6) != "division" and by_zero(7) == "division" and by_zero(12) == "division"

@gpu
def copies(a: gpu.Array[f32], b: gpu.Array[f32]):          # no start needs the one before: each of them is work of its own
    parallel for i in range(len(a)): a[i] = b[i] * 2.0
@gpu
def adds(a: gpu.Array[u32], h: gpu.Array[u32]) -> int:
    total = 0
    parallel for i in range(len(a)):
        a[i] = a[i] *% 3
        total += int(a[i] & 7)
        h[int(a[i] & 15)] += 1
    return total
def summed() -> list[int]:
    a, h, out = fresh(400), gpu.zeros(16, u32), [0] * 0
    for k in range(6): out.append(adds(a, h))
    return out + [int(v) for v in h.tolist()] + [int(v) for v in a.tolist()]
test "copies, sums and counts":
    a, b = gpu.zeros(300), gpu.array([f32(i) for i in range(300)])
    for k in range(5): copies(a, b)
    assert a.tolist() == [f32(2 * i) for i in range(300)]
    there(summed)

@gpu
def until(a: gpu.Array[u32]):                              # nobody knows how long it takes
    parallel for i in range(len(a)):
        while a[i] & 63 != 5: a[i] = a[i] *% 5 +% 3
        a[i] = a[i] +% 64
def waited() -> list[u32]:
    a = fresh(300)
    for k in range(7): until(a)
    return a.tolist()
test "a loop without a known end": there(waited)

@gpu
def two_places(a: gpu.Array[u32], j: int):                 # nobody knows whether both places are the same
    parallel for i in range(100):
        a[i] = a[i] *% 3 +% 1
        a[i + j] = a[i + j] ^ a[i]
def twice() -> list[u32]:
    a = fresh(300)
    for k in range(7): two_places(a, 0)
    for k in range(7): two_places(a, 100 + k)
    return a.tolist()
test "places that may be the same": there(twice)

test "one list under two names":
    a = fresh(100)
    try:
        for k in range(3): turn(a, a, 1)
        assert False
    except RuntimeError as e: assert "another name" in e.message
