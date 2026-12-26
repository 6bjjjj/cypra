# Sorting by texts and by keys of several parts: long and short texts, a common start, equal keys (the order stays), reverse, numbers of all signs
import random

def check(rows, key, reverse=False):
    got = sorted(rows, key=key, reverse=reverse)
    for a, b in zip(got, got[1:]):
        x, y = key(a), key(b)
        if x == y:
            assert a[-1] < b[-1], (a, b)
        elif reverse:
            assert x > y, (a, b)
        else:
            assert x < y, (a, b)
    return got

def total(rows):
    h = 7
    for r in rows: h = (h * 31 + r[-1]) % 1000000007
    return h

def words(n, letters, low, high, start=""):
    return [start + "".join(random.choice(letters) for _ in range(random.randint(low, high))) for _ in range(n)]

random.seed(5)
for n in (2, 63, 64, 65, 200, 3000):
    for name, texts in [("short", words(n, "abc", 0, 6)), ("long", words(n, "ab", 10, 24)), ("start", words(n, "xyz", 0, 30, "https://example.org/a/")), ("two", words(n, "ab", 0, 2)),
                        ("other", words(n, "aé語😀\0", 0, 7)), ("same", ["the same text, and a long one"] * n), ("digits", [f"emp{random.randrange(1000000):06d}" for _ in range(n)])]:
        rows = [(t, random.randint(-3, 3), random.uniform(-2, 2), i) for i, t in enumerate(texts)]
        s = sorted(texts)
        assert all(a <= b for a, b in zip(s, s[1:])) and len(s) == n
        d = sorted(texts, reverse=True)
        assert d == s[::-1]
        out = [total(check(rows, lambda r: r[0])), total(check(rows, lambda r: r[0], True)), total(check(rows, lambda r: (r[0], r[1]))), total(check(rows, lambda r: (r[1], r[0]), True)),
               total(check(rows, lambda r: (r[1], -r[2]))), total(check(rows, lambda r: (r[1], len(r[0])))), total(check(rows, lambda r: (r[0], r[2]), True)), total(check(rows, lambda r: (r[0][:1], (r[1], r[0]))))]
        print(n, name, out)

big = [(random.choice([-1, 1]) * 2 ** random.randrange(62), random.choice([0.0, -0.0, 1e300, -1e300, float("inf"), 5e-324]), i) for i in range(500)]
print(total(check(big, lambda r: (r[0], r[1]))), total(check(big, lambda r: (r[1], r[0]), True)), total(check(big, lambda r: (r[1] > 0, r[0]))))
pairs = [(random.randrange(50), random.randrange(50)) for _ in range(1000)]
print(sorted(pairs)[:5], sorted(pairs, reverse=True)[:5])
pairs.sort()
pairs.sort()
print(pairs[-3:], sorted(pairs, reverse=True) == pairs[::-1])
near = [(f"k{i:05d}", i) for i in range(1000)]
near[10], near[900] = near[900], near[10]
print(sorted(near)[8:12], sorted(near, key=lambda r: (r[0], r[1]), reverse=True)[98:101])
names = {w: i for i, w in enumerate(words(400, "abcdef", 3, 20))}
print([k for k, v in sorted(names.items(), key=lambda kv: (len(kv[0]), kv[0]))][:6], sorted(names)[:3], max(names), min(names))
