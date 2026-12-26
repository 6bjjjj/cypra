# A second file of hostile programs for cgen/nest.rs in_struct and effects/regions.rs weigh: everything that may change the struct or its lists while a loop reads them
import random, threading
struct Tab:
    a: list[u8]
    b: list[int]
    c: list[list[int]]
    d: list[float]
    n: int
    def swap(self, other: list[u8]): self.a = other
    def longer(self, k: int): self.b = self.b + [k]
    def own(self, n: int) -> int:                        # the method changes itself while it reads
        s = 0
        for i in range(n):
            s += self.b[i % len(self.b)] + int(self.a[i % len(self.a)])
            if i % 7 == 6: self.longer(i)
            if i % 11 == 10: self.swap([u8(i % 256)] * (i % 5 + 1))
        return s
    def __iadd__(self, k: int) -> Tab:
        return Tab(self.a, [k] * 3, self.c, self.d, self.n + k)
    def __enter__(self) -> int:
        self.b = [100, 200, 300]
        return 5
    def __exit__(self, *a): self.b = [9]
def make(n: int) -> Tab:
    return Tab([u8(i * 7 % 256) for i in range(n)], [i * i for i in range(n)], [[i, i + 1, i + 2] for i in range(n)], [i * 0.5 for i in range(n)], n)
def tries(f: fn() -> int) -> str:
    try: return str(f())
    except IndexError as e: return "IndexError " + str(e)
    except ValueError as e: return "ValueError " + str(e)
