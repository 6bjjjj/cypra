import random
import sys
from random import Random, SystemRandom
from bigint import BigInt, big

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

# The expected values come from CPython 3.12 (build/fix/lab_random/t/ref/table.py there runs the same calls). Long sequences are
# compared through one number: a polynomial hash of their printed values, which Cypra prints as Python does.
def digest(texts: list[str]) -> int:
    h = 0
    for t in texts:
        for c in t.encode(): h = (h * 251 + c) % 36028797018963913
        h = (h * 251 + 10) % 36028797018963913
    return h

def group(name: str, r) -> list[str]:
    out: list[str] = []
    if name == "random": out = [repr(r.random()) for _ in range(20)]
    elif name == "getrandbits": out = [repr(r.getrandbits(k)) for k in range(64)]
    elif name == "randrange": out = [repr(x) for x in [r.randrange(10), r.randrange(-5, 5), r.randrange(0, 100, 7), r.randrange(50, -50, -3), r.randrange(1 << 40), r.randrange(-9223372036854775807 - 1, 9223372036854775807), r.randrange(1)]]
    elif name == "randint": out = [repr(x) for x in [r.randint(1, 6), r.randint(-100, 100), r.randint(0, 1 << 33), r.randint(-9223372036854775807 - 1, 9223372036854775807), r.randint(7, 7)]]
    elif name == "choice": out = [repr(r.choice([1, 2, 3])), repr(r.choice("abcdefgh")), repr(r.choice((0.5, 1.5))), repr(r.choice(list(range(100000))))]
    elif name == "shuffle":
        xs = list(range(30))
        r.shuffle(xs)
        ys = ["a", "b", "c"]
        r.shuffle(ys)
        out = [repr(xs), repr(ys)]
    elif name == "sample": out = [repr(r.sample(list(range(20)), 5)), repr(r.sample(range(100000), 8)), repr(r.sample("abcdef", 6)), repr(r.sample(range(500), 200)[:9]), repr(r.sample(["x", "y"], 4, counts=[2, 3]))]
    elif name == "choices": out = [repr(r.choices([1, 2, 3], k=4)), repr(r.choices("ab", [1, 3], k=4)), repr(r.choices([5, 6, 7], cum_weights=[0.5, 0.75, 2.0], k=4))]
    elif name == "uniform": out = [repr(x) for x in [r.uniform(1, 2), r.uniform(-3.5, 10), r.triangular(), r.triangular(0, 10, 9), r.triangular(4, 1)]]
    elif name == "gauss": out = [repr(r.gauss()) for _ in range(5)] + [repr(r.gauss(10, 0.5))]
    elif name == "normal": out = [repr(x) for x in [r.normalvariate(), r.normalvariate(5, 2), r.lognormvariate(0, 1), r.lognormvariate(-1, 0.5)]]
    elif name == "expo": out = [repr(x) for x in [r.expovariate(), r.expovariate(4), r.vonmisesvariate(0, 0), r.vonmisesvariate(3, 1), r.vonmisesvariate(1, 50)]]
    elif name == "gamma": out = [repr(x) for x in [r.gammavariate(0.3, 1), r.gammavariate(1, 3), r.gammavariate(2.5, 1), r.gammavariate(80, 0.1), r.betavariate(0.5, 2), r.betavariate(3, 3)]]
    elif name == "pareto": out = [repr(x) for x in [r.paretovariate(1), r.paretovariate(3.5), r.weibullvariate(1, 1), r.weibullvariate(2, 0.5)]]
    elif name == "binomial": out = [repr(x) for x in [r.binomialvariate(), r.binomialvariate(20, 0.2), r.binomialvariate(500, 0.4), r.binomialvariate(1000, 0.97), r.binomialvariate(40, 0.01)]]
    elif name == "bytes": out = [repr(list(r.randbytes(n))) for n in range(9)]
    return out

# Each group of calls for 200 seeds
EXPECTED = {"random": 21432332863252480, "getrandbits": 19937160156152193, "randrange": 1690086918664458, "randint": 19244358082609702,
            "choice": 18672087034007415, "shuffle": 7150043465589123, "sample": 17499377345447895, "choices": 27161938954981259,
            "uniform": 866233256421903, "gauss": 16975147199236488, "normal": 12149501457588126, "expo": 14079473349889731,
            "gamma": 21675146101655283, "pareto": 22428053401221709, "binomial": 5028481498505963, "bytes": 19104497965832775}
