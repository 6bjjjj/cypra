# Objects that rounds on other cores make: nobody may notice that the program gets copies of them.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def made(n: int) -> list[int]: return [n, work(n)]
class Box:
    v: int
    def __init__(self, v: int): self.v = v
def two_lists(n: int):
    a: list[list[int]] = []
    b: list[list[int]] = []
    for i in range(n):
        m = made(i)
        a.append(m)
        b.append(m)
    a[1].append(7)
    print("two lists", b[1], a[1] is b[1])
def later_change(n: int):
    a: list[list[int]] = []
    for i in range(n):
        m = made(i)
        a.append(m)
        print("x", i)
        m.append(5)
    print("later change", a)
def ordered_then_free(n: int):
    d: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        d[i] = m
        m.append(work(i))
    print("dict", d)
def alias(n: int):
    a: list[(list[int], list[int])] = []
    for i in range(n):
        m = made(i)
        q = m
        a.append((m, q))
    a[2][0].append(9)
    print("alias", a[2])
def boxes(n: int):
    d: dict[int, Box] = {}
    a: list[Box] = []
    for i in range(n):
        p = Box(work(i))
        d[i] = p
        a.append(p)
        p.v += 1
    d[1].v = 77
    print("boxes", a[1].v, d[0].v, a[0].v)
def twice(n: int):
    a: list[list[int]] = []
    for i in range(n):
        m = made(i)
        print("made", m)
        a.append(m)
        a.append(m)
    a[0].append(1)
    print("twice", a[1], a[0] is a[1])
def same(m: list[int]) -> list[int]: return m
def grown(m: list[int], k: int) -> int:
    m.append(work(k))
    return len(m)
def through_a_call(n: int):
    d: dict[int, list[int]] = {}
    e: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        d[i] = m
        e[i] = same(m)
    d[1].append(3)
    print("through a call", e[1], d[1] is e[1])
def changed_by_a_call(n: int):
    for i in range(n):
        m = made(i)
        print("changed by a call", m, grown(m, i), len(m))
def inside(n: int):
    d: dict[int, list[list[int]]] = {}
    e: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        outer = [m, made(i + 1)]
        d[i] = outer
        e[i] = m
    e[2].append(4)
    print("inside", d[2])
def seen_again(n: int):
    d: dict[int, list[int]] = {}
    total = 0
    for i in range(n):
        m = made(i)
        d[i] = m
        d[i].append(work(i))
        total += len(m)
    print("seen again", total)
def kept(n: int):
    cur: list[int] = []
    total = 0
    for i in range(n):
        total += len(cur)
        cur = made(i)
        cur.append(i)
    print("kept", total, cur)
def closure(n: int):
    d: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        add = lambda k: m.append(k)
        d[i] = m
        add(work(i))
    print("closure", d)
def branches(n: int):
    a: list[list[int]] = []
    d: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        if i % 2: d[i] = m
        if i % 3 == 0: print("branch", i, m)
        a.append(m)
        if i % 4 == 0: d[i + 100] = m
    a[3].append(1)
    a[4].append(2)
    print("branches", d)
def again(n: int):
    d: dict[int, list[int]] = {}
    for i in range(n):
        m = made(i)
        d[i] = m
        m = made(i + 7)
        d[i + 100] = m
    print("again", d)
two_lists(5)
later_change(4)
ordered_then_free(4)
alias(4)
boxes(4)
twice(3)
through_a_call(4)
changed_by_a_call(3)
inside(4)
seen_again(5)
kept(5)
closure(4)
branches(9)
again(4)
