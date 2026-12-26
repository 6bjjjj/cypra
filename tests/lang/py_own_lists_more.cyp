# lists that belong to one variable: they live in the function until they grow, and a new assignment takes the place of the old list
class Box:
    def __init__(self, v: int):
        self.v = v
        self.next: "Box | None" = None

def noise(n: int) -> int:                  # garbage, so that the collector runs
    t = 0
    for i in range(n): t += len([str(i), str(i + 1)])
    return t

def rebinding(n: int):
    xs = [1, 2, 3]
    xs = xs[1:]
    print(xs)
    xs = [x * 2 for x in xs if x > 1]
    xs = [x + 1 for x in xs]
    xs = xs + xs
    xs = [xs[-1], len(xs), xs[0]]
    print(xs)
    xs = xs * 2
    xs = [*xs, 7]
    xs = xs.copy()
    ys = xs.copy()
    ys.append(100)
    xs = ys.copy()
    ys = []
    print(xs, ys, xs == ys, xs is ys)
    for k in range(n):
        xs = []
        for i in range(k * 30): xs.append(i)
        if k == 3: xs = [k]
        ys = [k] * (k + 1)
        ys.extend(xs[:3])
        print(len(xs), sum(xs), ys[:6], end="; ")
    xs = [0] * 1000
    xs = [0] * 3
    xs[1] = 5
    print(xs, len(xs))
    xs = list(range(40))
    xs = [x for x in xs if x % 7 == 0]
    print(xs)

def parts():
    xs = list(range(20))
    head = xs[:3]
    for k in range(30):
        head = xs[k % 5:k]
        tail = head[-2:]
        tail = tail + head[1:3]
        tail = tail + tail
        tail = tail + [len(tail), k]
        if k % 7 == 0: print(head, tail, end=" ")
    while len(xs) > 3: xs = xs[1:-1]
    print(xs)
    xs = xs[5:]
    print(xs, xs[:1])
    texts = ["a"]
    for k in range(300): texts = texts + [str(k)]
    texts = texts[290:]
    noise(100)
    print(texts, len(texts))
    texts = ["x"] + texts
    texts = texts[2:4]
    print(texts)
    ys = [1, 2]
    def grown(): return [len(ys)] * 3
    zs = ys + grown()
    zs = zs + [zs[0], *zs]
    print(zs, ys)

def walking():
    xs = [1, 2, 3, 4]
    for x in xs:
        xs = [x, x]                       # the loop goes on over the old list
        print(x, xs, end=" ")
    for i, x in enumerate(xs):
        xs = xs + [i]
        print(i, x, end=" ")
    for a, b in zip(xs, reversed(xs)):
        xs = []
        print(a, b, end=" ")
    print(xs)
    xs = [1, 2]
    for x in xs:
        if len(xs) < 50: xs.append(x + 1)
    while xs and xs[-1] > 3: xs.pop()
    print(len(xs), xs[-3:])
    work, seen = [40], [0]
    while work:
        n = work.pop()
        if n in seen: continue
        seen.append(n)
        if n > 1: work += [n // 2, n - 3]
    print(seen)

def fill(xs: list[int], n: int):
    for i in range(n): xs.append(i)
def cut(xs: list[int]) -> int:
    del xs[::2]
    return len(xs)
def quick(xs: list[int]) -> list[int]:
    if len(xs) < 2: return xs
    low, high = [x for x in xs[1:] if x < xs[0]], [x for x in xs[1:] if x >= xs[0]]
    return quick(low) + [xs[0]] + quick(high)
def merge_sort(xs: list[int]):
    if len(xs) < 2: return
    a = xs[:len(xs) // 2]
    b = xs[len(xs) // 2:]
    merge_sort(a)
    merge_sort(b)
    i = j = 0
    for k in range(len(xs)):
        if j >= len(b) or (i < len(a) and a[i] <= b[j]):
            xs[k] = a[i]
            i += 1
        else:
            xs[k] = b[j]
            j += 1
def passing():
    xs: list[int] = []
    fill(xs, 3)
    fill(xs, 200)
    print(len(xs), cut(xs), xs[:5], xs[-1])
    xs = [5, 3, 9, 1, 5, 7]
    print(quick(xs), xs)
    merge_sort(xs)
    print(xs)
    xs.insert(0, 8)
    xs.insert(99, 0)
    xs.remove(5)
    xs.reverse()
    xs[1:3] = [4, 4, 4, 4]
    xs += xs
    xs.extend(xs)
    xs.sort(key=lambda x: -x)
    print(xs, xs.index(4), xs.count(4), sorted(xs)[:4], min(xs), max(xs), sum(xs), len(set(xs)))
    xs.clear()
    print(xs, not xs, str(xs), f"{xs}!", [xs, [1]])

def objects(n: int) -> int:
    boxes: list[Box] = []
    texts: list[str] = []
    pairs: list[tuple[int, str]] = []
    for i in range(n):
        b = Box(i)
        if boxes: b.next = boxes[-1]
        boxes.append(b)
        texts.append("t" + str(i))
        pairs.append((i, str(i * i)))
        if i % 10 == 0: noise(20)
    noise(200)
    s = 0
    while boxes:
        b = boxes.pop()
        s += b.v
        if b.next: s += b.next.v * 2
        noise(3)
    print(",".join(texts[:4]), len(",".join(texts)), sum(len(t) for t in texts), pairs[-1], sum(int(t) for _, t in pairs))
    texts = [t for t in texts if t.endswith("7")]
    noise(300)
    return s + len(texts) + len("".join(texts))

def failing(xs: list[int], k: int) -> int:
    kept = [k]
    try:
        kept = [100 // (x - k) for x in xs]
        kept.append(1)
    except ZeroDivisionError: kept.append(-1)
    finally: kept += [len(kept)]
    print(kept, end=" ")
    try:
        for x in xs:
            kept.append(x)
            if x == k: raise ValueError(f"{kept}")
    except ValueError as e: print(e, kept, end=" ")
    return kept[-1]

def maybe(flag: bool) -> int:
    for k in range(3 if flag else 0): xs = [k, 2, 3]
    try: return len(xs)
    except NameError: return -1

def captured(n: int) -> list[int]:
    xs = [n]
    def more(k: int): xs.append(k)
    more(1)
    ys = [1]
    f = lambda k: k + len(ys)
    ys.append(2)
    out = [f(1)]
    zs = out
    zs.append(5)
    rows = [[0] * 2 for _ in range(2)]
    row = [7]
    rows.append(row)
    row.append(8)
    return xs + out + [len(rows), len(rows[-1])]

def deep(n: int) -> int:
    xs = [n, n + 1]
    if n > 0: xs.append(deep(n - 1))
    return sum(xs) % 1000

def bits(text: str) -> str:
    out = bytearray(b">")
    for c in text:
        out += c.encode()
        if c == "l": out += b"[l]"
    out = out + out[:2]
    word: list[str] = []
    for i in range(len(text)): word.append(text[-i - 1])
    return out.decode() + "".join(word)

rebinding(6)
parts()
walking()
passing()
print(objects(400), objects(3))
print(failing([1, 2, 3], 2), failing([4, 5], 9), failing([], 0))
print(maybe(True), maybe(False), captured(3), deep(500), bits("hello world" * 40)[-60:])
