# Parallel programs that share nothing they change. Each one stands next to a kind of data race that is refused: it has to be accepted, and to give what the ordinary loop gives.
import bits, simd

struct P:
    n: int
    def bump(self): self.n += 1
    def twice(self) -> int: return self.n * 2
    def take(self, o: P):
        k = o.n
        for j in range(20): k = (k * 1103515245 + 12345) % 2147483648
        self.n = k
    def __str__(self) -> str: return f"P{self.n}"

class C:
    n: int = 0
    def __hash__(self) -> int: return self.n
    def __eq__(self, o: C) -> bool: return self.n == o.n

ORIGIN = P(7)
CORNERS = [P(1), P(2), P(3)]
PAIR = (P(4), 5)

def corner(i: int) -> int: return CORNERS[i % 3].twice() + ORIGIN.twice() + PAIR[0].n + PAIR[0].twice()

def numbers(limit: int):
    n = 0
    while n < limit:
        try: yield n
        except ValueError: n += 10
        n += 1

def kept(c: C):
    while True:
        try: yield c
        except ValueError: pass

# each iteration has a buffer, a generator, a dict, an object of its own
def own_buffers(n: int) -> int:
    total = 0
    parallel for i in range(n):
        b = bytearray(16)
        bits.set_u64(b, 0, u64(i))
        bits.set_u32(b, 8, u32(i))
        total += int(bits.u64_at(b, 0)) + int(bits.u32_at(b, 8))
    return total
def shared_reads(b: bytearray, n: int) -> int:
    total = 0
    parallel for i in range(n): total += int(bits.u32_at(b, i % (len(b) - 4)))
    return total
def shared_vectors(x: list[f32], n: int) -> float:
    total = 0.0
    out = [0.0] * n
    parallel for i in range(n):
        y = [f32(i)] * len(x)
        simd.add(x, y)
        out[i] = float(simd.dot(x, y)) + float(simd.sum(x))
    for v in out: total += v
    return total
def own_generators(n: int) -> int:
    total = 0
    parallel for i in range(n):
        g = numbers(1000)
        a = next(g) + next(g)
        a += g.throw(ValueError("x"))
        g.close()
        total += a + i
    return total
def own_objects(n: int) -> int:
    total = 0
    parallel for i in range(n):
        c = C()
        g = kept(c)
        next(g)
        g.throw(ValueError("a")).n += i
        seen: dict[C, int] = {}
        seen[c] = 1
        for k in seen: k.n += 1
        t = (P(i), 1)
        t[0].n += 1
        t[0].bump()
        total += c.n + t[0].n
    return total
def text_of_own(n: int) -> int:
    total = 0
    parallel for i in range(n):
        p = P(i)
        total += len(f"{p}") + len(str(p))
    return total

# methods that change the element at the loop index, and methods that only look at others
def move_all(out: list[P], other: list[P], n: int) -> None:
    parallel for i in range(n): out[i].take(other[(i * 7919 + 13) % n])
def move_plain(out: list[P], other: list[P], n: int) -> None:
    for i in range(n): out[i].take(other[(i * 7919 + 13) % n])
def bump_all(out: list[P]) -> None:
    parallel for i in range(len(out)): out[i].bump()
def look_twice(a: list[P], b: list[P], out: list[int]) -> None:
    parallel for i in range(len(out)): out[i] = a[i].twice() + b[(i + 1) % len(b)].twice()
def tuples(out: list[(P, int)]) -> None:
    parallel for i in range(len(out)): out[i][0].n += i

# places that count from the end
def around_zero(n: int) -> list[int]:
    out = [0] * n
    parallel for i in range(-n, n): out[i] += 1
    return out
def below_zero(n: int) -> list[int]:
    out = [0] * n
    parallel for i in range(-n, 0): out[i] = i * i
    return out
def from_start(n: int, start: int) -> list[int]:
    out = [0] * n
    parallel for i in range(start, n): out[i] += i
    return out

# tasks look at constants, also when these are structs with methods that only look
def reader(k: int) -> int: return sum(corner(i) for i in range(k))
def spawned(k: int) -> int:
    ts = [spawn reader(k + i) for i in range(4)]
    return sum(t.join() for t in ts)
def make(k: int):
    def work(x: int) -> int: return x * k
    return work
def spawned_closures(n: int) -> int:
    total = 0
    for i in range(n):
        t = spawn make(i)(3)
        total += t.join()
    return total

def main():
    print(own_buffers(20000), sum(2 * i for i in range(20000)))
    b = bytearray(i % 251 for i in range(100))
    print(shared_reads(b, 5000), sum(int(bits.u32_at(b, i % 96)) for i in range(5000)))
    print(shared_vectors([f32(1.5)] * 40, 300))
    print(own_generators(3000), sum(13 + i for i in range(3000)))
    print(own_objects(3000), sum(i + 1 + i + 2 for i in range(3000)))
    print(text_of_own(3000), sum(2 * len(f"P{i}") for i in range(3000)))
    n = 20000
    a, c = [P(i) for i in range(n)], [P(i) for i in range(n)]
    move_all(a, c, n)
    d = [P(i) for i in range(n)]
    move_plain(d, c, n)
    print(sum(1 for i in range(n) if a[i].n != d[i].n), sum(p.n for p in a) == sum(p.n for p in d))
    try:
        move_all(c, c, n)
        print("not noticed")
    except RuntimeError as e:
        print("RuntimeError:", e)
    bump_all(a)
    print(sum(p.n for p in a) - sum(p.n for p in d))
    out = [0] * n
    look_twice(a, a, out)
    print(out == [a[i].n * 2 + a[(i + 1) % n].n * 2 for i in range(n)])
    pairs = [(P(1), k) for k in range(500)]
    tuples(pairs)
    print(sum(p[0].n for p in pairs), sum(p[1] for p in pairs))
    print(all(around_zero(k) == [2] * k for k in [1, 64, 5000] for _ in range(50)))
    print(below_zero(6), from_start(6, 2), from_start(4, 0))
    print(spawned(300), sum(reader(300 + i) for i in range(4)))
    print(spawned_closures(30))
main()
