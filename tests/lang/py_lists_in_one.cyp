# Lists that are made with a + b, a + b[i:j] and a[i:j] may be one object with their elements. They have to behave like all others: grow, shrink, be sorted,
# lie in other lists, objects, closures and generators, and come out of a call that makes much garbage.
import random

def show(l: list[int]) -> str: return f"{len(l)}:{sum(l)}:{l[:3]}:{l[-3:]}"

class Path:
    def __init__(self, steps: list[int]):
        self.steps = steps
        self.names: list[str] = []
    def longer(self, step: int) -> "Path": return Path(self.steps + [step])

def grow(n: int) -> None:                          # every way to get longer or shorter
    a = list(range(n))
    b = a + a[1:3]
    c = a[1:n]
    d = b + c[:n // 2]
    for i in range(20):
        b.append(i); c.insert(0, i); d.extend(d[:2])
        if i % 3 == 0: b.pop(); c.pop(0); d.pop(len(d) // 2)
    b += b
    c[1:3] = d[:5]
    d.sort(reverse=True)
    c.reverse()
    print(n, show(a), show(b), show(c), show(d), b == a + b[n:], a[5:] + a[:5] == a)

def neighbours(n: int) -> None:                    # lists that were made one behind the other: none may write into the next
    a = [100 * n + i for i in range(n)]
    many = [a + [k] for k in range(300)] + [a[:-1] + a[-1:] for k in range(300)]
    for i in range(3):
        for m in many: m.append(i); m.append(-i)
    print(n, sum(len(m) for m in many), all(m[:n] == a for m in many), [m[n] for m in many] == list(range(300)) + [0] * 300, many[7], many[-7])

def parts() -> None:                               # all bounds, also those that lead nowhere
    a, e = [1, 2, 3, 4, 5], [7]
    none: list[int] = []
    for i in range(-7, 8):
        for j in (-6, -2, 0, 1, 3, 5, 9): print(e + a[i:j], none + a[i:j], end=" ")
        print(e + a[i:], a[:i] + a[i:] == a, none + none[i:], a + a[i:i + 1])
    a = a + a[:2]; a = a + a[-1:]; print(a, a[::2] + a[::-2], (a + a[2:4])[1:-1])

def walk(maze: dict[int, list[int]], place: int, way: list[int], found: list[list[int]]) -> None:
    if len(way) > 7: found.append(way[2:]); return
    for x in maze[place]:
        if x not in way: walk(maze, x, way + [x], found)

def phrases(n: int) -> list[int]:                  # each one is the start of others
    known = [[i] for i in range(8)]
    old = known[3]
    out = old + old[:0]
    random.seed(n)
    for _ in range(n):
        k = random.randrange(len(known) + 1)
        new = known[k] if k < len(known) else old + old[:1]
        known.append(old + new[:1])
        out += new
        old = new if len(new) < 200 else known[k % 8]
    return out[-1200:]

def small(n: int, k: int) -> list[int]:            # garbage, and a result that is one object
    texts = [str(i) * 5 for i in range(n)]
    lengths = [len(t) + i for i, t in enumerate(texts)]
    if sum([len(lengths[i:i + 9] + lengths[-k:]) for i in range(40)]) != 40 * (9 + k): print("wrong", n, k)
    return lengths[k:k + 9] + lengths[-k:]         # not where the first list of this size was

def flags(n: int) -> list[bool]:
    f = [i % 3 == 0 for i in range(n)]
    return f[1:] + f[:1]

def numbers(n: int) -> list[float]:
    f = [i / 4 for i in range(n)]
    return f[n // 2:] + f[:n // 2]

def rows(n: int):
    row = [1]
    for _ in range(n):
        yield row
        row = [1] + [row[i] + row[i + 1] for i in range(len(row) - 1)] + row[:1]

for n in (5, 6, 7, 8, 9, 30, 100, 119, 120, 121, 124, 128, 129, 500): grow(n)
for n in range(1, 12): neighbours(n)
parts()
found: list[list[int]] = []
walk({i: [(i * 7 + j) % 11 for j in range(5)] for i in range(11)}, 0, [0], found)
print(len(found), found[0], found[-1], sum(w[-1] * w[0] for w in found))
for n in (0, 1, 50, 3000): print(n, show(phrases(n)))

kept: list[list[int]] = []
total = 0
for i in range(4000):
    got = small(300, i % 100 + 1)
    total += sum(got) + len(got)
    if i % 50 == 0: kept.append(got); kept[-1].append(i)
    if i % 400 == 0: kept[i // 400] += got[:4]
print(total, len(kept), sum(sum(k) for k in kept), kept[3], show(kept[70]))
print(sum(sum(flags(n)) for n in range(1, 400)), sum(numbers(n)[0] for n in range(1, 300)))
print([len(r) for r in rows(9)], list(rows(12))[-1])

path = Path([0])
paths: list[Path] = []
for i in range(3000):
    path = path.longer(i) if len(path.steps) < 150 else Path(path.steps[-2:])
    if i % 10 == 0: paths.append(path)
print(sum(sum(p.steps) for p in paths), show(paths[-1].steps), show(paths[7].steps))
first = paths[7].steps
second = first
second.append(-1)
print(first is second, first is paths[7].steps, first[:] is first, first[-1], first + [] == first, first + [] is first)

more = [first[a:a + 2] for a in range(5)]
add = lambda x: more[x % 5] + first[:x]
print([add(k) for k in range(6)], sorted(more, reverse=True)[0], min(more), {tuple(m + m[:1]): len(m) for m in more})
