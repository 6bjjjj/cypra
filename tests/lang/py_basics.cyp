# Runs identically under Python 3 (compared automatically).
def fact(n):
    return 1 if n <= 1 else n * fact(n - 1)
print(fact(20))
total = 0
for i in range(10):
    if i % 2 == 0: continue
    if i > 7: break
    total += i
print(total)
print(7 // 2, -7 // 2, 7 % 3, -7 % 3, 7 % -3, 2 ** 10, 7 / 2)
print(1.5 + 2, 3 * 0.5, 10.0 // 3, -7.5 % 2)
a, b = 1, 2
a, b = b, a
print(a, b)
s = "hello world"
print(s.upper(), s.title(), len(s), s[0], s[-1], s[2:5], s[::-1])
print("lo" in s, "x" not in s, s.find("o"), s.replace("l", "L"), s.split())
print(f"{3.14159:.2f} {42:05d} {'hi':>6} {'hi':<6}| {1234567:,} {255:#x} {0.5:.0%}")
name = "Cypra"
print(f"{name!r} {name=} {len(name) + 1}")
xs = [5, 3, 8, 1]
xs.sort()
print(xs, xs[::-1], xs[1:3], max(xs), min(xs), sum(xs))
xs.insert(1, 99)
xs.remove(8)
print(xs, xs.index(99), xs.count(1), xs.pop(), xs.pop(0), xs)
ys = [x * x for x in range(6) if x % 2]
print(ys, [(i, c) for i, c in enumerate("abc")])
d = {"a": 1, "b": 2}
d["c"] = 3
d["a"] += 10
print(d, len(d), "a" in d, d.get("z", 0), list(d.keys()), list(d.values()))
for k, v in d.items():
    print(k, v, end=";")
print()
del d["b"]
print(d, d.pop("a"), d)
st = {3, 1, 3}
st.add(7)
print(len(st), 3 in st, 4 in st)
m = {i: i * i for i in range(4)}
print(m)
t = (1, "two", 3.0)
print(t, t[1], len(t))
x, y, z = t
print(x, y, z)
n = 0
while True:
    n += 1
    if n == 5: break
else:
    print("never")
print(n)
for i in range(3):
    pass
else:
    print("done")
print([1, 2] + [3], [0] * 3, [1, 2] == [1, 2], (1, 2) < (1, 3), "a" < "b")
print(1 < 2 < 3, 1 < 3 < 2, not True, True and False, True or False)
print(int("42") + 1, float("2.5"), str(12) + "!", int(3.9), round(2.5), round(3.14159, 2))
print(abs(-5), abs(-2.5), divmod(17, 5), pow(2, 5), pow(3, 4, 5))
print(any([0, 0, 1]), all([1, 1, 0]), any(x > 3 for x in xs), sum(x for x in range(5)))
print(ord("a"), chr(98), hex(255), bin(5), oct(8))
print(list(zip([1, 2, 3], ["a", "b", "c"])), list(map(str, [1, 2])), list(filter(lambda v: v > 1, [1, 2, 3])))
print(sorted(["pear", "fig", "apple"], key=len), sorted([3, 1, 2], reverse=True))
print(" x ".strip() + "|", "a,b,c".split(","), "-".join(["x", "y"]), "abc".startswith("ab"), "7".zfill(3))
print(list(reversed([1, 2, 3])), min(3, 1, 2), max("abc", "abd"))
print(1e100, 1e16, 123456789.0, 0.1 + 0.2, 1 / 3, 5e-324, float("inf"), -0.0)
print(True, None, [True, None], ["a'b", 'c"d', "e\n"])
i = 10
i -= 3; i *= 2; i //= 3
print(i, i << 2, i >> 1, 6 & 3, 6 | 3, 6 ^ 3, ~6)
print("مرحبا"[0], len("مرحبا"), "مرحبا"[::-1], [c for c in "بر"])
