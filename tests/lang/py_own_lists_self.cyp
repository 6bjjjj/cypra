# A list that only one function knows, made from itself: added to itself, cut down by its own elements, in recursion and with exceptions halfway
def doubled(n: int):
    a = [n]
    for k in range(9):
        a = a + a
        if k % 3 == 2: a = a[1:]
    b = [n, 1]
    for k in range(9): b = b + b[1:]
    c = [n, 2, 3]
    for k in range(9): c += c[1:]
    d = [n, 4, 5]
    for k in range(9): d.extend(d[:-1])
    print(len(a), sum(a), len(b), sum(b), b[-3:], len(c), sum(c), c[-3:], len(d), sum(d), d[-3:])

def by_itself(n: int):
    a = list(range(n))
    a = a[a.pop() % 3:]
    print(a[:4], len(a))
    a = a + [a.pop(), a.pop(0), len(a)]
    print(a[-4:], len(a))
    a = a[-5:]
    a = a[:-1]
    a = a[100:]
    a = a + [1]
    a = a[-100:100]
    print(a, len(a))

def texts(n: int):
    w = ["w" + str(k) for k in range(n)]
    for k in range(n + 2):
        w = w[1:]
        w = w + ["x" * k]
        if k % 4 == 0: w = w + w[:2]
    print("-".join(w), len(w))

def deep(n: int, path: list[int]) -> int:
    mine = [n, n + 1]
    seen: list[int] = []
    for x in path: seen.append(x + n)
    mine = mine + seen
    if n > 0:
        r = deep(n - 1, mine[-3:])
        mine = mine[1:]
        return r + sum(mine) + sum(seen)
    return sum(mine)

def fails(x: int) -> int:
    if x % 5 == 4: raise ValueError(str(x))
    return x

def filled(n: int):
    # operands that hold lists of their own, whose place in memory is chosen before
    a = [n]
    a = a + [0 for _ in range(100)]
    a = a + [x * 2 for x in a if x > 0] + [7] * 3
    a = a + sorted([k % 5 for k in range(12)], reverse=True)
    for k in range(3):
        row = [k, k + 1, k + 2]
        a = a + [r * n for r in row] + row
        a = a[len([x for x in row if x > 1]):]
    b = [str(n)]
    b = b + [c + "." for c in "xyz"] + [f"{x}" for x in a[-3:]]
    print(a[:5], a[95:], len(a), b)

def halfway(n: int):
    a = [0]
    for k in range(n):
        try:
            a = a + [k, fails(k), k]
            a = a[fails(k + 1) % 2:]
            a = [fails(k + 2), k]
        except ValueError as e:
            a.append(-int(str(e)))
    print(a[:12], len(a))

def numbers(n: int, tag: str):
    held: list[str] = []
    for k in range(n):
        held.append(tag + str(k))
        yield k * len(held[-1])

def across(n: int):
    # one generator that several rounds of the outer loop go on with
    g = numbers(n * 5, "g")
    total = 0
    for r in range(n):
        parts = [str(r + k) for k in range(20)]
        for x in g:
            parts.append(str(x))
            if x % 7 == r % 7: break
        total += len("".join(parts))
    for r in range(n):
        for x in numbers(r, "r" * r): total += x
    print(total)

for n in (1, 3, 8, 40):
    doubled(n); filled(n); texts(n); print(deep(n, [1, 2, 3])); halfway(n); across(n)
for n in (7, 9, 10, 300): by_itself(n)
print(deep(900, []))
