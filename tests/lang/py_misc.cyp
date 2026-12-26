# primes, matrices, strings, nested functions
def sieve(n):
    flags = [True] * (n + 1)
    flags[0] = flags[1] = False
    i = 2
    while i * i <= n:
        if flags[i]:
            for j in range(i * i, n + 1, i):
                flags[j] = False
        i += 1
    return [i for i, f in enumerate(flags) if f]
print(sieve(50))
def matmul(a, b):
    n, m, p = len(a), len(b), len(b[0])
    out = [[0.0] * p for _ in range(n)]
    for i in range(n):
        for j in range(p):
            s = 0.0
            for k in range(m):
                s += a[i][k] * b[k][j]
            out[i][j] = s
    return out
print(matmul([[1.0, 2.0], [3.0, 4.0]], [[5.0, 6.0], [7.0, 8.0]]))
def wc(text):
    d = {}
    for w in text.lower().split():
        w = w.strip(".,!")
        d[w] = d.get(w, 0) + 1
    return sorted(d.items(), key=lambda kv: (-kv[1], kv[0]))
print(wc("The cat and the dog. The end, and THE cat!"))
def quicksort(xs):
    if len(xs) <= 1: return xs
    p = xs[len(xs) // 2]
    return quicksort([x for x in xs if x < p]) + [x for x in xs if x == p] + quicksort([x for x in xs if x > p])
print(quicksort([3, 6, 1, 8, 2, 9, 2]), quicksort(["b", "a", "c"]))
def perms(xs):
    if len(xs) == 0:
        yield []
        return
    for i in range(len(xs)):
        for rest in perms(xs[:i] + xs[i + 1:]):
            yield [xs[i]] + rest
print([p for p in perms([1, 2, 3])], len(list(perms([1, 2, 3, 4]))))
def hanoi(n, a, b, c):
    if n == 0: return 0
    return hanoi(n - 1, a, c, b) + 1 + hanoi(n - 1, c, b, a)
print(hanoi(10, "a", "b", "c"))
def gcd(a, b):
    while b:
        a, b = b, a % b
    return a
print(gcd(48, 18), [gcd(i, 12) for i in range(1, 6)])
total = 0
for x in [1, 2, 3]:
    total += x * 0.5
print(total)
best = None
for x in [3, 9, 2]:
    if best is None or x > best:
        best = x
print(best)
memo = {}
def fibm(n):
    if n in memo: return memo[n]
    r = n if n < 2 else fibm(n - 1) + fibm(n - 2)
    memo[n] = r
    return r
print(fibm(80))
xs = list(range(10))
print(xs[2:8:2], xs[-3:], xs[:-7], xs[::3], xs[8:2:-2])
xs[1:3] = [100, 200, 300]
print(xs)
del xs[0], xs[-1]
print(xs)
del xs[1:4]
print(xs, 5 in xs)
a = [1, 2, 3]
b = a
b.append(4)
c = a[:]
c.append(5)
print(a, b, c, a is b, a is c)
print({1, 2, 3} & {2, 3, 4}, {1, 2} | {5}, {1, 2, 3} - {2}, {1, 2} ^ {2, 3})
adders = []
for i in range(3):
    adders.append(lambda x, i=i: x + i)
print([f(10) for f in adders])
print(sorted([(2, "b"), (1, "z"), (2, "a")]), max([(1, 2), (1, 3)]))
print("abc" * 2, "-" * 10, "a" + "b" + "c" + str(1), "x" in "xyz")
s = ""
for i in range(5):
    s += str(i)
print(s, s.count("1"), "one two".partition(" "), "a-b-c".rsplit("-", 1))
print(f"{'nested ' + 'quotes'} {[1,2][0]} { {'a': 1}['a'] }", f"{12.5:8.3f}|{-7:+d}|{7:+d}|{1e10:g}|{123:x}|{'c':^5}|{'z':*^7}")
w = 10
print(f"{3.14159:{w}.{2}f}|{'ab':>{w}}|")
print(1_000_000, 0x1F, 0b11, 1e3, .5)
def f(a, b=2, *rest):
    return a + b + sum(rest)
print(f(1), f(1, 1), f(1, 1, 1, 1), f(b=5, a=1))
i = 0
while i < 3:
    i += 1
    if i == 2: continue
    print(i, end=",")
else:
    print("end")
print([[j for j in range(i)] for i in range(4)], [x + y for x in "ab" for y in "cd"])
print(round(0.5), round(1.5), round(-2.5), round(2.675, 2), int(-3.7), 7 // -2, -7 % 3, 2 ** -1)
print(any(c.isdigit() for c in "ab1"), "Hello".swapcase(), "hello world".capitalize(), "A".isupper())
print("a\tb\\n", r"a\tb", 'single "double"', "it's")
