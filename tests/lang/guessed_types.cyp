# `xs = []` gets its type from the first value that is stored there. A use further up, a comparison or a loop variable that has another type
# elsewhere, may only make the compiler guess: 3 must not become 3.0, and True not 1.
def shared():
    a, b, words = [], [1.5], []
    for i in range(2):
        for x in a: print("a", x, end=" ")
        for x in b: print("b", x, end=" ")
        for x in words: print("w", x, end=" ")
        a.append(3)
        words.append("s")
    print(a, b, words)


def compared():
    a, flags, names = [], [], {}
    total = 0.5
    for i in range(3):
        for x in a: print(x > 0.5, x * 1.5, end=" ")
        for f in flags: print(f + 1, f == 1, end=" ")
        for k in names: total += names[k]
        a.append(i + 2)
        flags.append(i == 1)
        names[str(i)] = i
    print(a, flags, names, total)


def nested():
    rows, more = [], [[1.5]]
    for i in range(2):
        for r in rows: print("r", r, end=" ")
        for r in more: print("m", r, end=" ")
        rows.append([i])
    print(rows)


class Stats:
    def __init__(self): self.v = []
    def add(self, x): self.v.append(x)
    def mean(self): return sum(self.v) / len(self.v) if self.v else 0.0
    def above(self, limit): return [x for x in self.v if x > limit * 0.5]


def last(a, b):
    for x in a: pass
    for x in b: pass
    return x


shared()
compared()
nested()
s = Stats()
print(s.mean(), s.above(1))
s.add(3)
s.add(4)
print(s.mean(), s.above(7), s.v, max(s.v))
print(last([1, 2], []), last([], [3]), last([1.5], [2.5]))
for k in [1.5]: pass
for k in []: pass
print(k)
c = []
d = []
for i in range(2):
    d = d + [i * 1.5]
    for x in c: print("c", x)
    for x in d: print("d", x)
    c = c + [len(str(i))]
print(c, d)
# floats that are stored stay what they are
e = []
for i in range(2):
    for x in e: print(x > 1)
    e.append(i + 0.5)
print(e)