# log, sin and exp of the C library differ in the last digit between the systems, for Python as well: its results on Linux
if sys.platform != "win32": EXPECTED.update({"gauss": 15897198756144139, "normal": 11784155052274167, "expo": 4730827255964611, "gamma": 23697590668252150})
test "every function, as in Python":
    for name, want in EXPECTED.items():
        got = digest([t for s in range(200) for t in group(name, Random(s * 104729 - 3000))])
        assert got == want, f"{name}: {got}"

def first(r: Random) -> (float, int): return (r.random(), r.getrandbits(32))
test "seeds of every kind":
    assert first(Random(0)) == (0.8444218515250481, 3255389356) and first(Random(1)) == (0.13436424411240122, 3639700191)
    assert first(Random(-1)) == first(Random(1)) and first(Random(42)) == (0.6394267984578837, 107420369)
    assert first(Random(1 << 32)) == (0.11299430095636409, 1794561286) and first(Random(9223372036854775807)) == (0.3166448820870279, 2711238091)
    assert first(Random(-9223372036854775807 - 1)) == (0.5534639983914199, 4039908392)
    assert first(Random(0.5)) == (0.2794930785867423, 3398449556) and first(Random(-1.5)) == (0.7101153317194698, 3396863)
    assert first(Random(-0.0)) == first(Random(0)) and first(Random(1e300)) == (0.2614143642581235, 291042395)
    assert first(Random(5e-324)) == (0.4787190331584651, 1780193951) and first(Random(float("inf"))) == (0.19236379321481523, 1231978967)
    assert first(Random("")) == (0.9602256525641875, 2557274880) and first(Random(b"")) == first(Random(""))
    assert first(Random("hello")) == (0.3537754404730722, 2848416207) and first(Random("سلام")) == (0.12224289029997748, 2426780626)
    assert first(Random(b"\x00\x01")) == (0.29193984183030475, 888776401)
    assert first(Random(big(2) ** 100)) == (0.7586581712996778, 969030735) and first(Random(-big(3) ** 50)) == (0.2628606236211465, 2943050169)
    assert first(Random(big(42))) == first(Random(42)) and first(Random(True)) == first(Random(1)) and first(Random(3.0)) == first(Random(3))
    top: u64 = 18446744073709551615
    small: u8 = 200
    assert Random(top).random() == 0.021825695401270107 and first(Random(small)) == first(Random(200))
    r = Random()
    r.seed("hello", version=1)
    assert first(r) == (0.8180391270568783, 2128132366)
    r.seed(b"abc", version=1)
    assert first(r) == (0.09639374978773074, 2454060804)
    r.seed("", version=1)
    assert first(r) == first(Random(0))
    assert Random().random() != Random().random() and Random(None).getrandbits(32) != Random(None).getrandbits(32)

test "thousands of seeds and long sequences":
    assert digest([repr(Random(s).random()) for s in range(3000)]) == 4555334533372887
    assert digest([repr(Random(-s).getrandbits(32)) for s in range(3000)]) == 8205335738824557
    assert digest([repr(Random(s / 3.0).random()) for s in range(1000)]) == 13736316776890887
    assert digest([repr(Random(f"s{s}").random()) for s in range(1000)]) == 33046523400768568
    r = Random(12345)
    assert digest([repr(r.random()) for _ in range(100000)]) == 9157948420931491
    assert digest([repr(r.getrandbits(32)) for _ in range(100000)]) == 29748296167680890

test "big integers":
    r = Random(big(2) ** 64)
    assert r.random() == 0.9776462743838505 and r.getrandbits(20) == 389137
    assert r.randrange(big(10) ** 30) == big("791059198252491999177528385010") and r.randint(-(big(2) ** 70), big(2) ** 70) == big("881964017878040501348")
    assert r.randrange(5, big(10) ** 25, 3) == big("364227495511640270861786") and r.randrange(0, big(2) ** 64) == big("4526630042169092455")
    # getrandbits(8 * n) of Python, as a BigInt
    assert BigInt.from_bytes(Random(7).randbytes(16), "little") == big("134351473349708985578604307872871789624")

