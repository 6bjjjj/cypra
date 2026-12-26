# Every function of random for seeds of every kind, then mixed sequences of calls: the output must be CPython's to the last digit
import random

def show(r):
    print("random", r.random(), r.random(), r.random())
    print("bits", [r.getrandbits(k) for k in range(0, 64)])
    print("int", r.randint(1, 6), r.randint(-5, 5), r.randint(0, 2 ** 40), r.randint(-9223372036854775807 - 1, 9223372036854775807), r.randint(9223372036854775806, 9223372036854775807))
    print("range", r.randrange(10), r.randrange(3, 30), r.randrange(10, 0, -3), r.randrange(5, 21, 5), r.randrange(1), r.randrange(-100, 100, 7), r.randrange(0, 1 << 62), r.randrange(-9223372036854775807 - 1, 9223372036854775807))
    print("choice", r.choice([1, 2, 3]), r.choice("abcdef"), r.choice(["x"]), r.choice((1.5, 2.5, 3.5)), r.choice(list(range(1000000))))
    xs = list(range(20))
    r.shuffle(xs)
    ys = ["a", "b", "c", "d", "e"]
    r.shuffle(ys)
    zs = list(range(1000))
    r.shuffle(zs)
    print("shuffle", xs, ys, zs[:10], sum(i * v for i, v in enumerate(zs)))
    print("sample", r.sample(list(range(10)), 3), r.sample(list(range(100)), 10), r.sample(list(range(10000)), 5), r.sample("abcdefgh", 4), r.sample(range(30), 30)[:5], r.sample((1, 2, 3, 4, 5), 2))
    print("sample big k", r.sample(list(range(1000)), 300)[-5:], r.sample(range(100000), 1000)[-3:], r.sample(range(1000), 6), r.sample(range(1000), 5))
    print("counts", r.sample(["red", "blue"], 5, counts=[4, 2]), r.sample([10, 20, 30], 4, counts=[1, 2, 3]), r.sample(["a", "b"], 30, counts=[100, 200])[:6])
    print("choices", r.choices([1, 2, 3], k=5), r.choices("ab"), r.choices([1, 2, 3], weights=[1, 0, 5], k=6), r.choices([1, 2, 3], [0.1, 0.2, 0.7], k=4))
    print("cum", r.choices(["x", "y", "z"], cum_weights=[1, 5, 6], k=6), r.choices(range(5), cum_weights=[0.5, 1.0, 2.5, 3.0, 3.25], k=5), r.choices((7, 8), k=3))
    print("uniform", r.uniform(1, 2), r.uniform(-1.5, 3), r.uniform(10, 1), r.triangular(), r.triangular(0, 10, 2), r.triangular(5, 1), r.triangular(1.0, 1.0, 1.0), r.triangular(0.0, 1.0, 0.9))
    print("gauss", r.gauss(), r.gauss(), r.gauss(5, 2), r.gauss(-1.0, 0.5), r.gauss(mu=3))
    print("normal", r.normalvariate(), r.normalvariate(2, 3), r.lognormvariate(0, 1), r.lognormvariate(1.5, 0.25))
    print("expo", r.expovariate(), r.expovariate(0.5), r.expovariate(-3), r.vonmisesvariate(0, 0), r.vonmisesvariate(1, 4), r.vonmisesvariate(6, 0.5), r.vonmisesvariate(-2, 100))
    print("gamma", r.gammavariate(0.5, 1), r.gammavariate(1, 2), r.gammavariate(3, 2), r.gammavariate(0.05, 3), r.gammavariate(200, 0.5), r.gammavariate(1.0000001, 1))
    print("beta", r.betavariate(2, 3), r.betavariate(0.5, 0.5), r.betavariate(10, 1), r.paretovariate(1), r.paretovariate(9), r.paretovariate(0.25), r.weibullvariate(2, 2), r.weibullvariate(1, 0.5), r.weibullvariate(3, 1))
    print("binom", r.binomialvariate(), r.binomialvariate(1, 0.3), r.binomialvariate(10, 0.5), r.binomialvariate(100, 0.05), r.binomialvariate(100, 0.75), r.binomialvariate(1000, 0.3), r.binomialvariate(100000, 0.5), r.binomialvariate(20, 0.999), r.binomialvariate(5, 0.0), r.binomialvariate(5, 1.0), r.binomialvariate(0, 0.5))
    print("bytes", list(r.randbytes(0)), list(r.randbytes(1)), list(r.randbytes(3)), list(r.randbytes(4)), list(r.randbytes(9)))
    st = r.getstate()
    a = [r.random(), r.gauss(), r.random()]
    r.setstate(st)
    b = [r.random(), r.gauss(), r.random()]
    print("state", st[0], len(st[1]), st[1][624], sum(st[1]) % 1000003, st[2], a == b, a)

for s in [0, 1, -1, 2, 42, 12345, -12345, 4294967295, 4294967296, -4294967296, 9223372036854775807, -9223372036854775807 - 1, 123456789012345678]:
    print("== seed", s)
    show(random.Random(s))
for f in [0.5, -1.5, 3.0, -0.0, 1e300, 1e-310, 2.5e-5, 12345.678, float("inf"), float("-inf")]:
    print("== seed", f)
    show(random.Random(f))
for t in [True, False]:
    print("== seed", t)
    show(random.Random(t))
for u in ["", "a", "hello", "سلام عليكم", "x" * 200]:
    print("== seed", repr(u))
    show(random.Random(u))
