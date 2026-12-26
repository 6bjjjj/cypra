# d[k] = d.get(k, x) + y, also in two statements with the sum in a variable: the same tables, the same order of the keys and the same sums as with two look-ups
import random

def one(keys: list[int]) -> dict[int, int]:
    d: dict[int, int] = {}
    for k in keys: d[k] = d.get(k, 0) + 1
    return d

def two(keys: list[int]) -> (dict[int, int], int):
    d: dict[int, int] = {}
    most = 0
    for k in keys:
        n = d.get(k, 0) + 1
        d[k] = n
        if n > most: most = n
    return d, most

def words(text: list[str], step: int) -> str:
    d: dict[str, int] = {}
    seen = ""
    for w in text:
        n = d.get(w, 0) + step
        d[w] = n
        if n == step: seen += w[:1]
        step = step % 5 + 1
    return f"{seen}{list(d.items())}"

def others(keys: list[int]) -> str:                # sums that must not take the short way, or only half of it
    a: dict[int, int] = {}
    b: dict[int, int] = {}
    c: dict[int, int] = {}
    e: dict[int, float] = {}
    n = 0
    for k in keys:
        a[k] = a.get(k, 0) + len(a)                # the size before the key comes in
        n = b.get(k, 0) + n % 7                    # its own last value
        b[k] = n
        m = c.get(k, 5) + 3
        c[k + 1] = m                               # another key
        k = c.get(k, 1) + 2
        c[k] = k
        f = e.get(k, 0.5) + 0.25
        e[k] = f
    return f"{a} {b} {c} {e} {n}"

def shared(keys: list[int]) -> int:                # two names for one table, and tables in one another
    d: dict[int, int] = {}
    same = d
    total = 0
    for k in keys:
        n = d.get(k, 0) + 1
        same[k] = n
        n = same.get(k, 0) + 1
        d[k] = n
        total += d[k] * n
        if len(d) > 40: d.clear()
        if k % 5 == 0 and k in d: del same[k]
    return total + len(d)

random.seed(5)
for n in (0, 1, 7, 8, 9, 40, 3000):
    keys = [random.randrange(-n, n + 1) * (1 if i % 3 else 1 << 40) for i in range(n)]
    x, (y, most) = one(keys), two(keys)
    print(n, x == y, list(x.items())[:9], len(y), most, sum(x.values()), list(x) == list(y))
    print(shared(keys), others(keys[:60]))
text = "the cat and the dog and the bird saw the cat in the garden that nobody of them had ever seen before the long winter".split()
print(words(text, 1), words(text * 3, 4), words([w * 9 for w in text], 2))
up = {True: 3}
flag = 5 > 4
z = up.get(flag, 0) + 1
up[flag] = z
z = up.get(not flag, 0) + 1
up[not flag] = z
print(up, z)