test "getstate and setstate":
    r = Random(99)
    r.gauss()
    s = r.getstate()
    assert s[0] == 3 and len(s[1]) == 625 and s[1][624] == 4 and s[2] == r.gauss_next
    a = [r.random(), r.gauss(), r.gauss(), r.random()]
    r.setstate(s)
    assert [r.random(), r.gauss(), r.gauss(), r.random()] == a
    old = (2, [x - 4294967296 if x >= 2147483648 else x for x in s[1]], s[2])        # version 2 kept negative numbers
    r.setstate(old)
    assert r.getstate() == s
    assert err(lambda: r.setstate((4, s[1], None))) == "ValueError: state with version 4 passed to Random.setstate() of version 3"
    assert err(lambda: r.setstate((3, s[1][:624], None))) == "ValueError: state vector is the wrong size"
    bad = s[1][:]
    bad[624] = 625
    assert err(lambda: r.setstate((3, bad, None))) == "ValueError: invalid state"
    bad[624] = 0
    bad[0] = -1
    assert err(lambda: r.setstate((3, bad, None))).startswith("OverflowError")
    random.seed(8)
    s = random.getstate()
    x = random.random()
    random.setstate(s)
    assert random.random() == x

test "edge cases and messages of Python":
    r = Random(1)
    empty: list[int] = []
    assert err(lambda: r.randint(2, 1)) == "ValueError: empty range in randrange(2, 2)" and err(lambda: r.randrange(0)) == "ValueError: empty range for randrange()"
    assert err(lambda: r.randrange(3, 3)) == "ValueError: empty range in randrange(3, 3)" and err(lambda: r.randrange(1, 5, 0)) == "ValueError: zero step for randrange()"
    assert err(lambda: r.randrange(5, 1, 2)) == "ValueError: empty range in randrange(5, 1, 2)" and err(lambda: r.randrange(5, step=2)) == "TypeError: Missing a non-None stop argument"
    assert err(lambda: r.getrandbits(-1)) == "ValueError: number of bits must be non-negative" and r.getrandbits(0) == 0 and r.randbytes(0) == []
    assert err(lambda: r.choice(empty)) == "IndexError: Cannot choose from an empty sequence" and err(lambda: r.sample([1, 2], 3)) == "ValueError: Sample larger than population or is negative"
    assert err(lambda: r.sample({1, 2}, 1)).startswith("TypeError: Population must be a sequence") and err(lambda: r.sample([1, 2], 1, counts=[1])) == "ValueError: The number of counts does not match the population"
    assert err(lambda: r.sample([1, 2], 1, counts=[1.5, 2.0])) == "TypeError: Counts must be integers" and err(lambda: r.sample([1, 2], 1, counts=[1, -2])) == "ValueError: Counts must be non-negative"
    assert err(lambda: r.choices([1, 2], weights=[1])) == "ValueError: The number of weights does not match the population" and err(lambda: r.choices([1], weights=[0])) == "ValueError: Total of weights must be greater than zero"
    assert err(lambda: r.choices([1, 2], [1, 2], cum_weights=[1, 2])) == "TypeError: Cannot specify both weights and cumulative weights" and err(lambda: r.choices([1], [float("inf")])) == "ValueError: Total of weights must be finite"
    assert err(lambda: r.gammavariate(0, 1)) == "ValueError: gammavariate: alpha and beta must be > 0.0" and err(lambda: r.expovariate(0)) == "ZeroDivisionError: float division by zero"
    assert err(lambda: r.binomialvariate(-1)) == "ValueError: n must be non-negative" and err(lambda: r.binomialvariate(5, 1.5)) == "ValueError: p must be in the range 0.0 <= p <= 1.0"
    assert r.binomialvariate(7, 0.0) == 0 and r.binomialvariate(7, 1.0) == 7 and r.triangular(2, 2, 2) == 2.0 and r.sample(empty, 0) == [] and r.choices([1], k=0) == []
    # sample switches from a copy of the population to a set of positions where Python does
    assert Random(3).sample(range(22), 2) == Random(3).sample(list(range(22)), 2) and Random(3).sample(range(1000), 6) == [243, 606, 557, 133, 378, 937]
    # a width of 2**64 takes 65 bits, as in Python
    assert Random(5).randint(-9223372036854775807 - 1, 9223372036854775807) == 6278314744523580143

test "getrandbits of 64 bits and more":
    r = Random(0)
    seen = 0
    for _ in range(100):
        s = r.getstate()
        try: x = r.getrandbits(64)
        except OverflowError:
            r.setstate(s)
            assert r.next_u64() >= 0x8000000000000000
            seen += 1
            continue
        r.setstate(s)
        assert u64(x) == r.next_u64()
    assert 30 < seen < 70
    assert err(lambda: Random(1).getrandbits(100)).startswith("OverflowError: getrandbits(100)")

