# A range that is only gone over needs no list. What else happens to such a variable has to work as before.
def sums(n: int) -> tuple[int, int]:
    r = range(n)
    s = t = 0
    for i in r: s += i
    for i in r:
        for j in r:
            if j > 3: break
            t += i * j
        else: t += 100
    return s, t + len(r)
def steps(a: int, b: int) -> list[int]:
    r, q = range(a, b, 3), range(b)
    out = [len(r), len(q)]
    for k, i in enumerate(r): out.append(k * i)
    for i, j in zip(q, r): out.append(i - j)
    return out + [i * i for i in r if i % 2]
def changed(n: int) -> list[int]:                    # used in another way: a list after all
    a = list(range(n))
    a.append(7)
    b = range(n)
    c = b
    d = range(n)
    s = d[1] if n > 1 else -1
    e = range(3)
    if n > 2: e = range(n, n + 2)
    return a + [i for i in b] + [i for i in c] + [s] + [i for i in e] + [i for i in reversed(d)]
def ends_change(n: int) -> list[int]:                # the ends are those of the moment when the range was made
    out: list[int] = []
    r = range(n, 2 * n)
    n = 1000
    for i in r:
        n += i
        out.append(i + n)
    for x in range(3):
        q = range(x, x * 2 + 1)
        x = 50
        for i in q: out.append(i)
        for i in q:
            i += 5
            out.append(i)
    return out
def later(n: int) -> int:
    r = range(n)
    def inner() -> int: return sum(r)
    return inner() + sum([i for i in r])
def numbers(n: int):
    r = range(n)
    for i in r:
        yield i
        for j in r: yield i * j
nums = range(40)
total = 0
for k in nums: total = total + k
for n in (0, 1, 2, 5, 40): print(n, sums(n), steps(n - 3, n + 9), changed(n), ends_change(n), later(n), list(numbers(n))[:20])
print(total, len(nums))
