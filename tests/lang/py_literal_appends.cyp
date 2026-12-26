# xs += [a, b], out += b"...", xs.extend([...]): the new list is only there to be copied
log: list[str] = []
shared: list[int] = [1]

def say(x: int) -> int:
    log.append(f"say {x} {len(shared)}")
    return x

def rebind(x: int) -> int:
    global shared
    shared = [x, x]
    return x

def takes_from(xs: list[int]) -> int: return xs.pop()

def fails(x: int) -> int:
    if x > 2: raise ValueError(f"no {x}")
    return x

class Buffer:
    data: list[int]
    text: list[str]
    def __init__(self):
        self.data = []
        self.text = ["start"]
    def add(self, a: int, b: int):
        self.data += [a, b, a + b]
        self.data.extend([len(self.data)])
        self.text += ["x" * a, str(b)]
        return self

def grow(n: int) -> list[int]:
    out: list[int] = []
    for i in range(n):
        out += [i]
        out += [i, -i]
        out.extend([1, 2, 3, 4, 5])
        out += []
        out.extend([i * 2, i * 3])
    return out

def order():
    global shared
    shared += [say(5), say(6)]
    shared.extend([say(7), len(shared), shared[0]])
    print(shared)
    alias = shared
    shared += [10, takes_from(shared), takes_from(shared)]
    print(shared, alias is shared)
    old = shared
    shared += [rebind(3), 4]             # the old list grows, and the name goes back to it
    print(shared, old, old is shared)
    try: shared += [100, fails(2), fails(3), fails(4)]
    except ValueError as e: print(e, len(shared))
    try: shared.extend([200, shared[99]])
    except IndexError: print("index", len(shared))
    print(log)

def kinds():
    floats = [0.5]
    floats += [1.0, 2.5]
    texts = ["a"]
    texts += ["b", "c" + "d"]
    texts.extend(["e"])
    pairs = [(1, "x")]
    pairs += [(2, "y"), (3, "z")]
    rows: list[list[int]] = []
    for i in range(3): rows += [[i], [i, i]]
    rows[0] += [7, 8]
    rows[1].extend(rows[0])
    maybe: list[int | None] = [None]
    maybe += [1, None]
    print(floats, texts, pairs, rows, maybe)
    count = 0
    def more():
        nonlocal count
        count += 1
        return count
    seen = [0]
    def note():
        seen.extend([more(), more()])
    note()
    note()
    print(seen, [y for x in range(3) for y in [x, x * x]])
    d = {"a": [1]}
    d["a"] += [2, 3]
    d["a"].extend([4])
    print(d)
    same = [1, 2, 3]
    same += [same[0], same[-1], len(same)]
    same += [*same, 9]
    print(same)

def letters():
    out = bytearray()
    for i in range(40):
        out += b"-"
        out += b"ab"
        out.extend(b"0123456789")
        if i % 3 == 0: out += b""
        out.append(65 + i % 26)
    print(len(out), bytes(out[:30]), bytes(out[-15:]))

order()
print(Buffer().add(2, 3).add(1, 9).data, Buffer().add(1, 2).text)
g = grow(300)
print(len(g), sum(g), g[:12], g[-9:])
kinds()
letters()