test "integers stay in range and are uniform":
    r = Random(1)
    assert sorted({r.randint(-2, 3) for _ in range(500)}) == [-2, -1, 0, 1, 2, 3] and sorted({r.randrange(10, 0, -3) for _ in range(300)}) == [1, 4, 7, 10]
    counts = [0] * 3
    for _ in range(300000): counts[r.randrange(3 << 30) >> 30] += 1
    assert all(abs(c - 100000) < 1500 for c in counts)
    counts = [0] * 3
    for _ in range(300000): counts[r.randrange(3 << 60) >> 60] += 1
    assert all(abs(c - 100000) < 1500 for c in counts)
    dice = [0] * 7
    for _ in range(600000): dice[r.randint(1, 6)] += 1
    assert sum((c - 100000.0) ** 2 / 100000.0 for c in dice[1:]) < 25.0        # chi-square, 5 degrees of freedom

def moments(f, n: int) -> (float, float):
    xs = [f() for _ in range(n)]
    m = sum(xs) / n
    return (m, sum((x - m) ** 2 for x in xs) / n)
def close(got: (float, float), mean: float, var: float) -> bool: return abs(got[0] - mean) < 0.02 * max(1.0, abs(mean)) and abs(got[1] - var) < 0.05 * max(var, 0.2)
test "distributions have the right mean and variance":
    r = Random(11)
    n = 100000
    assert close(moments(lambda: r.random(), n), 0.5, 1 / 12) and close(moments(lambda: r.gauss(5, 2), n), 5.0, 4.0) and close(moments(lambda: r.normalvariate(), n), 0.0, 1.0)
    assert close(moments(lambda: r.expovariate(0.5), n), 2.0, 4.0) and close(moments(lambda: r.triangular(0, 1, 0.25), n), 1.25 / 3, 0.8125 / 18)
    assert close(moments(lambda: r.gammavariate(3, 2), n), 6.0, 12.0) and close(moments(lambda: r.gammavariate(0.5, 1), n), 0.5, 0.5) and close(moments(lambda: r.betavariate(2, 3), n), 0.4, 0.04)
    assert close(moments(lambda: float(r.binomialvariate(100, 0.3)), n), 30.0, 21.0) and close(moments(lambda: float(r.binomialvariate(20, 0.1)), n), 2.0, 1.8)

test "module functions share one generator":
    random.seed(2024)
    a = (random.random(), random.randint(1, 100), random.choice([5, 6, 7]), random.gauss(), random.sample(list(range(50)), 4), random.choices("abc", k=4))
    assert a == (0.47009071843107064, 94, 7, -0.692348196592777, [26, 48, 45, 16], ["b", "b", "c", "b"])
    r = Random(2024)
    assert a == (r.random(), r.randint(1, 100), r.choice([5, 6, 7]), r.gauss(), r.sample(list(range(50)), 4), r.choices("abc", k=4))
    random.seed()
    xs = [1, 2, 3]
    random.shuffle(xs)
    assert sorted(xs) == [1, 2, 3] and random.random() != random.random()

test "SystemRandom":
    s = SystemRandom()
    s.seed(5)
    xs = [s.random() for _ in range(1000)]
    assert all(0.0 <= x < 1.0 for x in xs) and len(set(xs)) == 1000 and 0 <= s.randint(1, 6) - 1 < 6 and len(s.randbytes(5)) == 5
    ys = list(range(10))
    s.shuffle(ys)
    assert sorted(ys) == list(range(10)) and 0 <= s.getrandbits(7) < 128 and isinstance(s, Random)
    assert err(lambda: s.getstate()) == "NotImplementedError: System entropy source does not have state."

# The module's generator is refused in parallel loops and spawned tasks (tests/reject/random_*.cyp); a generator per task gives
# results that do not depend on the number of threads.
def draw(seed: int) -> float: return Random(seed).random()
test "a generator per task":
    ts = [spawn draw(i) for i in range(4)]
    assert [t.join() for t in ts] == [Random(i).random() for i in range(4)]
    xs = [0.0] * 8
    parallel for i in range(8):
        xs[i] = Random(1000 + i).gauss()
    assert xs == [Random(1000 + i).gauss() for i in range(8)]