for i, bs in enumerate([b"", b"\x00", b"\x00\x00\x01", b"abc", bytes(range(256))]):
    print("== seed bytes", i)
    show(random.Random(bs))
for v in [1, 2]:
    for u in ["", "a", "hello", "سلام"]:
        r = random.Random()
        r.seed(u, version=v)
        print("version", v, repr(u), r.random(), r.getrandbits(30))
    for bs in [b"", b"abc", b"\xff\x00"]:
        r = random.Random()
        r.seed(bs, version=v)
        print("version", v, len(bs), r.random(), r.getrandbits(30))
r = random.Random(7)
r.gauss()
st = r.getstate()
print("gauss_next kept", st[2], r.gauss() == st[2])
random.seed(2024)
print("module", random.random(), random.randint(1, 100), random.choice([5, 6, 7]), random.gauss(), random.sample(list(range(50)), 4), random.choices("abc", k=4), random.uniform(1, 2), random.randrange(10, 20), random.getrandbits(17), list(random.randbytes(5)), random.binomialvariate(30, 0.4))
xs = list(range(10))
random.shuffle(xs)
print(xs, random.expovariate(2), random.betavariate(1, 2), random.triangular(1, 3), random.vonmisesvariate(1, 2), random.paretovariate(2), random.weibullvariate(1, 2), random.lognormvariate(0, 1), random.normalvariate(), random.gammavariate(2, 2))
st = random.getstate()
x = random.random()
random.setstate(st)
print(x == random.random())

def steps(r, d, n: int) -> str:
    out: list[str] = []
    pool = list(range(40))
    for _ in range(n):
        op = d.randrange(30)
        if op == 0: out.append(str(r.random()))
        elif op == 1: out.append(str(r.getrandbits(d.randint(0, 63))))
        elif op == 2: out.append(str(r.randint(-d.getrandbits(40), d.getrandbits(40))))
        elif op == 3: out.append(str(r.randrange(1, 2 + d.getrandbits(d.randint(1, 62)))))
        elif op == 4:
            st = d.choice([-7, -3, 2, 5, 11])
            out.append(str(r.randrange(-50, 50, st) if st > 0 else r.randrange(50, -50, st)))
        elif op == 5: out.append(str(r.choice(pool)))
        elif op == 6:
            r.shuffle(pool)
            out.append(str(pool[:5]))
        elif op == 7: out.append(str(r.sample(pool, d.randint(0, 40))))
        elif op == 8: out.append(str(r.sample(range(d.randint(30, 100000)), d.randint(0, 30))))
        elif op == 9: out.append(str(r.choices(pool, k=d.randint(0, 5))))
        elif op == 10: out.append(str(r.choices(pool[:4], weights=[d.random(), d.random(), 0.5, d.randint(0, 3)], k=3)))
        elif op == 11: out.append(str(r.uniform(d.random() * 10, d.random() * -10)))
        elif op == 12: out.append(str(r.triangular(0.0, d.random() * 5, d.random())))
        elif op == 13: out.append(str(r.gauss(d.random(), d.random())))
        elif op == 14: out.append(str(r.normalvariate(d.random() * 3, 1 + d.random())))
        elif op == 15: out.append(str(r.lognormvariate(d.random(), d.random())))
        elif op == 16: out.append(str(r.expovariate(0.1 + d.random())))
        elif op == 17: out.append(str(r.vonmisesvariate(d.random() * 7, d.random() * 20)))
        elif op == 18: out.append(str(r.gammavariate(0.01 + d.random() * 3, 1 + d.random())))
        elif op == 19: out.append(str(r.betavariate(0.1 + d.random() * 3, 0.1 + d.random() * 3)))
        elif op == 20: out.append(str(r.paretovariate(0.5 + d.random() * 5)))
        elif op == 21: out.append(str(r.weibullvariate(1 + d.random(), 0.3 + d.random() * 3)))
        elif op == 22: out.append(str(r.binomialvariate(d.randint(0, 3000), d.random())))
        elif op == 23: out.append(str(list(r.randbytes(d.randint(0, 11)))))
        elif op == 24: out.append(str(r.gammavariate(1.0, 2.0)))
        elif op == 25:
            st = r.getstate()
            x = r.random()
            r.setstate(st)
            out.append(str(x == r.random()))
        elif op == 26: out.append(str(r.sample(pool, 5, counts=[d.randint(0, 3) for _ in range(40)])))
        elif op == 27: out.append(str(r.choices(pool[:3], cum_weights=[1, 1 + d.randint(0, 4), 9], k=2)))
        elif op == 28: out.append(str(r.binomialvariate(d.randint(1, 50), d.random() / 10)))
        else: out.append(str(r.randrange(d.randint(1, 1000))))
    return " ".join(out)

N = 120
for s in range(N):
    print("i", s, steps(random.Random(s * 7919 - 1000), random.Random(-s - 1), 40))
for s in range(N // 3):
    print("f", s, steps(random.Random(s / 7.0 - 3.5), random.Random(s + 10 ** 6), 20))
    print("s", s, steps(random.Random(f"seed {s}"), random.Random(s + 2 * 10 ** 6), 20))
    print("b", s, steps(random.Random(bytes([s % 256, 0, s // 256])), random.Random(s + 3 * 10 ** 6), 20))
    print("w", s, steps(random.Random(s * 1000003 * 1000003 * 1000 + 17), random.Random(s + 4 * 10 ** 6), 20))
