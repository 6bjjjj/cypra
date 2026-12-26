# Memory that is fetched ahead of time (compiler/src/cgen/ahead.rs) in loops with the types that Python does not have, in parallel loops and in tasks.
# Every result is computed twice, by a loop with the pattern and by one without it.
from collections import deque
N = 100000

struct Edge:
    to: u32
    cost: f32
struct Key:
    a: i32
    b: u8
enum Kind:
    Small
    Large
enum Shape:
    Empty
    Round(r: int)
    Named(name: str, inner: Shape?)
class Item:
    id: i32
    size: u8
    next: Item? = None
    tags: list[i32] = [1, 2, 3]
class Part(Item):
    weight: f32 = 0.5
class Late:
    def __init__(self, x: int):
        if x % 3: self.y = x
        self.z = x

def next_random(r: u64) -> u64:
    r ^= r << 13
    r ^= r >> 7
    r ^= r << 17
    return r

def numbers(seed: u64) -> list[u32]:
    out: list[u32] = []
    r = seed
    for _ in range(N):
        r = next_random(r)
        out.append(u32(r % u64(N)))
    return out

def small(order: list[u32], bytes: list[u8], table: list[f32]) -> (int, f32):
    total, s = 0, f32(0)
    for i in order:
        total += int(bytes[i])
        s += table[bytes[i]] + table[i]
    for i in order: total += int(bytes[int(i) - N])                 # all of them from the end
    return (total, s)
def small_plain(order: list[u32], bytes: list[u8], table: list[f32]) -> (int, f32):
    total, s = 0, f32(0)
    k = 0
    while k < len(order):
        s += f32(table[bytes[order[k]]] + table[order[k]])
        total += int(bytes[order[k]]) * 2
        k += 1
    return (total, s)

def edges(adj: list[list[Edge]], order: list[u32]) -> float:
    dist = [f32(1)] * N
    total = 0.0
    for u in order:
        for e in adj[u]:
            total += dist[e.to] * e.cost
            dist[e.to] += 1
    return total

def keyed(order: list[u32], items: list[Item]) -> (int, int, int):
    by_key: dict[Key, int] = {}
    kinds: dict[Kind, int] = {}
    pairs: dict[(u32, bool), i32] = {}
    for k, i in enumerate(order):
        by_key[Key(i32(i) - 5, u8(i % 200))] = k
        kinds[Kind.Large if i > 50000 else Kind.Small] = kinds.get(Kind.Large if i > 50000 else Kind.Small, 0) + 1
        pairs[(i, i % 2 == 0)] = items[i].id
    hits, total = 0, 0
    for i in order:
        if Key(i32(i), u8((int(i) + 5) % 200)) in by_key: hits += 1
        total += int(pairs[(i, i % 2 == 0)])
        x = pairs.get((i, i % 2 == 1))
        if x is not None: total += 1
    return (hits, total, len(by_key) + kinds[Kind.Large])

def maybe(order: list[u32], some: list[int?], items: list[Item]) -> int:
    total = 0
    for i in order:
        x = some[i]
        if x is not None: total += x
        n = items[i].next
        if n is not None and n.next is not None: total += int(n.next.size)
        total += items[i].tags[1] + int(some[i] is None)
    return total

def shapes(all: list[Shape]) -> int:
    total = 0
    for s in all:
        match s:
            case Empty: total += 1
            case Round(r): total += r
            case Named(name, inner):
                total += len(name)
                if inner is not None:
                    match inner:
                        case Round(r): total += r
                        case _: total += 2
    return total

# The sum leaves the range of an int at a certain element.
def limit(order: list[u32], big: list[int]) -> (int, bool):
    total, n = 0, 0
    try:
        for i in order:
            total += big[i]
            n += 1
    except OverflowError: return (n, True)
    return (n, False)

def lacking(xs: list[Late]) -> (int, str):
    total = 0
    try:
        for x in xs:
            total += x.z
            if x.z > 99000: total += x.y
    except AttributeError as e: return (total, e.message)
    return (total, "")

def in_parallel(order: list[u32], data: list[int], table: dict[int, int], items: list[Item]) -> (int, int):
    out = [0] * N
    total = 0
    parallel for k in range(N):
        t = data[order[k]] + table.get(data[order[k]], 1)
        n = items[order[k]].next
        if n is not None: t += int(n.id)
        out[k] = t
        total += t
    parts = parallel [data[order[i % N]] + len(items[i % N].tags) for i in range(0, 2 * N, 3)]
    parallel for i in order: total += data[i]
    return (total + sum(out), sum(parts))
def in_order(order: list[u32], data: list[int], table: dict[int, int], items: list[Item]) -> (int, int):
    total = 0
    for k in range(N):
        t = data[order[k]] + table.get(data[order[k]], 1)
        n = items[order[k]].next
        if n is not None: t += int(n.id)
        total += t * 2 + data[order[k]]
    return (total, sum(data[order[i % N]] + 3 for i in range(0, 2 * N, 3)))

def job(order: list[u32], data: list[int]) -> int:
    seen: set[int] = set()
    q = deque([0])
    total = 0
    while q:
        i = q.popleft()
        if i in seen: continue
        seen.add(i)
        total += data[i]
        q.append(int(order[i]))
        if len(seen) % 7 == 0: q.append(data[i])
    for i in order: total += data[i]
    return total

def running(data: list[int]) -> int:
    r: u64 = 99
    x: i32 = 7
    total = 0
    for _ in range(N):
        r = next_random(r)
        x = x *% 1103515245 +% 12345
        total += data[int(r % u64(N))] + data[int(x & 0xFFFF)]
    y = 0.5
    for _ in range(N):
        y = 3.99 * y * (1.0 - y)
        total += data[int(y * N)]
    return total

def main():
    order = numbers(88172645463325252)
    data = [int(x) for x in numbers(5)]
    bytes = [u8(x % 256) for x in data]
    table = [f32(i % 4) for i in range(N)]
    print(small(order, bytes, table) == small_plain(order, bytes, table), small(order, bytes, table)[0])
    adj: list[list[Edge]] = [[Edge(order[(i * 3 + k) % N], f32(k)) for k in range(i % 6)] for i in range(N)]
    print(edges(adj, order))
    items: list[Item] = [Part(i32(i), u8(i % 100)) if i % 2 else Item(i32(i), u8(i % 100)) for i in range(N)]
    for i in range(N):
        if i % 5: items[i].next = items[order[i]]
    print(keyed(order, items))
    some: list[int?] = [None if i % 3 == 0 else i for i in range(N)]
    print(maybe(order, some, items))
    all = [Shape.Empty if x % 4 == 0 else Shape.Round(x) if x % 4 == 1 else Shape.Named(str(x), Shape.Round(3) if x % 4 == 2 else None) for x in data]
    all = [all[i] for i in order]
    print(shapes(all))
    big = [1 << 47] * N
    print(limit(order, big), limit(order[:1000], big))
    print(lacking([Late(int(i)) for i in order]))
    lookup = {i: i * 2 for i in range(0, N, 2)}
    print(in_parallel(order, data, lookup, items) == in_order(order, data, lookup, items), in_order(order, data, lookup, items))
    tasks = [spawn job(order, data) for _ in range(3)]
    print([t.join() for t in tasks], job(order, data))
    print(running(data))
main()