def aug(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        s += t.b[i % 3]
        if i == 5: t += 7
        s += t.b[i % 3]
    return s
def tuple_target(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        s += t.b[i % 2] * 3
        if i % 4 == 3: t.b, s = [s % 100, 5], s + 1
        s += t.b[i % 2]
    return s
def parts(t: Tab, n: int) -> int:                        # the struct as a whole from a tuple
    s = 0
    for i in range(n):
        s += t.b[i % 2] * 3
        if i % 4 == 3: t, s = make(2 + i % 3), s + 1
        s += t.b[i % 2]
    return s
def aliased(t: Tab, n: int) -> int:                      # the list changes by another name
    ys = t.b
    s = 0
    for i in range(n):
        if i % 3 == 0: ys.append(i)
        elif i % 3 == 1 and len(ys) > 4: ys.pop(0)
        else: ys[len(ys) // 2] = i
        s = (s * 31 + t.b[-1] + t.b[0] + t.b[i % len(t.b)]) % 1000003
    return s
def cleared(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        s += t.b[i]
        if i == 6: t.b.clear()
    return s
def extended(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        t.b += [i, i + 1]
        t.b[1:3] = [i] * 5
        s += t.b[i] + t.b[-1] + len(t.b)
        del t.b[0]
    return s
def sorted_in(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        t.b[i % len(t.b)] = (i * 7919) % 1009
        t.b.sort()
        t.b.reverse()
        s = (s * 3 + t.b[0] + t.b[i % len(t.b)]) % 1000003
    return s
def rows(t: Tab, n: int) -> int:                         # the rows move, the outer list does not
    s = 0
    for i in range(n):
        t.c[i % len(t.c)] = [i, s % 10, 3]
        for j in range(3): s += t.c[(i + j) % len(t.c)][j]
        t.c[(i + 1) % len(t.c)].append(4)
        s += t.c[(i + 1) % len(t.c)][-1]
    return s
def walked(ts: list[Tab], n: int) -> int:                # the struct is the variable of a loop
    s = 0
    for t in ts:
        for i in range(n): s += t.b[i % len(t.b)] + int(t.a[i % len(t.a)])
        for u in (t, make(3), Tab([u8(1)], [2], [], [], 1)):
            for i in range(4): s += u.b[i % len(u.b)] * 2
    return s
def with_in(t: Tab, n: int) -> int:
    s = 0
    for i in range(n):
        s += t.b[0]
        with t as k: s += t.b[i % 3] + k
        s += t.b[0]
    return s
def caught(t: Tab, n: int) -> int:
    def more(k: int): t.b.append(k)
    s = 0
    for i in range(n):
        more(i)
        s += t.b[-1] + t.b[i]
    return s
def rebound(t: Tab, n: int) -> int:                      # an inner function gives the struct another list
    def fresh(k: int):
        nonlocal t
        t = make(k)
    s = 0
    for i in range(n):
        s += t.b[i % 2]
        if i % 5 == 4: fresh(2 + i % 3)
        s += t.b[-1]
    return s
def numbers(t: Tab, n: int):
    for i in range(n):
        yield t.b[i % len(t.b)]
        if i % 3 == 2: t.b.append(i)
def fed(t: Tab, n: int) -> int:                          # a generator with the same list changes it between the rounds
    s = 0
    for x in numbers(t, n): s = (s * 7 + x + t.b[-1] + len(t.b)) % 1000003
    return s
def nextly(t: Tab, n: int) -> int:
    g = numbers(t, n)
    s = 0
    for i in range(n):
        s = (s * 7 + next(g) + t.b[-1]) % 1000003
        s += t.b[i % 3]
    return s
def calls_back(t: Tab, n: int, f: fn(int) -> int) -> int:
    s = 0
    for i in range(n): s += f(i) + t.b[-1] + t.b[i % 2]
    return s
def whiles(t: Tab, x: int) -> int:                       # the condition reads the list, the body ends it
    i = 0
    while t.b[i] < x:
        if t.b[i] == 25: t.b = [0, 1, 2, 3, 4, 5, 6, 10 ** 9]
        i += 1
    return i
def walrus(t: Tab, n: int) -> int:
    s = 0
    i = 0
    while (t := make(i + 1)).b[i] >= 0 and i < n:
        s += t.b[i] + t.b[-1]
        i += 1
    return s
def negative(t: Tab, n: int) -> int:
    s = 0
    for i in range(-n, n): s += t.b[i]
    return s
def stores(t: Tab, n: int) -> int:                       # errors at the same place with the same bytes stored
    for i in range(n):
        t.a[i] = u8(i % 200)
        t.b[i] += t.b[i - 1]
    return 1
def product(t: Tab, u: Tab, out: list[float], n: int) -> float:       # looks like a matrix kernel
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += t.d[i * n + k] * u.d[k * n + j]
            out[i * n + j] = s
    return sum(out)
def axpy(t: Tab, u: Tab, n: int) -> float:               # the same list on both sides
    for i in range(n): t.d[i + 1] = t.d[i + 1] + 0.5 * u.d[i]
    return sum(t.d)
def maybe(t: Tab | None, n: int) -> int:
    s = 0
    for i in range(n):
        if t is not None: s += t.b[i % 3]
    return s
def unset(n: int) -> int:                                # the struct gets its value in the loop
    s = 0
    for i in range(n):
        if i == 0: t = make(5)
        s += t.b[i % 5]
    return s
def optional(xs: list[int] | None, n: int) -> int:
    o = Opt(xs, 1)
    s = 0
    for i in range(n):
        if o.x is not None: s += o.x[i % 2]
        if i == 7: o.x = None
        if i == 9: o.x = [5, 6, 7]
    return s
struct Opt:
    x: list[int] | None
    k: int
struct Outer:
    t: Tab
    z: int
def inner_struct(o: Outer, n: int) -> int:
    s = 0
    for i in range(n):
        s += o.t.b[i % 3]
        if i == 4: o.t = make(3)
        if i == 6: o.t.b = [1, 2, 3]
        if i == 8: o.t.longer(4)
        s += o.t.b[-1]
    return s
class Node:                                              # passes over a tree that are put together: the struct goes by address
    def __init__(self, depth: int):
        self.kids: list[Node] = [Node(depth - 1) for _ in range(3)] if depth > 0 else []
        self.v = depth
        self.w = 0
    def first(self, t: Tab):
        for i in range(5): self.v += t.b[i % len(t.b)] + int(t.a[i])
        for k in self.kids: k.first(t)
    def second(self, t: Tab):
        for i in range(6): self.w = (self.w * 3 + self.v + t.b[i] + int(t.a[i % 3])) % 100003
        for k in self.kids: k.second(t)
    def total(self) -> int: return self.v + self.w + sum(k.total() for k in self.kids)
def recursive(t: Tab, d: int) -> int:
    s = 0
    for i in range(3):
        s += t.b[i % len(t.b)]
        if d > 0:
            t.b.append(d)
            s += recursive(Tab(t.a, t.b, t.c, t.d, d), d - 1)
        s += t.b[-1] + t.b[i]
    return s
def threaded(t: Tab, n: int) -> int:
    out = [0] * 4
    def work(k: int):
        s = 0
        for i in range(n): s += t.b[(i * k) % len(t.b)] + int(t.a[i % len(t.a)])
        out[k] = s
    ts = [threading.Thread(target=work, args=(k,)) for k in range(4)]
    for x in ts: x.start()
    for x in ts: x.join()
    return sum(out)
# literals that a loop walks over, inside of loops with memory of their own
def literal_lists(n: int) -> int:
    keep: list[list[int]] = []
    s = 0
    for i in range(n):
        for xs in ([i, i + 1], [i * 2] * 3, list(range(i % 5))):
            xs.append(i)
            if i % 100 == 0: keep.append(xs)
            s += len(xs) + xs[0]
        for w in (str(i), "é" * (i % 4), f"{i}-{s % 7}"): s += len(w)
        for p in ([i], [i + 1]): s += p[0]
    return s + sum(sum(x) for x in keep)
def literal_gen(n: int):
    for i in range(n):
        for x in (str(i), str(i + 1), "ß" + str(i)): yield x
def literal_kept(n: int) -> str:                         # the walked value outlives the round
    last = ""
    old: list[str] = []
    for i in range(n):
        for i2, x in enumerate((f"a{i}", f"b{i}" * 3, last + "!")):
            if len(x) < 40: last = x
            if i % 500 == i2: old.append(x)
        for x, y in zip((f"{i}", "q"), [f"z{i}", "r"]):
            if i % 700 == 0: old.append(x + y)
    return last + " ".join(old)
def literal_break(n: int) -> int:
    s = 0
    for i in range(n):
        for x in (str(i), str(i * 2), str(i * 3)):
            if len(x) > 4: break
            if x == "77": continue
            s += len(x)
        else: s += 1000
        try:
            for x in (str(i), "nine", "8"):
                s += int(x)
        except ValueError: s += 1
    return s
def literal_many(n: int) -> int:
    s = 0
    for i in range(n):
        for x in (str(i), str(i+1), str(i+2), str(i+3), str(i+4), str(i+5), str(i+6), str(i+7), str(i+8), str(i+9), str(i+10), str(i+11), str(i+12), str(i+13), str(i+14), str(i+15), str(i+16), str(i+17), str(i+18), str(i+19), str(i+20), str(i+21), str(i+22), str(i+23), str(i+24), str(i+25), str(i+26), str(i+27), str(i+28), str(i+29), str(i+30), str(i+31), str(i+32), str(i+33), str(i+34), str(i+35), str(i+36), str(i+37), str(i+38), str(i+39), str(i+40), str(i+41), str(i+42), str(i+43), str(i+44), str(i+45), str(i+46), str(i+47), str(i+48), str(i+49), str(i+50), str(i+51), str(i+52), str(i+53), str(i+54), str(i+55), str(i+56), str(i+57), str(i+58), str(i+59), str(i+60), str(i+61), str(i+62), str(i+63), str(i+64)): s += len(x)
    return s
def main():
    print("own", make(5).own(100), make(1).own(40), tries(lambda: make(1).own(9)))
    print("aug", aug(make(4), 20), tuple_target(make(4), 50), parts(make(4), 50))
    print("alias", aliased(make(6), 500), tries(lambda: cleared(make(9), 9)), cleared(make(9), 7), extended(make(9), 40), sorted_in(make(30), 300))
    print("rows", rows(make(5), 100), walked([make(3), make(4), make(1)], 30), with_in(make(3), 10))
    print("inner", caught(make(3), 50), rebound(make(4), 50), fed(make(3), 60), nextly(make(4), 60))
    t = make(4)
    def grow(i: int) -> int:
        t.b.append(i * 3)
        return len(t.b)
    print("back", calls_back(t, 60, grow))
    print("while", whiles(make(9), 10 ** 9), tries(lambda: whiles(make(5), 10 ** 9)), walrus(make(2), 20), tries(lambda: negative(make(5), 5)), tries(lambda: negative(make(5), 6)))
    u = make(20)
    print("stores", stores(u, 20), tries(lambda: stores(u, 21)), [int(x) for x in u.a], u.b[-3:])
    out = [0.0] * 64
    print("kernel", product(make(64), make(64), out, 8), out[7], tries(lambda: int(product(make(63), make(64), out, 8))), out[62], out[63])
    v = make(33)
    print(axpy(v, v, 32), axpy(v, make(33), 32), tries(lambda: int(axpy(v, v, 33))), v.d[32])
    print("maybe", maybe(None, 9), maybe(make(3), 9), unset(20), optional([1, 2], 30), optional(None, 30), inner_struct(Outer(make(5), 3), 30))
    root = Node(6)
    root.first(make(9))
    root.second(make(9))
    print("tree", root.total())
    def bad() -> int:
        root.first(make(5))
        root.second(make(5))
        return root.total()
    print("tree", tries(bad), root.total())
    print("rec", recursive(make(3), 6), threaded(make(50), 10000))
    print("literals", literal_lists(3000), sum(len(x) for x in literal_gen(3000)), len(literal_kept(3000)), literal_kept(1200)[-60:], literal_break(5000), literal_many(300))
main()
