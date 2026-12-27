# Loops whose rounds change a struct or a variable of the function around them, in every place where one can be: on all cores they give what the ordinary loop gives
struct P:
    n: int
    def bump(self): self.n += 1
    def __str__(self) -> str:
        self.n += 1
        return f"P{self.n}"
class Box:
    def __init__(self) -> None:
        self.p = P(0)
def work(k: int) -> int:
    s = k
    for j in range(60): s = (s * 1103515245 + 12345) % 2147483648
    return s
def nested(n: int) -> int:
    count = 0
    def inc(k: int) -> None:
        nonlocal count
        count += 1 + k % 2
    def get() -> int: return count
    out = [0] * n
    for i in range(n):
        a = get() + work(i) % 3
        inc(work(i + 1))
        out[i] = a
    return sum(x * (i % 7) for i, x in enumerate(out)) + count
def nested_struct(n: int) -> int:
    p = P(0)
    def inc(k: int) -> None:
        for _ in range(1 + k % 2): p.bump()
    def get() -> int: return p.n
    out = [0] * n
    for i in range(n):
        a = get() + work(i) % 3
        inc(work(i + 1))
        out[i] = a
    return sum(x * (i % 7) for i, x in enumerate(out)) + p.n
def in_tuple(n: int) -> int:
    t = (P(0), 5)
    out = [0] * n
    for i in range(n):
        t[0].n += 1
        out[i] = t[0].n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + t[0].n
def in_tuple_call(n: int) -> int:
    t = (P(0), 5)
    out = [0] * n
    for i in range(n):
        t[0].bump()
        out[i] = t[0].n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + t[0].n
def in_list_tuple(n: int) -> int:
    t = [(P(0), 5)]
    out = [0] * n
    for i in range(n):
        t[0][0].bump()
        t[0][0].n += 1
        out[i] = t[0][0].n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + t[0][0].n
def bound(n: int) -> int:
    p = P(0)
    out = [0] * n
    for i in range(n):
        f = p.bump
        f()
        out[i] = p.n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + p.n
def shown(n: int) -> int:
    p = P(0)
    out = [0] * n
    for i in range(n):
        s = f"{p}"
        out[i] = len(s) + p.n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + p.n
def in_object(n: int) -> int:
    b = Box()
    out = [0] * n
    for i in range(n):
        b.p.bump()
        out[i] = b.p.n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + b.p.n
def maybe(n: int) -> int:
    p: P | None = P(0) if n > 5 else None
    out = [0] * n
    for i in range(n):
        if p is not None:
            p.bump()
            out[i] = p.n + work(i) % 3
    return sum(x * (i % 7) for i, x in enumerate(out)) + (p.n if p is not None else 0)
g = P(0)
def bump_global(k: int) -> None: g.bump()
def global_call(n: int) -> int:
    g.n = 0
    out = [0] * n
    for i in range(n):
        a = g.n + work(i) % 3
        bump_global(i)
        out[i] = a
    return sum(x * (i % 7) for i, x in enumerate(out)) + g.n
def closure(n: int) -> int:
    p = P(0)
    def one(i: int) -> int:
        p.bump()
        return p.n + work(i) % 3
    return sum([one(i) for i in range(n)])
def counted(i: int) -> int:
    g.bump()
    return g.n + work(i) % 3
def global_list(n: int) -> int:
    g.n = 0
    return sum([counted(i) for i in range(n)])
def unset(n: int) -> int:
    for k in range(1): p = P(0)
    out = [0] * n
    for i in range(n):
        p.bump()
        out[i] = p.n + work(i) % 3
    return sum(out)
def own(n: int) -> int:
    out = [0] * n
    for i in range(n):
        p = P(i)
        p.bump()
        t = (P(i), 1)
        t[0].bump()
        out[i] = p.n + t[0].n + work(i) % 3
    return sum(out)
def deleted(n: int) -> int:
    global h
    done = 0
    for i in range(n):
        h = i
        if drop() == 1 and work(i) >= 0: done += drop() + 1
    return done
h = 1
def drop() -> int:
    global h
    try:
        del h
        return 1
    except NameError: return 0
def main():
    for name, f in [("nested", nested), ("nested struct", nested_struct), ("in tuple", in_tuple), ("in tuple, call", in_tuple_call), ("list of tuples", in_list_tuple), ("object", in_object), ("maybe", maybe), ("global", global_call),
        ("closure", closure), ("global list", global_list), ("unset", unset), ("own", own), ("deleted", deleted)]:
        got = {f(3000) for _ in range(6)}
        print(f"{name:16}", "one result" if len(got) == 1 else "SEVERAL RESULTS", min(got))
main()
