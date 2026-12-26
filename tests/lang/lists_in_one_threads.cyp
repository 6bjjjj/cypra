# Lists that are one object with their elements (a + b, a[i:j]) as arguments and results of threads, alone, twice in one place, and inside of others
class Holder:
    name: str
    bytes: list[u8]
    twice: list[u8]
    rows: list[list[i32]] = []

def grown(xs: list[i32], n: int) -> list[i32]:
    for i in range(n): xs.append(i32(i))
    return xs + xs[:2]

def shared(h: Holder) -> Holder:
    h.bytes.append(200)                            # both names mean one list, also in the copy
    if len(h.twice) != len(h.bytes): return Holder("wrong", h.bytes, h.twice)
    rows = [r + r[1:2] for r in h.rows]
    return Holder(h.name + "!", h.bytes[1:], h.twice + h.bytes[:3], rows)

def show(h: Holder) -> str: return f"{h.name} {len(h.bytes)} {h.bytes[-2:]} {len(h.twice)} {h.twice[-4:]} {h.rows}"

struct Point:
    x: f64
    y: i32

def moved(ps: list[Point]) -> list[Point]: return [Point(p.x + 1.0, p.y) for p in ps[1:]] + ps[:1]

def pieces(n: int) -> list[list[u8]]:
    all: list[list[u8]] = [[u8(i % 200)] for i in range(4)]
    for i in range(n): all.append(all[i] + all[i + 1][:3])
    return all

def main():
    a: list[i32] = [1, 2, 3, 4]
    part = a + a[1:3]
    tasks = [spawn grown(part, n) for n in (0, 1, 5, 200)] + [spawn grown(part[k:], 3) for k in range(6)]
    print([t.join() for t in tasks[:3]], [len(t.join()) for t in tasks], part)
    for size in (1, 7, 8, 9, 90, 1000, 1100):
        b = [u8(i % 251) for i in range(size)]
        both = b + b[:2]
        h = Holder("h", both, both, [part[:3], a + part[5:], part[:3]])
        print(show(spawn_one(h)), len(both))
    ps = [Point(i / 2, i32(i)) for i in range(5)]
    print((spawn moved(ps[1:] + ps[:1])).join())
    rows = [p[-2:] for p in parallel_pieces(6)]
    print(rows)
    out = [0] * 60
    parallel for i in range(60):
        mine = part + part[:i % 5]
        mine.append(i32(i))
        out[i] = sum(mine) + len(mine)
    print(out)

def spawn_one(h: Holder) -> Holder:
    t = spawn shared(h)
    r = t.join()
    return r

def parallel_pieces(n: int) -> list[list[u8]]:
    tasks = [spawn pieces(40 + i) for i in range(n)]
    out: list[list[u8]] = []
    for t in tasks: out += t.join()[-2:]
    return out

main()
